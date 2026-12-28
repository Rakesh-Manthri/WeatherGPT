"""
ISRO / NRSC Bhuvan Geospatial Integration Service (Phase A).

Provides:
1. Strict allowlisted WMS tile proxy (XYZ -> EPSG:3857 BBOX) for verified
   no-login Bhuvan layers:
   - Hyderabad LULC (1:10k SISDP v2): sisdpv2:TS_Hyderabad_lulc_v2 (bhuvan-vec2)
   - Telangana Slope (% classes):     sdv:ts_slope (bhuvan-vec1)
   - Telangana Mandal Boundaries:     sdv:TS_MANDAL_BND (bhuvan-vec1)
   - Telangana State Border Line:     sdv:ts_border_state_line (bhuvan-vec1)
2. Two-tier caching (in-memory OrderedDict LRU + TTL disk cache).
3. Lightweight WMS GetFeatureInfo point sampling (using GeoServer `propertyName`
   to omit bulky polygon geometries) with Earth Engine fallback.
4. Transparent flood/waterlogging vulnerability scoring combining built-up land
   cover and low slope for geofence alerts and RAG grounding.

Note on Phase B: `https://bhuvan-app1.nrsc.gov.in/api/` endpoints (village
geocoding, LULC 50k/250k stats, routing, geoid) require a registered daily
access token and remain gated behind `BHUVAN_PHASE_B_ENABLED`.
"""

import asyncio
import base64
import logging
import math
import re
import time
from collections import OrderedDict
from dataclasses import dataclass
from pathlib import Path
from threading import Lock
from typing import Any, Dict, List, Optional, Tuple

import httpx

from ..config import settings
from .earth_engine_service import earth_engine_service

logger = logging.getLogger(__name__)

_ORIGIN_SHIFT = 20037508.342789244  # Web Mercator half-circumference (meters)
_MAX_TILE_ZOOM = 22
_MEM_TILE_CACHE_MAX = 256
_POINT_CACHE_MAX = 512
_POINT_CACHE_TTL_SECONDS = 86400  # 24 hours (static LULC & slope)
_DEFAULT_EMPTY_TTL_SECONDS = 300

# 1x1 transparent PNG returned when Bhuvan WMS is temporarily unavailable
_TRANSPARENT_1X1_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
)

# Flood/terrain intent keywords (English + Telugu + Hindi)
_FLOOD_TERRAIN_ASCII_RE = re.compile(
    r"\b(?:"
    r"flood|floods|flooding|waterlog|waterlogged|waterlogging|inundat\w*|"
    r"drainage|runoff|slope|slopes|low[\s-]lying|terrain|elevation|"
    r"land[\s-]?use|land[\s-]?cover|lulc|bhuvan|built[\s-]?up|"
    r"lake|lakes|tank|tanks|pond|reservoir|encroach\w*|"
    r"heavy\s+rain|downpour|cloudburst|flash\s+flood|overflow\w*|submerg\w*"
    r")\b",
    re.IGNORECASE,
)
_FLOOD_TERRAIN_INDIC_TERMS = (
    "వరద", "వరదలు", "నీరు నిలవ", "చెరువు", "వాలు", "భూవినియోగం", "భారీ వర్షం",
    "बाढ़", "जलभराव", "ढलान", "झील", "तालाब", "भारी बारिश",
)

# Verified SISDP v2 LULC class legend summary (from live GetLegendGraphic JSON)
LULC_LEGEND: List[Dict[str, str]] = [
    {"code": "BUUC/BUUR", "label": "Built Up (Urban / Core)", "color": "#FF0000", "group": "built_up"},
    {"code": "BUTP", "label": "Transportation", "color": "#DC5065", "group": "built_up"},
    {"code": "BUUP/BURU", "label": "Peri-Urban / Rural Built Up", "color": "#FF7F7F", "group": "built_up"},
    {"code": "AGCR/AGPL", "label": "Agriculture / Plantation", "color": "#FFFF73", "group": "agriculture"},
    {"code": "FRDE/FRPL", "label": "Forest / Canopy", "color": "#50BB3E", "group": "vegetation"},
    {"code": "GRGR", "label": "Grassland / Grazing", "color": "#B5D629", "group": "vegetation"},
    {"code": "WLSD/WLBR", "label": "Scrub / Barren Wasteland", "color": "#FF99FF", "group": "wasteland"},
    {"code": "WLWL", "label": "Waterlogged / Wetland", "color": "#009999", "group": "wetland"},
    {"code": "WBLP/WBRT", "label": "Lakes / Reservoirs / Tanks", "color": "#3399FF", "group": "water"},
    {"code": "WBRS/WBCN", "label": "Rivers / Streams / Canals", "color": "#0033CC", "group": "water"},
]

