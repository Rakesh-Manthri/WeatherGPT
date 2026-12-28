"""
WeatherGPT — Milestone M2: Surface Water Body Tracing Service

Loads real water-body polygons extracted from ISRO/NRSC Bhuvan SISDP v2 LULC
(`backend/data/water_bodies/hyderabad_lakes.geojson`) and optional Google Earth
Engine time-series analytics (`backend/data/water_bodies/timeseries.json`, generated
by `backend/scripts/extract_water_bodies.py` using `JRC/GSW1_4/GlobalSurfaceWater`
and `COPERNICUS/S2_SR_HARMONIZED` MNDWI/NDWI composites).

Honesty rule: never fabricate lake shrinkage numbers. When GEE time-series output
is absent, lakes explicitly report `time_series_status: "pending_gee_credentials"`.
"""

import json
import logging
import math
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

logger = logging.getLogger(__name__)

_DEFAULT_WATER_DIR = Path(__file__).resolve().parent.parent.parent / "data" / "water_bodies"


def _haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2.0) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2.0) ** 2
    return r * (2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a)))


def compute_water_index(band_green: float, band_other: float) -> Optional[float]:
    """
    Compute NDWI = (Green - NIR) / (Green + NIR) or MNDWI = (Green - SWIR) / (Green + SWIR).
    Returns None on zero denominator to avoid NaN propagation.
    """
    denom = band_green + band_other
    if abs(denom) < 1e-9:
        return None
    return round((band_green - band_other) / denom, 4)


def compute_shrinkage_trend(yearly_points: List[Dict[str, Any]]) -> Dict[str, Any]:
    """
    Compute linear area trend (% change per decade) and simplified Mann-Kendall
    monotonic trend sign from annual water-extent observations:
      [{"year": 2018, "extent_ha": 420.5}, ...]
    """
    valid = sorted(
        [
            (int(p["year"]), float(p["extent_ha"]))
            for p in yearly_points
            if p.get("year") is not None and p.get("extent_ha") is not None and float(p["extent_ha"]) >= 0
        ],
        key=lambda kv: kv[0],
    )
    n = len(valid)
    if n < 3:
        return {
            "status": "insufficient_data",
            "observations": n,
            "slope_ha_per_year": None,
            "trend_pct_per_decade": None,
            "shrinkage_flag": "UNKNOWN",
            "mann_kendall_s": None,
        }

    xs = [kv[0] for kv in valid]
    ys = [kv[1] for kv in valid]
    mean_x = sum(xs) / n
    mean_y = sum(ys) / n
    denom = sum((x - mean_x) ** 2 for x in xs)
    slope = sum((x - mean_x) * (y - mean_y) for x, y in valid) / denom if denom > 0 else 0.0

    # Mann-Kendall S statistic
    s_stat = 0
    for i in range(n - 1):
        for j in range(i + 1, n):
            diff = ys[j] - ys[i]
            if diff > 0:
                s_stat += 1
            elif diff < 0:
                s_stat -= 1

    baseline_y = mean_y if mean_y > 1e-6 else 1e-6
    pct_per_decade = (slope * 10.0 / baseline_y) * 100.0

    # Classify shrinkage/stability conservatively
    mean_dev = sum(abs(y - mean_y) for y in ys) / n
    cv = mean_dev / baseline_y if baseline_y > 0 else 0.0

    if pct_per_decade <= -5.0 and s_stat < 0:
        flag = "SHRINKING"
    elif pct_per_decade >= 5.0 and s_stat > 0:
        flag = "EXPANDING"
    elif cv >= 0.25:
        flag = "HIGHLY_SEASONAL"
    else:
        flag = "STABLE"

    return {
        "status": "computed",
        "observations": n,
        "year_range": f"{xs[0]}-{xs[-1]}",
        "slope_ha_per_year": round(slope, 2),
        "trend_pct_per_decade": round(pct_per_decade, 1),
        "mann_kendall_s": s_stat,
        "mean_extent_ha": round(mean_y, 2),
        "shrinkage_flag": flag,
    }


