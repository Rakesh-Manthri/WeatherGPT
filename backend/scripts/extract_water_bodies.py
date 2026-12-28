"""
WeatherGPT — Milestone M2: Surface Water Body Time-Series Extractor (Earth Engine)

Two-source pipeline:
1. Reads verified real Hyderabad/HMDA lake polygons extracted from ISRO/NRSC Bhuvan
   SISDP v2 LULC (`backend/data/water_bodies/hyderabad_lakes.geojson`).
2. Queries Google Earth Engine:
   - `JRC/GSW1_4/GlobalSurfaceWater` (1984–2021 occurrence, seasonality, transition)
   - `COPERNICUS/S2_SR_HARMONIZED` (2018–present cloud-masked MNDWI & NDWI composites,
     pre-monsoon Mar–May & post-monsoon Oct–Dec)
   - `ESA/WorldCover/v200` (surrounding 250 m urban built-up buffer fraction)
3. Computes annual extent (ha), shrinkage trend (linear + Mann-Kendall), encroachment
   proxy, and remaining buffer capacity index. Writes `backend/data/water_bodies/timeseries.json`.

Honesty guard:
  If Google Earth Engine credentials are missing or uninitialized, this script exits
  cleanly with instructions instead of generating synthetic lake-shrinkage numbers.

Usage:
  backend/.venv/bin/python backend/scripts/extract_water_bodies.py \
      --input backend/data/water_bodies/hyderabad_lakes.geojson \
      --output backend/data/water_bodies/timeseries.json \
      --start-year 2018 --end-year 2026
"""

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List

# Allow running directly as a script
_ROOT = Path(__file__).resolve().parent.parent.parent
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from backend.app.services.earth_engine_service import earth_engine_service
from backend.app.services.water_body_service import (
    compute_buffer_capacity_index,
    compute_shrinkage_trend,
)


def _mask_s2_clouds(image):
    """Mask Sentinel-2 SR clouds/shadows using SCL band (3=shadow, 8/9=cloud, 10=cirrus)."""
    scl = image.select("SCL")
    mask = (
        scl.neq(3)
        .And(scl.neq(8))
        .And(scl.neq(9))
        .And(scl.neq(10))
        .And(scl.neq(1))  # saturated/defective
    )
    return image.updateMask(mask).divide(10000)