# Verified Telangana Slope (%) legend (from live GetLegendGraphic JSON)
SLOPE_LEGEND: List[Dict[str, str]] = [
    {"code": "1", "label": "Level to Nearly Level (0–1%)", "color": "#38A800", "ponding_risk": "Very High"},
    {"code": "2", "label": "Very Gently Sloping (1–3%)", "color": "#6FC400", "ponding_risk": "High"},
    {"code": "3", "label": "Gently Sloping (3–8%)", "color": "#B0E000", "ponding_risk": "Moderate"},
    {"code": "4", "label": "Moderately Sloping (8–15%)", "color": "#FFFF00", "ponding_risk": "Low"},
    {"code": "5", "label": "Moderately Steep (15–30%)", "color": "#FFAA00", "ponding_risk": "Very Low"},
    {"code": "6", "label": "Steeply Sloping (30–50%)", "color": "#FF5500", "ponding_risk": "Very Low"},
    {"code": "7", "label": "Very Steep (>50%)", "color": "#FF0000", "ponding_risk": "Very Low"},
]

# Runoff / imperviousness scores keyed by verified Bhuvan SISDP v2 lc_code
_LULC_RISK_WEIGHTS: Dict[str, Tuple[float, str]] = {
    # Urban core & impervious surfaces
    "BUUC": (0.65, "Core urban impervious surface strongly restricts infiltration"),
    "BUUR": (0.55, "Urban built-up cover increases surface runoff"),
    "BUTP": (0.58, "Paved transportation corridor amplifies stormwater pooling"),
    "BUMN": (0.52, "Mining/industrial land alters natural drainage"),
    # Peri-urban & rural settlements
    "BUUP": (0.44, "Peri-urban mixed built-up reduces soil permeability"),
    "BURU": (0.42, "Rural built-up settlement with partial impervious cover"),
    "BURV": (0.42, "Village built-up footprint with moderate runoff potential"),
    "BURM": (0.40, "Mixed settlement fabric with moderate surface runoff"),
    "BURH": (0.34, "Dispersed settlement with lower impervious density"),
    # Waterlogged, wetlands, and water channels
    "WLWL": (0.62, "Classified as waterlogged/wetland terrain"),
    "WBRT": (0.52, "Reservoir/tank zone — active storage and overflow hazard"),
    "WBLP": (0.50, "Lake/pond zone — shoreline flood buffer area"),
    "WBRS": (0.54, "River/stream/drain corridor — flash-flood conveyance zone"),
    "WBCN": (0.48, "Canal corridor — potential bank overflow zone"),
    "AGAQ": (0.45, "Aquaculture/pisciculture water-retaining parcel"),
    # Exposed / wasteland
    "WLST": (0.28, "Salt-affected land with low infiltration capacity"),
    "WLGU": (0.30, "Gullied/ravenous terrain prone to channelized runoff"),
    "WLBR": (0.28, "Barren rocky surface promotes rapid runoff"),
    "WLSA": (0.16, "Sandy area with relatively higher percolation"),
    "WLSD": (0.22, "Dense scrubland with moderate absorption"),
    "WLSP": (0.24, "Open scrubland with moderate runoff"),
    "SCAB": (0.22, "Abandoned shifting cultivation scrub"),
    # Agriculture & vegetation
    "AGCR": (0.18, "Cropland permits partial infiltration"),
    "AGPL": (0.14, "Plantation cover slows surface runoff"),
    "SCCU": (0.20, "Cultivated land with seasonal runoff variation"),
    "GRGR": (0.12, "Grassland buffers stormwater runoff"),
    "FRMG": (0.26, "Mangrove/swamp tidal buffer zone"),
    "FRPL": (0.10, "Forest plantation enhances soil absorption"),
    "FRDE": (0.08, "Dense forest canopy strongly attenuates runoff"),
}

# Slope pooling weights keyed by verified sdv:ts_slope gridcode (percent slope!)
_SLOPE_RISK_WEIGHTS: Dict[int, Tuple[float, str, str]] = {
    1: (0.35, "0–1% (Level to Nearly Level)", "Very slow drainage; high ponding risk"),
    2: (0.28, "1–3% (Very Gently Sloping)", "Slow drainage; elevated waterlogging risk"),
    3: (0.16, "3–8% (Gently Sloping)", "Moderate drainage capacity"),
    4: (0.08, "8–15% (Moderately Sloping)", "Adequate gravity drainage"),
    5: (0.03, "15–30% (Moderately Steep)", "Rapid drainage; low waterlogging (higher erosion risk)"),
    6: (0.02, "30–50% (Steep)", "Very rapid drainage; runoff/landslide caution"),
    7: (0.02, ">50% (Very Steep)", "Extreme slope; flash runoff/slope-stability caution"),
}