def compute_buffer_capacity_index(
    *,
    peak_historical_ha: float,
    latest_post_monsoon_ha: float,
    surrounding_built_up_fraction: float,
) -> Dict[str, Any]:
    """
    Estimate remaining stormwater buffer capacity (0.0–1.0) combining:
    - retention of water-body footprint relative to historical peak
    - permeability of surrounding 250 m buffer ring (1 - built_up_fraction)
    """
    if peak_historical_ha <= 0:
        return {"index": None, "level": "UNKNOWN"}

    footprint_ratio = max(0.0, min(1.0, latest_post_monsoon_ha / peak_historical_ha))
    permeability = max(0.0, min(1.0, 1.0 - max(0.0, min(1.0, surrounding_built_up_fraction))))
    index = round(0.65 * footprint_ratio + 0.35 * permeability, 2)

    if index < 0.40:
        level = "LOW_BUFFER"
    elif index < 0.65:
        level = "MODERATE_BUFFER"
    else:
        level = "HEALTHY_BUFFER"

    return {
        "index": index,
        "level": level,
        "footprint_retention_pct": round(footprint_ratio * 100.0, 1),
        "buffer_built_up_pct": round(max(0.0, min(1.0, surrounding_built_up_fraction)) * 100.0, 1),
    }


class WaterBodyService:
    """Serves Bhuvan-sourced lake polygons and GEE time-series water analytics."""

    def __init__(self, data_dir: Optional[Path] = None):
        self._data_dir = data_dir or _DEFAULT_WATER_DIR
        self._geojson: Optional[Dict[str, Any]] = None
        self._timeseries: Dict[str, Dict[str, Any]] = {}
        self._load()

    def _load(self) -> None:
        geo_path = self._data_dir / "hyderabad_lakes.geojson"
        ts_path = self._data_dir / "timeseries.json"
        try:
            if geo_path.is_file():
                self._geojson = json.loads(geo_path.read_text(encoding="utf-8"))
        except Exception as exc:
            logger.warning("Failed loading water body GeoJSON %s: %s", geo_path, exc)
            self._geojson = None

        try:
            if ts_path.is_file():
                raw_ts = json.loads(ts_path.read_text(encoding="utf-8"))
                self._timeseries = raw_ts.get("lakes") or {}
        except Exception as exc:
            logger.warning("Failed loading water body timeseries %s: %s", ts_path, exc)
            self._timeseries = {}

    def reload(self) -> None:
        self._load()

    def _enrich_feature(self, feat: Dict[str, Any]) -> Dict[str, Any]:
        props = dict(feat.get("properties") or {})
        lake_id = str(props.get("id") or "")
        ts_entry = self._timeseries.get(lake_id)
        if ts_entry:
            props["time_series_status"] = "live_gee"
            props["jrc_gsw_summary"] = ts_entry.get("jrc_gsw_summary")
            props["trend"] = ts_entry.get("trend")
            props["buffer_capacity"] = ts_entry.get("buffer_capacity")
            props["datasets"] = ts_entry.get("datasets")
        else:
            props.setdefault("time_series_status", "pending_gee_credentials")
            props.setdefault("shrinkage_flag", "PENDING_GEE")
            props.setdefault(
                "datasets",
                ["ISRO/NRSC Bhuvan SISDP v2 LULC (verified polygon)"],
            )
        return {
            "type": "Feature",
            "id": lake_id,
            "geometry": feat.get("geometry"),
            "properties": props,
        }

    def get_feature_collection(self, district: Optional[str] = None) -> Dict[str, Any]:
        raw_features = (self._geojson or {}).get("features") or []
        enriched = [self._enrich_feature(f) for f in raw_features]
        if district and district.strip().upper() != "ALL":
            needle = district.strip().lower()
            enriched = [
                f for f in enriched
                if needle in str((f.get("properties") or {}).get("district") or "").lower()
            ]
        return {
            "type": "FeatureCollection",
            "source": (self._geojson or {}).get(
                "source", "ISRO/NRSC Bhuvan SISDP v2 (hyderabad_lakes.geojson not generated yet)"
            ),
            "time_series_available": bool(self._timeseries),
            "total": len(enriched),
            "features": enriched,
        }

    def get_lake_timeseries(self, lake_id: str) -> Optional[Dict[str, Any]]:
        raw_features = (self._geojson or {}).get("features") or []
        match = next(
            (f for f in raw_features if str((f.get("properties") or {}).get("id") or "") == lake_id),
            None,
        )
        if match is None:
            return None

        props = dict(match.get("properties") or {})
        ts_entry = self._timeseries.get(lake_id)
        if ts_entry:
            return {
                "lake_id": lake_id,
                "name": props.get("name"),
                "district": props.get("district"),
                "bhuvan_lulc_area_ha": props.get("area_ha"),
                "bhuvan_layer": props.get("source_layer"),
                "time_series_status": "live_gee",
                **ts_entry,
            }

        return {
            "lake_id": lake_id,
            "name": props.get("name"),
            "district": props.get("district"),
            "centroid": {"lat": props.get("centroid_lat"), "lon": props.get("centroid_lon")},
            "bhuvan_lulc_area_ha": props.get("area_ha"),
            "bhuvan_layer": props.get("source_layer"),
            "lc_code": props.get("lc_code"),
            "time_series_status": "pending_gee_credentials",
            "message": (
                "Water-body polygon is verified from ISRO/NRSC Bhuvan SISDP v2. "
                "Run backend/scripts/extract_water_bodies.py with Google Earth Engine credentials "
                "to populate JRC/GSW1_4/GlobalSurfaceWater and COPERNICUS/S2_SR_HARMONIZED MNDWI time series."
            ),
            "candidate_datasets": [
                "JRC/GSW1_4/GlobalSurfaceWater (1984–2021 occurrence/seasonality/transition)",
                "COPERNICUS/S2_SR_HARMONIZED (2018–present 10m/20m MNDWI & NDWI)",
            ],
            "annual_extent": [],
            "trend": {"status": "pending_gee", "shrinkage_flag": "PENDING_GEE"},
            "buffer_capacity": {"level": "UNKNOWN", "index": None},
        }

    def get_nearby_water_body_risk(
        self, lat: float, lon: float, radius_km: float = 3.0
    ) -> Dict[str, Any]:
        """Return nearby tracked lakes within `radius_km` and flag any shrinking/low-buffer hazard."""
        raw_features = (self._geojson or {}).get("features") or []
        nearby: List[Dict[str, Any]] = []
        elevated_risk = False

        for f in raw_features:
            props = f.get("properties") or {}
            clat = props.get("centroid_lat")
            clon = props.get("centroid_lon")
            if clat is None or clon is None:
                continue
            dist = _haversine_km(lat, lon, float(clat), float(clon))
            if dist <= radius_km:
                lid = str(props.get("id") or "")
                ts_entry = self._timeseries.get(lid) or {}
                trend = ts_entry.get("trend") or {}
                buf = ts_entry.get("buffer_capacity") or {}
                flag = trend.get("shrinkage_flag") or "PENDING_GEE"
                buf_lvl = buf.get("level") or "UNKNOWN"
                if flag == "SHRINKING" or buf_lvl == "LOW_BUFFER":
                    elevated_risk = True
                nearby.append({
                    "id": lid,
                    "name": props.get("name"),
                    "district": props.get("district"),
                    "distance_km": round(dist, 2),
                    "bhuvan_area_ha": props.get("area_ha"),
                    "lc_code": props.get("lc_code"),
                    "shrinkage_flag": flag,
                    "buffer_capacity_level": buf_lvl,
                    "time_series_status": "live_gee" if ts_entry else "pending_gee_credentials",
                })

        nearby.sort(key=lambda item: item["distance_km"])
        return {
            "radius_km": radius_km,
            "count": len(nearby),
            "elevated_lake_risk": elevated_risk,
            "lakes": nearby,
        }

    @staticmethod
    def format_for_ai(risk: Optional[Dict[str, Any]]) -> str:
        if not risk or not risk.get("lakes"):
            return "Nearby Tracked Water Bodies: None within 3 km in the Bhuvan Hyderabad/HMDA inventory."
        items = []
        for lk in risk["lakes"][:3]:
            area = f"{lk['bhuvan_area_ha']} ha" if lk.get("bhuvan_area_ha") else "area n/a"
            ts_note = (
                f"trend={lk['shrinkage_flag']}, buffer={lk['buffer_capacity_level']}"
                if lk.get("time_series_status") == "live_gee"
                else "GEE MNDWI time series pending credentials"
            )
            items.append(f"{lk['name']} ({lk['distance_km']} km, {area}, {ts_note})")
        return (
            "Nearby Water Bodies (ISRO/NRSC Bhuvan SISDP v2): "
            + "; ".join(items)
            + (" [ELEVATED FLOOD-BUFFER RISK]" if risk.get("elevated_lake_risk") else ".")
        )


water_body_service = WaterBodyService()