def _analyze_lake_ee(ee, feature: Dict[str, Any], start_year: int, end_year: int) -> Dict[str, Any]:
    props = feature.get("properties") or {}
    geom = ee.Geometry(feature["geometry"])
    analysis_geom = geom.buffer(100)  # small margin to capture edge expansion
    ring_250m = geom.buffer(250).difference(geom)

    # 1. Historical baseline: JRC Global Surface Water v1.4 (1984–2021)
    gsw = ee.Image("JRC/GSW1_4/GlobalSurfaceWater")
    occ = gsw.select("occurrence")
    seas = gsw.select("seasonality")
    pixel_area_ha = ee.Image.pixelArea().divide(10000.0)

    jrc_stats = ee.Dictionary({
        "mean_occurrence_pct": occ.reduceRegion(ee.Reducer.mean(), geom, scale=30, maxPixels=1e7).get("occurrence"),
        "mean_seasonality_months": seas.reduceRegion(ee.Reducer.mean(), geom, scale=30, maxPixels=1e7).get("seasonality"),
        "permanent_water_ha": pixel_area_ha.updateMask(occ.gte(80)).reduceRegion(
            ee.Reducer.sum(), analysis_geom, scale=30, maxPixels=1e7
        ).get("area"),
        "max_historical_water_ha": pixel_area_ha.updateMask(occ.gte(10)).reduceRegion(
            ee.Reducer.sum(), analysis_geom, scale=30, maxPixels=1e7
        ).get("area"),
    }).getInfo() or {}

    # 2. Surrounding 250 m urban built-up encroachment proxy (ESA WorldCover v200 class 50)
    wc = ee.ImageCollection("ESA/WorldCover/v200").first().select("Map")
    built_frac = (
        wc.eq(50)
        .reduceRegion(ee.Reducer.mean(), ring_250m, scale=10, maxPixels=1e7)
        .getInfo() or {}
    ).get("Map") or 0.0

    # 3. Annual Sentinel-2 SR Harmonized MNDWI water extent (pre- & post-monsoon)
    annual_extent: List[Dict[str, Any]] = []
    s2 = (
        ee.ImageCollection("COPERNICUS/S2_SR_HARMONIZED")
        .filterBounds(analysis_geom)
        .filter(ee.Filter.lt("CLOUDY_PIXEL_PERCENTAGE", 25))
        .map(_mask_s2_clouds)
    )

    for year in range(start_year, end_year + 1):
        season_vals: Dict[str, Any] = {"year": year}
        for label, m_start, m_end in [
            ("pre_monsoon_ha", f"{year}-03-01", f"{year}-05-31"),
            ("post_monsoon_ha", f"{year}-10-01", f"{year}-12-31"),
        ]:
            col = s2.filterDate(m_start, m_end)
            count = col.size().getInfo() or 0
            if count == 0:
                season_vals[label] = None
                continue
            comp = col.median()
            # MNDWI = (B3 Green - B11 SWIR) / (B3 + B11) suppresses built-up false positives
            mndwi = comp.normalizedDifference(["B3", "B11"])
            water_area = (
                pixel_area_ha.updateMask(mndwi.gt(0.0))
                .reduceRegion(ee.Reducer.sum(), analysis_geom, scale=20, maxPixels=1e7)
                .get("area")
                .getInfo()
            )
            season_vals[label] = round(float(water_area), 2) if water_area is not None else None
        # Primary trend series prefers post-monsoon full-tank extent
        season_vals["extent_ha"] = season_vals["post_monsoon_ha"] or season_vals["pre_monsoon_ha"]
        annual_extent.append(season_vals)

    trend = compute_shrinkage_trend(annual_extent)
    peak_ha = max(
        [float(jrc_stats.get("max_historical_water_ha") or 0.0)]
        + [float(r["extent_ha"]) for r in annual_extent if r.get("extent_ha") is not None]
    )
    latest_post = next(
        (float(r["post_monsoon_ha"]) for r in reversed(annual_extent) if r.get("post_monsoon_ha") is not None),
        float(props.get("area_ha") or 0.0),
    )
    buf = compute_buffer_capacity_index(
        peak_historical_ha=peak_ha,
        latest_post_monsoon_ha=latest_post,
        surrounding_built_up_fraction=float(built_frac),
    )

    return {
        "datasets": [
            "ISRO/NRSC Bhuvan SISDP v2 LULC",
            "JRC/GSW1_4/GlobalSurfaceWater",
            "COPERNICUS/S2_SR_HARMONIZED",
            "ESA/WorldCover/v200",
        ],
        "jrc_gsw_summary": {
            "years_covered": "1984-2021",
            "mean_occurrence_pct": round(float(jrc_stats.get("mean_occurrence_pct") or 0.0), 1),
            "mean_seasonality_months": round(float(jrc_stats.get("mean_seasonality_months") or 0.0), 1),
            "permanent_water_ha": round(float(jrc_stats.get("permanent_water_ha") or 0.0), 2),
            "max_historical_water_ha": round(float(jrc_stats.get("max_historical_water_ha") or 0.0), 2),
        },
        "encroachment_proxy": {
            "buffer_ring_m": 250,
            "surrounding_built_up_fraction": round(float(built_frac), 4),
            "source": "ESA/WorldCover/v200 (class 50)",
        },
        "annual_extent": annual_extent,
        "trend": trend,
        "buffer_capacity": buf,
    }


def main():
    parser = argparse.ArgumentParser(description="Extract Sentinel-2 & JRC GSW lake time series via Earth Engine.")
    parser.add_argument("--input", type=str, default="backend/data/water_bodies/hyderabad_lakes.geojson")
    parser.add_argument("--output", type=str, default="backend/data/water_bodies/timeseries.json")
    parser.add_argument("--start-year", type=int, default=2018)
    parser.add_argument("--end-year", type=int, default=2026)
    args = parser.parse_args()

    if not earth_engine_service.is_initialized:
        print(
            "[ERROR] Google Earth Engine is not initialized (service_account.json / EE creds absent).\n"
            "Configure GOOGLE_SERVICE_ACCOUNT_FILE and GOOGLE_CLOUD_PROJECT in backend/.env, then re-run.\n"
            "No synthetic lake-shrinkage data was written.",
            file=sys.stderr,
        )
        sys.exit(2)

    import ee

    geo_path = Path(args.input)
    if not geo_path.is_file():
        print(f"[ERROR] Input GeoJSON not found: {geo_path}", file=sys.stderr)
        sys.exit(1)

    collection = json.loads(geo_path.read_text(encoding="utf-8"))
    results: Dict[str, Any] = {}
    for feat in collection.get("features") or []:
        lake_id = (feat.get("properties") or {}).get("id")
        lake_name = (feat.get("properties") or {}).get("name")
        print(f"Analyzing {lake_name} ({lake_id}) via GEE...")
        results[lake_id] = _analyze_lake_ee(ee, feat, args.start_year, args.end_year)
        print(f"  -> trend={results[lake_id]['trend'].get('shrinkage_flag')}, buffer={results[lake_id]['buffer_capacity'].get('level')}")

    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(
        json.dumps(
            {
                "generated_at": datetime.now(timezone.utc).isoformat(),
                "years_covered": f"{args.start_year}-{args.end_year}",
                "lakes": results,
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    print(f"Wrote GEE water-body time series to {out_path}")


if __name__ == "__main__":
    main()
