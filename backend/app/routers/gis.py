"""
WeatherGPT — GIS & Bhuvan Phase A Endpoints

Proxies and caches verified no-login ISRO/NRSC Bhuvan WMS layers and exposes
terrain/LULC flood-vulnerability signals for maps, geofenced alerts, and RAG.
"""

from fastapi import APIRouter, HTTPException, Query, Response

from ..config import settings
from ..services.bhuvan_service import bhuvan_service
from ..services.water_body_service import water_body_service

router = APIRouter()


@router.get("/bhuvan/layers")
async def list_bhuvan_layers():
    """Return the allowlisted Phase A Bhuvan WMS layer catalog and Phase B status."""
    return {
        "enabled": settings.BHUVAN_ENABLED,
        "layers": bhuvan_service.list_layers(),
        "attribution": "ISRO/NRSC Bhuvan (SISDP v2 / SDV)",
        "phase_b": bhuvan_service.get_phase_b_status(),
    }


@router.get("/bhuvan/legend/{layer_id}")
async def get_bhuvan_layer_legend(layer_id: str):
    """Return structured legend classes and hex colors for an allowlisted Bhuvan layer."""
    spec = bhuvan_service.get_layer_spec(layer_id)
    if spec is None:
        raise HTTPException(status_code=404, detail=f"Unknown Bhuvan layer '{layer_id}'.")
    return {
        "layer_id": spec.id,
        "title": spec.title,
        "wms_layer": spec.wms_layer,
        "attribution": spec.attribution,
        "legend": list(spec.legend),
    }


@router.get("/bhuvan/tiles/{layer_id}/{z}/{x}/{y}.png")
async def proxy_bhuvan_wms_tile(
    layer_id: str,
    z: int,
    x: int,
    y: int,
    size: int = Query(default=256, description="Tile pixel size (256 or 512)"),
):
    """
    XYZ slippy-map tile proxy translating tile indices to EPSG:3857 WMS GetMap
    requests against allowlisted public Bhuvan servers with memory + disk caching.
    """
    if size not in (256, 512):
        raise HTTPException(status_code=400, detail="Tile size must be 256 or 512.")
    try:
        png_bytes, cache_status, max_age = await bhuvan_service.get_wms_tile(
            layer_id=layer_id, z=z, x=x, y=y, size=size
        )
    except KeyError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    return Response(
        content=png_bytes,
        media_type="image/png",
        headers={
            "Cache-Control": f"public, max-age={max_age}",
            "X-Bhuvan-Cache": cache_status,
            "X-Bhuvan-Layer": layer_id,
        },
    )


@router.get("/bhuvan/vulnerability")
async def get_bhuvan_flood_vulnerability(
    lat: float = Query(..., ge=-90.0, le=90.0, description="Latitude in decimal degrees"),
    lon: float = Query(..., ge=-180.0, le=180.0, description="Longitude in decimal degrees"),
):
    """
    Evaluate built-up land cover + low-slope waterlogging vulnerability at a point
    using Bhuvan SISDP v2 LULC and Telangana slope (with GEE fallback when live),
    enriched with nearby tracked water-body buffer risk.
    """
    vuln = await bhuvan_service.get_flood_vulnerability_async(lat=lat, lon=lon)
    nearby = water_body_service.get_nearby_water_body_risk(lat, lon, radius_km=3.0)
    vuln["nearby_water_bodies"] = nearby
    return vuln


@router.get("/water-bodies")
async def list_water_bodies(
    district: str = Query(default="ALL", description="Optional district filter (e.g. Hyderabad, Rangareddy)"),
):
    """Return GeoJSON FeatureCollection of tracked Bhuvan SISDP v2 water bodies."""
    return water_body_service.get_feature_collection(district=district)


@router.get("/water-bodies/nearby")
async def get_nearby_water_bodies(
    lat: float = Query(..., ge=-90.0, le=90.0),
    lon: float = Query(..., ge=-180.0, le=180.0),
    radius_km: float = Query(default=3.0, ge=0.2, le=25.0),
):
    """Return tracked water bodies within `radius_km` of coordinates and buffer-risk flag."""
    return water_body_service.get_nearby_water_body_risk(lat, lon, radius_km=radius_km)


@router.get("/water-bodies/{lake_id}/timeseries")
async def get_water_body_timeseries(lake_id: str):
    """Return historical extent, shrinkage trend, and buffer capacity for a single lake."""
    result = water_body_service.get_lake_timeseries(lake_id)
    if result is None:
        raise HTTPException(status_code=404, detail=f"Water body '{lake_id}' not found.")
    return result
