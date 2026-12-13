from fastapi import APIRouter, Query, HTTPException
from pydantic import Field
from ..services.activity_planner import RunPreferences, plan_run
from typing import Optional
from ..services.weather_service import weather_service
from ..services.spatial_downscaling import spatial_downscaling_engine
from ..services.panchangam_service import panchangam_service
from ..services.weathernext_service import weathernext_service

router = APIRouter()

class RunRequest(RunPreferences):
    place: Optional[str] = Field(None, min_length=2, max_length=120)
    lat: Optional[float] = Field(None, ge=-90, le=90)
    lon: Optional[float] = Field(None, ge=-180, le=180)


@router.post("/activity-plan")
def activity_plan(request: RunRequest):
    lat, lon = request.lat, request.lon
    if request.place:
        resolved = weather_service.geocode_place(request.place)
        if not resolved:
            raise HTTPException(422, "Could not resolve that place. Try a city and country.")
        lat, lon = resolved["lat"], resolved["lon"]
        name = resolved["display_name"]
    elif lat is not None and lon is not None:
        name = f"{lat:.4f}, {lon:.4f}"
    else:
        raise HTTPException(422, "Choose a city or provide both coordinates.")
    return {**plan_run(lat, lon, request), "location_name": name}


@router.get("/current")
async def get_current_weather(
    lat: float,
    lon: float,
    provider: Optional[str] = Query(None, description="Primary provider preference: 'weathernext' or 'openmeteo'"),
):
    data = weather_service.get_structured_weather_data(lat, lon, provider=provider)
    return {
        "location": {"lat": lat, "lon": lon},
        "data_source": data.get("data_source"),
        "data_status": data.get("data_status"),
        "retrieved_at": data.get("retrieved_at"),
        "valid_at": data.get("valid_at"),
        "timezone": data.get("timezone"),
        "is_weathernext_primary": data.get("is_weathernext_primary", False),
        "temperature_c": data["temperature"],
        "apparent_temperature_c": data["apparent_temperature"],
        "condition": data["condition"],
        "humidity": data["humidity"],
        "wind_kph": data["wind_speed"],
        "rain_chance": data["rain_chance"],
        "aqi": data["aqi"],
        "ensemble_spread_c": data.get("ensemble_spread_c"),
        "ensemble_members": data.get("ensemble_members"),
        "spatial_downscaling": data.get("spatial_downscaling"),
        "weathernext_forecast": data.get("weathernext_forecast"),
    }

@router.get("/downscale")
async def downscale_point_weather(
    lat: float,
    lon: float,
    coarse_temp_c: Optional[float] = None,
    coarse_elev_m: Optional[float] = None,
    wind_speed_kmh: Optional[float] = None,
    humidity_pct: Optional[float] = None,
    is_day: Optional[bool] = None,
):
    """
    Hyper-local 1km Spatial Downscaling Engine endpoint.
    If coarse_temp_c is omitted, fetches live regional weather telemetry and
    returns the full 11-25km -> 1km physical & geospatial downscaling breakdown.
    """
    if coarse_temp_c is None:
        data = weather_service.get_structured_weather_data(lat, lon)
        return {
            "location": {"lat": lat, "lon": lon},
            "mode": data["data_status"],
            "data_source": data["data_source"],
            "retrieved_at": data["retrieved_at"],
            "temperature_c": data["temperature"],
            "raw_temperature_c": data.get("raw_temperature", data["temperature"]),
            "wind_kph": data["wind_speed"],
            "pressure_hpa": data["pressure"],
            "spatial_downscaling": data.get("spatial_downscaling"),
        }

    profile = spatial_downscaling_engine.get_terrain_profile(
        lat, lon, fallback_elevation_m=coarse_elev_m
    )
    zone = spatial_downscaling_engine.classify_microclimate_zone(profile)
    result = spatial_downscaling_engine.downscale_point(
        lat=lat,
        coarse_temp_c=coarse_temp_c,
        profile=profile,
        baseline_elevation_m=coarse_elev_m,
        humidity_pct=humidity_pct if humidity_pct is not None else 60.0,
        wind_speed_kmh=wind_speed_kmh if wind_speed_kmh is not None else 10.0,
        is_day=True if is_day is None else is_day,
    )
    return {
        "location": {"lat": lat, "lon": lon},
        "mode": "custom_coarse_grid",
        "microclimate_zone": zone,
        "terrain_profile": profile,
        **result,
    }

@router.get("/forecast")
async def get_forecast(
    lat: float,
    lon: float,
    days: int = Query(default=7, ge=1, le=14),
):
    data = weather_service.get_structured_weather_data(lat, lon)
    daily_forecast = weather_service.get_daily_forecast_list(lat, lon, days=days)
    return {
        "location": {"lat": lat, "lon": lon},
        "current": data,
        "hourly_status": data.get("hourly_status", "unknown"),
        "hourly_source": data.get("data_source"),
        "hourly": data["hourly"],
        "forecast": daily_forecast,
        "weathernext_forecast": data.get("weathernext_forecast"),
    }


@router.get("/weathernext/diagnose")
async def diagnose_weathernext():
    """Diagnostic probe checking GCS access, service account permissions, and operational mode."""
    return weathernext_service.diagnose()


@router.get("/weathernext")
async def get_weathernext_forecast(
    lat: float = Query(ge=-90, le=90),
    lon: float = Query(ge=-180, le=180),
):
    """Return the WeatherNext 3 ensemble forecast, or its explicit standby/fallback status."""
    return weathernext_service.get_forecast(lat, lon)

@router.get("/panchangam")
async def get_panchangam_weather_fusion(
    lat: float = 17.3850,
    lon: float = 78.4867,
    date: Optional[str] = None,
    activity: str = "general",
    days: int = 1,
):
    """
    Hybrid RAG Panchangam + Weather Fusion endpoint (F2.1).
    Returns astronomical Drik Panchangam (Tithi, Nakshatra, Yoga, Karana, Masa, Ritu,
    Abhijit Muhurtham, Rahu Kaal), fused meteorological alignment, RAG context, and
    optional multi-day auspicious window rankings when days > 1.
    """
    weather_data = weather_service.get_structured_weather_data(lat, lon)
    fused = panchangam_service.fuse_panchangam_and_weather(
        lat=lat,
        lon=lon,
        weather_data=weather_data,
        query=activity,
        date_str=date,
        activity=activity,
    )
    if days > 1:
        daily = weather_service.get_daily_forecast_list(lat, lon, days=days)
        fused["upcoming_windows"] = panchangam_service.scan_upcoming_windows(
            lat=lat, lon=lon, daily_forecast=daily, activity=activity
        )
    return {
        "location": {"lat": lat, "lon": lon},
        "panchangam_fusion": fused,
    }


@router.get("/aqi-grid")
async def get_aqi_grid(
    lat: float = Query(17.3850, ge=-90, le=90),
    lon: float = Query(78.4867, ge=-180, le=180),
    radius_km: float = Query(25.0, ge=1.0, le=100.0),
):
    """
    AQI Heatmap Spatial Grid Endpoint (F9).
    Returns dispersion monitoring stations and AQI heat levels across the perimeter.
    """
    return weather_service.get_aqi_grid(lat=lat, lon=lon, radius_km=radius_km)