@dataclass(frozen=True)
class BhuvanLayerSpec:
    id: str
    title: str
    description: str
    wms_url: str
    wms_layer: str
    category: str
    bounds: Tuple[float, float, float, float]  # (min_lon, min_lat, max_lon, max_lat)
    attribution: str
    supports_gfi: bool = False
    property_name: str = ""
    legend: Tuple[Dict[str, str], ...] = ()
    default_enabled: bool = False
    default_opacity: float = 0.65


def build_layer_catalog() -> Dict[str, BhuvanLayerSpec]:
    """Construct allowlisted Phase A Bhuvan WMS layer catalog from config."""
    return {
        "hyderabad_lulc": BhuvanLayerSpec(
            id="hyderabad_lulc",
            title="Hyderabad LULC (1:10k)",
            description="ISRO/NRSC SISDP v2 high-resolution land use & land cover for Hyderabad.",
            wms_url=settings.BHUVAN_SISDP_WMS_URL,
            wms_layer="sisdpv2:TS_Hyderabad_lulc_v2",
            category="land_cover",
            bounds=(78.30, 17.25, 78.65, 17.55),
            attribution="ISRO/NRSC Bhuvan — SISDP v2",
            supports_gfi=True,
            property_name="OBJECTID,PI_CODE,lc_code,dscr1,dscr2,dscr3,webcode",
            legend=tuple(LULC_LEGEND),
            default_enabled=True,
            default_opacity=0.60,
        ),
        "ts_slope": BhuvanLayerSpec(
            id="ts_slope",
            title="Telangana Slope (%)",
            description="NRSC Telangana terrain slope classification (%) for drainage & ponding analysis.",
            wms_url=settings.BHUVAN_SDV_WMS_URL,
            wms_layer="sdv:ts_slope",
            category="terrain",
            bounds=(77.20, 15.80, 81.35, 19.95),
            attribution="ISRO/NRSC Bhuvan — SDV",
            supports_gfi=True,
            property_name="OBJECTID,lnk_slcode,class,fcode,range,gridcode",
            legend=tuple(SLOPE_LEGEND),
            default_enabled=False,
            default_opacity=0.55,
        ),
        "ts_mandal_boundaries": BhuvanLayerSpec(
            id="ts_mandal_boundaries",
            title="Telangana Mandal Boundaries",
            description="Official district and mandal administrative outlines for Telangana.",
            wms_url=settings.BHUVAN_SDV_WMS_URL,
            wms_layer="sdv:TS_MANDAL_BND",
            category="boundary",
            bounds=(77.20, 15.80, 81.35, 19.95),
            attribution="ISRO/NRSC Bhuvan — SDV",
            supports_gfi=True,
            property_name="DNAME,DMNAME,dcode91",
            legend=(),
            default_enabled=True,
            default_opacity=0.75,
        ),
        "ts_state_border": BhuvanLayerSpec(
            id="ts_state_border",
            title="Telangana State Border",
            description="Official Telangana state boundary outline.",
            wms_url=settings.BHUVAN_SDV_WMS_URL,
            wms_layer="sdv:ts_border_state_line",
            category="boundary",
            bounds=(77.20, 15.80, 81.35, 19.95),
            attribution="ISRO/NRSC Bhuvan — SDV",
            supports_gfi=False,
            legend=(),
            default_enabled=False,
            default_opacity=0.90,
        ),
    }


def is_flood_or_terrain_query(message: str) -> bool:
    """Detect whether a user message asks about flooding, waterlogging, slope, LULC, or lakes."""
    if not message:
        return False
    if _FLOOD_TERRAIN_ASCII_RE.search(message):
        return True
    return any(term in message for term in _FLOOD_TERRAIN_INDIC_TERMS)


def xyz_to_epsg3857_bbox(z: int, x: int, y: int) -> Tuple[float, float, float, float]:
    """Convert Web Mercator XYZ slippy-map tile indices to EPSG:3857 bbox (minx, miny, maxx, maxy)."""
    if z < 0 or z > _MAX_TILE_ZOOM:
        raise ValueError(f"Zoom level z must be between 0 and {_MAX_TILE_ZOOM}, got {z}.")
    n = 1 << z
    if x < 0 or x >= n or y < 0 or y >= n:
        raise ValueError(f"Tile coordinates (x={x}, y={y}) out of range for z={z} (0..{n - 1}).")
    tile_span = (2.0 * _ORIGIN_SHIFT) / n
    minx = -_ORIGIN_SHIFT + x * tile_span
    maxx = minx + tile_span
    maxy = _ORIGIN_SHIFT - y * tile_span
    miny = maxy - tile_span
    return (minx, miny, maxx, maxy)


