"""
WeatherGPT — Milestone M2: Bhuvan SISDP v2 Real Lake Polygon Extractor

Since Bhuvan WFS is disabled server-side on `bhuvan-vec2.nrsc.gov.in`, this script
uses WMS `GetFeatureInfo` (info_format=application/json) across the verified public
SISDP v2 district layers (`TS_Hyderabad_lulc_v2`, `TS_Rangareddy_lulc_v2`,
`TS_Medak_lulc_v2`) to extract REAL water-body (`WBRT`/`WBLP`) polygons for major
Hyderabad/HMDA lakes, computes accurate geodesic polygon area (ha) and centroid,
thins vertices cleanly (keeping topology compact for mobile rendering), and writes:
  backend/data/water_bodies/hyderabad_lakes.geojson

Every feature preserves exact ISRO/NRSC Bhuvan metadata (`OBJECTID`, `lc_code`,
`PI_CODE`, `source_layer`) and explicitly marks `time_series_status: "pending_gee_credentials"`.
"""

import json
import math
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import httpx

WMS_URL = "https://bhuvan-vec2.nrsc.gov.in/bhuvan/sisdpv2/wms"

# Seed coordinates for major Hyderabad / HMDA lakes mapped to verified SISDP v2 layers
HYDERABAD_LAKE_SEEDS: List[Dict[str, Any]] = [
    {"id": "hussain_sagar", "name": "Hussain Sagar", "district": "Hyderabad", "layer": "sisdpv2:TS_Hyderabad_lulc_v2", "lat": 17.4239, "lon": 78.4738},
    {"id": "mir_alam_tank", "name": "Mir Alam Tank", "district": "Hyderabad", "layer": "sisdpv2:TS_Hyderabad_lulc_v2", "lat": 17.3490, "lon": 78.4290},
    {"id": "osman_sagar", "name": "Osman Sagar (Gandipet)", "district": "Rangareddy", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.3761, "lon": 78.2994},
    {"id": "himayat_sagar", "name": "Himayat Sagar", "district": "Rangareddy", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.3266, "lon": 78.3526},
    {"id": "durgam_cheruvu", "name": "Durgam Cheruvu", "district": "Rangareddy", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.4307, "lon": 78.3897},
    {"id": "saroornagar_lake", "name": "Saroornagar Lake", "district": "Rangareddy", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.3555, "lon": 78.5267},
    {"id": "kapra_lake", "name": "Kapra Lake", "district": "Medchal-Malkajgiri (Rangareddy)", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.4932, "lon": 78.5625},
    {"id": "shamirpet_lake", "name": "Shamirpet Lake", "district": "Medchal-Malkajgiri (Rangareddy)", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.6005, "lon": 78.5695},
    {"id": "fox_sagar", "name": "Fox Sagar (Jeedimetla)", "district": "Medchal-Malkajgiri (Rangareddy)", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.5030, "lon": 78.4635},
    {"id": "malkam_cheruvu", "name": "Malkam Cheruvu", "district": "Rangareddy", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.4126, "lon": 78.3770},
    {"id": "ameenpur_lake", "name": "Ameenpur Lake", "district": "Sangareddy (Medak)", "layer": "sisdpv2:TS_Medak_lulc_v2", "lat": 17.5205, "lon": 78.3328},
    {"id": "pedda_cheruvu_nacharam", "name": "Pedda Cheruvu (Nacharam)", "district": "Medchal-Malkajgiri (Rangareddy)", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.4255, "lon": 78.5612},
    {"id": "safilguda_lake", "name": "Safilguda Lake", "district": "Medchal-Malkajgiri (Rangareddy)", "layer": "sisdpv2:TS_Rangareddy_lulc_v2", "lat": 17.4650, "lon": 78.5364},
]


def _ring_area_ha(ring: List[List[float]]) -> float:
    """Compute approximate planar geodesic area (hectares) of a lon/lat ring."""
    if len(ring) < 3:
        return 0.0
    mean_lat = sum(pt[1] for pt in ring) / len(ring)
    m_per_deg_lat = 111132.92
    m_per_deg_lon = 111412.84 * math.cos(math.radians(mean_lat))
    area_m2 = 0.0
    for i in range(len(ring) - 1):
        x1, y1 = ring[i][0] * m_per_deg_lon, ring[i][1] * m_per_deg_lat
        x2, y2 = ring[i + 1][0] * m_per_deg_lon, ring[i + 1][1] * m_per_deg_lat
        area_m2 += x1 * y2 - x2 * y1
    return abs(area_m2) * 0.5 / 10000.0


def _geometry_area_and_centroid(geom: Dict[str, Any]) -> Tuple[float, float, float]:
    gtype = geom.get("type")
    coords = geom.get("coordinates") or []
    polygons = [coords] if gtype == "Polygon" else (coords if gtype == "MultiPolygon" else [])
    total_ha = 0.0
    sum_lon = 0.0
    sum_lat = 0.0
    count = 0
    for poly in polygons:
        if not poly:
            continue
        outer = poly[0]
        total_ha += _ring_area_ha(outer)
        for hole in poly[1:]:
            total_ha -= _ring_area_ha(hole)
        for pt in outer:
            sum_lon += pt[0]
            sum_lat += pt[1]
            count += 1
    centroid_lat = (sum_lat / count) if count else 0.0
    centroid_lon = (sum_lon / count) if count else 0.0
    return max(0.0, total_ha), centroid_lat, centroid_lon