def tile_intersects_bounds(z: int, x: int, y: int, bounds: Tuple[float, float, float, float]) -> bool:
    """Quick geographic intersection test to skip upstream calls outside a layer's footprint."""
    n = 1 << z
    lon_min = x / n * 360.0 - 180.0
    lon_max = (x + 1) / n * 360.0 - 180.0
    lat_max = math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * y / n))))
    lat_min = math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * (y + 1) / n))))
    b_min_lon, b_min_lat, b_max_lon, b_max_lat = bounds
    return not (lon_max < b_min_lon or lon_min > b_max_lon or lat_max < b_min_lat or lat_min > b_max_lat)


def point_in_bounds(lat: float, lon: float, bounds: Tuple[float, float, float, float]) -> bool:
    min_lon, min_lat, max_lon, max_lat = bounds
    return min_lon <= lon <= max_lon and min_lat <= lat <= max_lat


def _slope_deg_to_gridcode(slope_deg: float) -> int:
    """Map DEM slope in degrees to Bhuvan Telangana slope percent gridcode (1..7)."""
    slope_pct = math.tan(math.radians(max(0.0, min(85.0, slope_deg)))) * 100.0
    if slope_pct <= 1.0:
        return 1
    if slope_pct <= 3.0:
        return 2
    if slope_pct <= 8.0:
        return 3
    if slope_pct <= 15.0:
        return 4
    if slope_pct <= 30.0:
        return 5
    if slope_pct <= 50.0:
        return 6
    return 7