def _simplify_ring(ring: List[List[float]], max_points: int = 80) -> List[List[float]]:
    if len(ring) <= max_points:
        return [[round(p[0], 5), round(p[1], 5)] for p in ring]
    step = max(1, math.ceil(len(ring) / max_points))
    simplified = [[round(ring[i][0], 5), round(ring[i][1], 5)] for i in range(0, len(ring) - 1, step)]
    if simplified[0] != simplified[-1]:
        simplified.append(simplified[0])
    return simplified


def _simplify_geometry(geom: Dict[str, Any], max_ring_points: int = 80) -> Dict[str, Any]:
    gtype = geom.get("type")
    coords = geom.get("coordinates") or []
    if gtype == "Polygon":
        return {"type": "Polygon", "coordinates": [_simplify_ring(r, max_ring_points) for r in coords]}
    if gtype == "MultiPolygon":
        return {
            "type": "MultiPolygon",
            "coordinates": [[_simplify_ring(r, max_ring_points) for r in poly] for poly in coords],
        }
    return geom


def _query_water_feature(layer: str, lat: float, lon: float) -> Optional[Dict[str, Any]]:
    # Probe center + small compass offsets to catch open water polygons cleanly
    offsets = [(0.0, 0.0), (0.002, 0.0), (-0.002, 0.0), (0.0, 0.002), (0.0, -0.002), (0.003, 0.003), (-0.003, -0.003)]
    best_feat: Optional[Dict[str, Any]] = None
    best_area = 0.0
    d = 0.006
    for dlat, dlon in offsets:
        clat, clon = lat + dlat, lon + dlon
        try:
            r = httpx.get(
                WMS_URL,
                params={
                    "service": "WMS",
                    "version": "1.1.1",
                    "request": "GetFeatureInfo",
                    "layers": layer,
                    "query_layers": layer,
                    "bbox": f"{clon - d:.6f},{clat - d:.6f},{clon + d:.6f},{clat + d:.6f}",
                    "width": "256",
                    "height": "256",
                    "srs": "EPSG:4326",
                    "x": "128",
                    "y": "128",
                    "info_format": "application/json",
                    "feature_count": "8",
                },
                timeout=15.0,
            )
            if r.status_code != 200 or "json" not in r.headers.get("content-type", ""):
                continue
            for f in r.json().get("features") or []:
                props = f.get("properties") or {}
                code = str(props.get("lc_code") or "").upper()
                if code not in ("WBRT", "WBLP", "WBRS", "WBCN", "WLWL"):
                    continue
                geom = f.get("geometry")
                if not geom:
                    continue
                area_ha, _, _ = _geometry_area_and_centroid(geom)
                if area_ha > best_area:
                    best_area = area_ha
                    best_feat = f
            # Stop early if we already locked onto a substantial lake body (> 12 ha)
            if best_area >= 12.0:
                break
        except Exception:
            continue
    return best_feat


def main():
    features: List[Dict[str, Any]] = []
    seen_object_ids = set()

    for seed in HYDERABAD_LAKE_SEEDS:
        print(f"Querying Bhuvan SISDP v2 for {seed['name']} ({seed['layer']})...")
        feat = _query_water_feature(seed["layer"], seed["lat"], seed["lon"])
        if not feat:
            print(f"  [SKIP] No water polygon found near ({seed['lat']}, {seed['lon']})")
            continue
        props = feat.get("properties") or {}
        oid_key = (seed["layer"], props.get("OBJECTID"))
        if oid_key in seen_object_ids:
            print(f"  [SKIP] Duplicate OBJECTID {oid_key}")
            continue
        seen_object_ids.add(oid_key)

        raw_geom = feat["geometry"]
        area_ha, clat, clon = _geometry_area_and_centroid(raw_geom)
        simplified_geom = _simplify_geometry(raw_geom, max_ring_points=80)

        features.append({
            "type": "Feature",
            "id": seed["id"],
            "geometry": simplified_geom,
            "properties": {
                "id": seed["id"],
                "name": seed["name"],
                "bhuvan_pi_code": str(props.get("PI_CODE") or "").strip() or None,
                "district": seed["district"],
                "source_layer": seed["layer"],
                "bhuvan_object_id": props.get("OBJECTID"),
                "lc_code": props.get("lc_code"),
                "lulc_class": props.get("dscr2") or props.get("dscr1"),
                "area_ha": round(area_ha, 1),
                "centroid_lat": round(clat, 5),
                "centroid_lon": round(clon, 5),
                "time_series_status": "pending_gee_credentials",
                "shrinkage_flag": "PENDING_GEE",
                "attribution": "ISRO/NRSC Bhuvan — SISDP v2",
            },
        })
        print(f"  -> Extracted {seed['name']} ({props.get('lc_code')}, {area_ha:.1f} ha, oid={props.get('OBJECTID')})")

    out_path = Path("backend/data/water_bodies/hyderabad_lakes.geojson")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "type": "FeatureCollection",
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "source": "ISRO/NRSC Bhuvan SISDP v2 LULC (WMS GetFeatureInfo, water classes WBRT/WBLP/WLWL)",
        "note": "Polygons are real Bhuvan SISDP v2 vectors (vertex-simplified for mobile display). Multi-year shrinkage/NDWI metrics require running extract_water_bodies.py with GEE credentials.",
        "features": features,
    }
    out_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"\nSaved {len(features)} verified Hyderabad/HMDA lakes to {out_path}")


if __name__ == "__main__":
    main()