class BhuvanService:
    """Manages Bhuvan Phase A WMS tile proxying, caching, feature lookup, and vulnerability scoring."""

    def __init__(self, cache_dir: Optional[str] = None):
        self._layers = build_layer_catalog()
        self._tile_mem_cache: OrderedDict[str, Tuple[float, bytes]] = OrderedDict()
        self._point_mem_cache: OrderedDict[Tuple[str, float, float], Tuple[float, Dict[str, Any]]] = OrderedDict()
        self._lock = Lock()
        self._cache_dir = self._resolve_cache_dir(cache_dir)

    @staticmethod
    def _resolve_cache_dir(override: Optional[str]) -> Path:
        raw = override or settings.BHUVAN_CACHE_DIR
        p = Path(raw)
        if not p.is_absolute():
            p = Path(__file__).resolve().parent.parent.parent / p
        return p

    @property
    def ttl_seconds(self) -> float:
        return max(60.0, float(settings.BHUVAN_CACHE_TTL_DAYS) * 86400.0)

    def get_layer_spec(self, layer_id: str) -> Optional[BhuvanLayerSpec]:
        return self._layers.get(layer_id)

    def list_layers(self) -> List[Dict[str, Any]]:
        return [
            {
                "id": spec.id,
                "title": spec.title,
                "description": spec.description,
                "category": spec.category,
                "wms_layer": spec.wms_layer,
                "tile_url_template": f"/api/gis/bhuvan/tiles/{spec.id}/{{z}}/{{x}}/{{y}}.png",
                "bounds": {
                    "min_lon": spec.bounds[0],
                    "min_lat": spec.bounds[1],
                    "max_lon": spec.bounds[2],
                    "max_lat": spec.bounds[3],
                },
                "supports_inspect": spec.supports_gfi,
                "default_enabled": spec.default_enabled,
                "default_opacity": spec.default_opacity,
                "attribution": spec.attribution,
                "legend": list(spec.legend),
            }
            for spec in self._layers.values()
        ]

    def get_phase_b_status(self) -> Dict[str, Any]:
        return {
            "enabled": bool(settings.BHUVAN_PHASE_B_ENABLED and settings.BHUVAN_API_TOKEN),
            "api_portal_url": settings.BHUVAN_API_BASE_URL,
            "token_configured": bool(settings.BHUVAN_API_TOKEN),
            "note": (
                "Bhuvan API portal endpoints (Village Geocoding/Reverse Geocoding, LULC 50k/250k stats, "
                "Shortest Path, Ellipsoid-to-Geoid) require a registered daily access token and are gated "
                "for Phase B. Bhuvan-Flood/NDEM inundation layers remain unverified until checked in an active account."
            ),
        }

    def _tile_cache_key(self, layer_id: str, z: int, x: int, y: int, size: int) -> str:
        return f"{layer_id}_{z}_{x}_{y}_{size}"

    def _tile_disk_path(self, cache_key: str) -> Path:
        safe = re.sub(r"[^a-zA-Z0-9_-]", "_", cache_key)
        return self._cache_dir / f"{safe}.png"

    def _read_cached_tile(self, cache_key: str) -> Tuple[Optional[bytes], Optional[str]]:
        now = time.time()
        ttl = self.ttl_seconds
        with self._lock:
            entry = self._tile_mem_cache.get(cache_key)
            if entry is not None:
                ts, payload = entry
                if now - ts < ttl:
                    self._tile_mem_cache.move_to_end(cache_key)
                    return payload, "hit_mem"
                self._tile_mem_cache.pop(cache_key, None)

        disk_path = self._tile_disk_path(cache_key)
        try:
            if disk_path.is_file():
                age = now - disk_path.stat().st_mtime
                if age < ttl:
                    data = disk_path.read_bytes()
                    if data.startswith(b"\x89PNG"):
                        self._put_mem_tile(cache_key, data, now)
                        return data, "hit_disk"
        except OSError as exc:
            logger.debug("Bhuvan disk cache read skipped: %s", exc)

        return None, None

    def _put_mem_tile(self, cache_key: str, data: bytes, ts: Optional[float] = None) -> None:
        with self._lock:
            self._tile_mem_cache[cache_key] = (ts if ts is not None else time.time(), data)
            self._tile_mem_cache.move_to_end(cache_key)
            while len(self._tile_mem_cache) > _MEM_TILE_CACHE_MAX:
                self._tile_mem_cache.popitem(last=False)

    def _write_cached_tile(self, cache_key: str, data: bytes) -> None:
        self._put_mem_tile(cache_key, data)
        try:
            self._cache_dir.mkdir(parents=True, exist_ok=True)
            disk_path = self._tile_disk_path(cache_key)
            tmp_path = disk_path.with_suffix(".png.tmp")
            tmp_path.write_bytes(data)
            tmp_path.replace(disk_path)
        except OSError as exc:
            logger.debug("Bhuvan disk cache write skipped: %s", exc)

    async def get_wms_tile(
        self,
        layer_id: str,
        z: int,
        x: int,
        y: int,
        size: int = 256,
    ) -> Tuple[bytes, str, int]:
        """
        Fetch a cached or live Bhuvan WMS PNG tile for an XYZ coordinate.
        Returns `(png_bytes, cache_status, max_age_seconds)`.
        Raises KeyError for non-allowlisted layers, ValueError for invalid coords.
        """
        spec = self._layers.get(layer_id)
        if spec is None:
            raise KeyError(f"Unknown or disallowed Bhuvan layer: {layer_id}")
        bbox = xyz_to_epsg3857_bbox(z, x, y)
        tile_size = 512 if size >= 512 else 256

        if not settings.BHUVAN_ENABLED:
            return _TRANSPARENT_1X1_PNG, "disabled", _DEFAULT_EMPTY_TTL_SECONDS

        if not tile_intersects_bounds(z, x, y, spec.bounds):
            return _TRANSPARENT_1X1_PNG, "out_of_bounds", int(self.ttl_seconds)

        cache_key = self._tile_cache_key(layer_id, z, x, y, tile_size)
        cached, status = self._read_cached_tile(cache_key)
        if cached is not None and status is not None:
            return cached, status, int(self.ttl_seconds)

        params = {
            "service": "WMS",
            "version": "1.1.1",
            "request": "GetMap",
            "layers": spec.wms_layer,
            "styles": "",
            "bbox": f"{bbox[0]:.3f},{bbox[1]:.3f},{bbox[2]:.3f},{bbox[3]:.3f}",
            "width": str(tile_size),
            "height": str(tile_size),
            "srs": "EPSG:3857",
            "format": "image/png",
            "transparent": "true",
        }

        try:
            async with httpx.AsyncClient(timeout=settings.BHUVAN_TILE_TIMEOUT_SECONDS) as client:
                resp = await client.get(spec.wms_url, params=params)
            ctype = resp.headers.get("content-type", "").lower()
            if resp.status_code == 200 and "image/png" in ctype and resp.content.startswith(b"\x89PNG"):
                self._write_cached_tile(cache_key, resp.content)
                return resp.content, "miss_live", int(self.ttl_seconds)
            logger.warning(
                "Bhuvan WMS non-PNG response for %s (status=%s, type=%s)",
                spec.wms_layer, resp.status_code, ctype,
            )
        except Exception as exc:
            logger.warning("Bhuvan WMS tile fetch failed for %s (%d/%d/%d): %s", layer_id, z, x, y, exc)

        return _TRANSPARENT_1X1_PNG, "fallback_empty", _DEFAULT_EMPTY_TTL_SECONDS

    async def query_point_features(
        self,
        layer_id: str,
        lat: float,
        lon: float,
        *,
        feature_count: int = 3,
    ) -> Dict[str, Any]:
        """Query compact attribute-only GetFeatureInfo JSON from an allowlisted Bhuvan WMS layer."""
        spec = self._layers.get(layer_id)
        if spec is None or not spec.supports_gfi:
            return {"status": "unsupported", "features": [], "cached": False}

        if not point_in_bounds(lat, lon, spec.bounds):
            return {"status": "out_of_bounds", "features": [], "cached": False}

        cache_key = (layer_id, round(lat, 4), round(lon, 4))
        now = time.time()
        with self._lock:
            hit = self._point_mem_cache.get(cache_key)
            if hit is not None and (now - hit[0]) < _POINT_CACHE_TTL_SECONDS:
                self._point_mem_cache.move_to_end(cache_key)
                return {**hit[1], "cached": True}

        delta = 0.005
        bbox = f"{lon - delta:.6f},{lat - delta:.6f},{lon + delta:.6f},{lat + delta:.6f}"
        params: Dict[str, str] = {
            "service": "WMS",
            "version": "1.1.1",
            "request": "GetFeatureInfo",
            "layers": spec.wms_layer,
            "query_layers": spec.wms_layer,
            "bbox": bbox,
            "width": "256",
            "height": "256",
            "srs": "EPSG:4326",
            "x": "128",
            "y": "128",
            "info_format": "application/json",
            "feature_count": str(max(1, min(10, feature_count))),
        }
        if spec.property_name:
            params["propertyName"] = spec.property_name

        try:
            async with httpx.AsyncClient(timeout=settings.BHUVAN_TILE_TIMEOUT_SECONDS) as client:
                resp = await client.get(spec.wms_url, params=params)
            ctype = resp.headers.get("content-type", "").lower()
            if resp.status_code == 200 and "json" in ctype:
                payload = resp.json()
                raw_features = payload.get("features") or []
                clean_features = [
                    {"id": f.get("id"), "properties": f.get("properties") or {}}
                    for f in raw_features
                    if isinstance(f, dict)
                ]
                result = {
                    "status": "live" if clean_features else "empty",
                    "layer_id": layer_id,
                    "wms_layer": spec.wms_layer,
                    "features": clean_features,
                    "cached": False,
                }
                with self._lock:
                    self._point_mem_cache[cache_key] = (now, result)
                    while len(self._point_mem_cache) > _POINT_CACHE_MAX:
                        self._point_mem_cache.popitem(last=False)
                return result
        except Exception as exc:
            logger.warning("Bhuvan GetFeatureInfo failed for %s at (%.4f, %.4f): %s", layer_id, lat, lon, exc)

        return {"status": "unavailable", "layer_id": layer_id, "features": [], "cached": False}

    @staticmethod
    def score_vulnerability(
        *,
        lat: float,
        lon: float,
        lulc_features: List[Dict[str, Any]],
        slope_features: List[Dict[str, Any]],
        boundary_features: List[Dict[str, Any]],
        gee_fallback: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        """
        Compute a transparent, rule-based flood/waterlogging vulnerability score (0.0–1.0)
        from Bhuvan LULC + Telangana slope attributes, falling back cleanly to GEE profile
        when outside Bhuvan coverage or when WMS is unreachable.
        """
        sources: List[str] = []
        reasons: List[str] = []
        lulc_info: Dict[str, Any] = {"source": "unavailable"}
        slope_info: Dict[str, Any] = {"source": "unavailable"}
        boundary_info: Optional[Dict[str, Any]] = None

        lulc_weight: Optional[float] = None
        if lulc_features:
            # Prefer non-transportation polygon if multiple overlap (e.g. urban block + road network)
            picked = next(
                (f["properties"] for f in lulc_features if (f.get("properties") or {}).get("lc_code") != "BUTP"),
                lulc_features[0].get("properties") or {},
            )
            lc_code = str(picked.get("lc_code") or "").strip().upper()
            dscr1 = str(picked.get("dscr1") or "").strip()
            dscr2 = str(picked.get("dscr2") or "").strip()
            dscr3 = str(picked.get("dscr3") or "").strip()
            place_label = str(picked.get("PI_CODE") or "").strip() or None

            weight, reason = _LULC_RISK_WEIGHTS.get(
                lc_code,
                (0.25, f"Land cover '{dscr2 or dscr1 or lc_code}' assigned baseline runoff risk"),
            )
            lulc_weight = weight
            reasons.append(reason)
            sources.append("bhuvan_sisdpv2_lulc")
            lulc_info = {
                "source": "bhuvan_sisdpv2_lulc",
                "wms_layer": "sisdpv2:TS_Hyderabad_lulc_v2",
                "lc_code": lc_code,
                "class_l1": dscr1 or None,
                "class_l2": dscr2 or None,
                "class_l3": dscr3 or None,
                "feature_name": place_label,
                "risk_component": round(weight, 2),
            }

        slope_weight: Optional[float] = None
        if slope_features:
            # If multiple slope polygons touch the point, pick the lowest gridcode (conservative pooling risk)
            def _gc(feat: Dict[str, Any]) -> int:
                raw = (feat.get("properties") or {}).get("gridcode")
                try:
                    return int(raw)
                except (TypeError, ValueError):
                    return 99

            best_props = min(slope_features, key=_gc).get("properties") or {}
            gc = _gc({"properties": best_props})
            if gc in _SLOPE_RISK_WEIGHTS:
                weight, band_label, reason = _SLOPE_RISK_WEIGHTS[gc]
                slope_weight = weight
                reasons.append(reason)
                sources.append("bhuvan_sdv_slope")
                slope_info = {
                    "source": "bhuvan_sdv_slope",
                    "wms_layer": "sdv:ts_slope",
                    "gridcode": gc,
                    "class": best_props.get("class") or band_label,
                    "range": best_props.get("range") or band_label,
                    "risk_component": round(weight, 2),
                }

        if boundary_features:
            bprops = boundary_features[0].get("properties") or {}
            district = str(bprops.get("DNAME") or "").strip() or None
            mandal = str(bprops.get("DMNAME") or "").strip() or None
            if district or mandal:
                boundary_info = {
                    "source": "bhuvan_sdv_mandal_bnd",
                    "district": district,
                    "mandal": mandal,
                }
                sources.append("bhuvan_sdv_mandal_bnd")

        # Fallback to Earth Engine terrain/WorldCover profile when Bhuvan lacks coverage/reachability
        if (lulc_weight is None or slope_weight is None) and gee_fallback and gee_fallback.get("status") == "live":
            if lulc_weight is None:
                built = float(gee_fallback.get("built_up_fraction") or 0.0)
                water = float(gee_fallback.get("water_1km_fraction") or 0.0)
                lulc_weight = min(0.65, max(0.08, built * 0.55 + water * 0.50 + 0.10 * (1.0 - built - water)))
                sources.append("gee_worldcover_fallback")
                reasons.append(
                    f"Estimated from ESA WorldCover (built-up {round(built * 100)}%, water {round(water * 100)}%)"
                )
                lulc_info = {
                    "source": "gee_worldcover_fallback",
                    "built_up_fraction": round(built, 4),
                    "water_1km_fraction": round(water, 4),
                    "risk_component": round(lulc_weight, 2),
                }
            if slope_weight is None:
                slope_deg = float(gee_fallback.get("slope_deg") or 0.0)
                gc = _slope_deg_to_gridcode(slope_deg)
                weight, band_label, reason = _SLOPE_RISK_WEIGHTS[gc]
                slope_weight = weight
                sources.append("gee_dem_slope_fallback")
                reasons.append(f"{reason} (derived from DEM slope {slope_deg:.1f}°)")
                slope_info = {
                    "source": "gee_dem_slope_fallback",
                    "gridcode": gc,
                    "slope_deg": round(slope_deg, 1),
                    "range": band_label,
                    "risk_component": round(weight, 2),
                }

        if lulc_weight is None and slope_weight is None:
            return {
                "location": {"lat": round(lat, 5), "lon": round(lon, 5)},
                "score": None,
                "level": "UNKNOWN",
                "summary": "Location is outside current Bhuvan Phase A Hyderabad/Telangana coverage and GEE terrain fallback is in standby.",
                "reasons": [],
                "lulc": lulc_info,
                "slope": slope_info,
                "boundary": boundary_info,
                "sources": sources,
                "attribution": "ISRO/NRSC Bhuvan (SISDP v2 / SDV)",
            }

        # Normalize score if only one layer (e.g. Telangana slope outside Hyderabad LULC) is available
        if lulc_weight is not None and slope_weight is not None:
            score = round(min(1.0, max(0.0, lulc_weight + slope_weight)), 2)
            completeness = "full"
        elif slope_weight is not None:
            score = round(min(1.0, slope_weight / 0.35 * 0.55), 2)
            completeness = "slope_only"
            reasons.append("Detailed 1:10k Bhuvan LULC is currently enabled only for Hyderabad.")
        else:
            score = round(min(1.0, (lulc_weight or 0.0) / 0.65 * 0.70), 2)
            completeness = "lulc_only"

        if score >= 0.72:
            level = "HIGH"
            summary = "High waterlogging/flash-runoff susceptibility (impervious or water-adjacent land on low slope)."
        elif score >= 0.45:
            level = "MODERATE"
            summary = "Moderate localized waterlogging risk during intense rainfall."
        else:
            level = "LOW"
            summary = "Low baseline surface-ponding susceptibility based on land cover and slope."

        return {
            "location": {"lat": round(lat, 5), "lon": round(lon, 5)},
            "score": score,
            "level": level,
            "completeness": completeness,
            "summary": summary,
            "reasons": reasons,
            "lulc": lulc_info,
            "slope": slope_info,
            "boundary": boundary_info,
            "sources": list(dict.fromkeys(sources)),
            "attribution": "ISRO/NRSC Bhuvan (SISDP v2 / SDV)" if any("bhuvan" in s for s in sources) else "Google Earth Engine",
        }

    async def get_flood_vulnerability_async(self, lat: float, lon: float) -> Dict[str, Any]:
        """Fetch Bhuvan LULC, slope, and mandal attributes in parallel and compute vulnerability score."""
        if not settings.BHUVAN_ENABLED:
            return {
                "location": {"lat": round(lat, 5), "lon": round(lon, 5)},
                "score": None,
                "level": "UNKNOWN",
                "summary": "Bhuvan integration is disabled in backend configuration.",
                "reasons": [],
                "lulc": {"source": "disabled"},
                "slope": {"source": "disabled"},
                "boundary": None,
                "sources": [],
                "attribution": "ISRO/NRSC Bhuvan",
            }

        lulc_res, slope_res, bnd_res = await asyncio.gather(
            self.query_point_features("hyderabad_lulc", lat, lon),
            self.query_point_features("ts_slope", lat, lon),
            self.query_point_features("ts_mandal_boundaries", lat, lon, feature_count=1),
        )

        lulc_feats = lulc_res.get("features") or []
        slope_feats = slope_res.get("features") or []
        bnd_feats = bnd_res.get("features") or []

        gee_fallback = None
        if (not lulc_feats or not slope_feats) and earth_engine_service.is_initialized:
            gee_fallback = await asyncio.to_thread(
                earth_engine_service.get_microclimate_terrain_profile, lat, lon
            )

        result = self.score_vulnerability(
            lat=lat,
            lon=lon,
            lulc_features=lulc_feats,
            slope_features=slope_feats,
            boundary_features=bnd_feats,
            gee_fallback=gee_fallback,
        )
        result["cached"] = bool(lulc_res.get("cached") and slope_res.get("cached"))
        return result

    def get_flood_vulnerability_sync(self, lat: float, lon: float) -> Dict[str, Any]:
        """Synchronous convenience wrapper for AI function-calling tools."""
        try:
            asyncio.get_running_loop()
        except RuntimeError:
            return asyncio.run(self.get_flood_vulnerability_async(lat, lon))
        # Fallback if invoked inside an active event loop thread
        import concurrent.futures

        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            return pool.submit(asyncio.run, self.get_flood_vulnerability_async(lat, lon)).result(timeout=15.0)

    @staticmethod
    def format_for_ai(vuln: Optional[Dict[str, Any]]) -> str:
        """Format vulnerability assessment as a grounded, citable RAG snippet for LLM prompts."""
        if not vuln or vuln.get("level") in (None, "UNKNOWN"):
            return "Bhuvan Terrain & LULC Context: Unavailable for this coordinate (outside Phase A Hyderabad/Telangana WMS coverage)."

        loc = vuln.get("location") or {}
        lulc = vuln.get("lulc") or {}
        slope = vuln.get("slope") or {}
        boundary = vuln.get("boundary") or {}
        parts = [
            f"Bhuvan Terrain & LULC Vulnerability at ({loc.get('lat')}, {loc.get('lon')}): "
            f"{vuln.get('level')} (score {vuln.get('score')}/1.0)."
        ]
        if boundary.get("district") or boundary.get("mandal"):
            parts.append(f"Admin: {boundary.get('mandal') or ''} / {boundary.get('district') or ''} (Telangana).")
        if lulc.get("lc_code"):
            name = f" [{lulc['feature_name']}]" if lulc.get("feature_name") else ""
            parts.append(
                f"LULC: {lulc.get('class_l3') or lulc.get('class_l2') or lulc.get('class_l1')} "
                f"({lulc['lc_code']}){name}."
            )
        if slope.get("range"):
            parts.append(f"Slope: {slope['range']}.")
        if vuln.get("reasons"):
            parts.append("Factors: " + "; ".join(vuln["reasons"]) + ".")
        src_list = ", ".join(vuln.get("sources") or []) or "Bhuvan WMS"
        parts.append(f"Sources: {src_list} ({vuln.get('attribution', 'ISRO/NRSC Bhuvan')}).")
        return " ".join(parts)


bhuvan_service = BhuvanService()
