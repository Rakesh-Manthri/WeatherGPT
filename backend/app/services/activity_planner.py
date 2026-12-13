from datetime import datetime, time, timedelta, timezone
import math
from typing import Literal
from zoneinfo import ZoneInfo

import httpx
from pydantic import BaseModel, Field


WEATHER = "https://api.open-meteo.com/v1/forecast"
AIR = "https://air-quality-api.open-meteo.com/v1/air-quality"
WEATHER_UNITS = {"apparent_temperature": "°C", "wind_speed_10m": "km/h", "precipitation_probability": "%"}
AIR_UNITS = {"us_aqi": "USAQI"}


class RunPreferences(BaseModel):
    day: Literal["today", "tomorrow"] = "tomorrow"
    max_heat_c: float = Field(28, ge=-50, le=60)
    max_wind_kmh: float = Field(25, ge=0, le=200)
    max_rain_pct: float = Field(30, ge=0, le=100)
    max_aqi: float = Field(100, ge=0, le=500)


def _hourly_rows(payload, units, lat, lon):
    # Reject wrong units, a misplaced grid, duplicate timestamps and malformed arrays.
    if not (abs(payload["latitude"] - lat) <= 1.5 and
            abs((payload["longitude"] - lon + 180) % 360 - 180) <= 1.5):
        raise ValueError("Different forecast location")
    hourly = payload["hourly"]
    times = hourly["time"]
    returned_units = payload["hourly_units"]
    if returned_units.get("time") != "unixtime" or not isinstance(times, list) or not times:
        raise ValueError("Expected hourly Unix timestamps")
    for field, unit in units.items():
        if returned_units.get(field) != unit or not isinstance(hourly[field], list) or len(hourly[field]) != len(times):
            raise ValueError("Incomplete hourly series or unsupported units")
    rows = {}
    for i, stamp in enumerate(times):
        if type(stamp) is not int or (i and (stamp <= times[i - 1] or (stamp - times[i - 1]) % 3600)):
            raise ValueError("Invalid hourly timestamp")
        row = {field: hourly[field][i] for field in units}
        if any(type(v) not in (int, float) or not math.isfinite(v) for v in row.values()):
            continue
        if not 0 <= row.get("precipitation_probability", 0) <= 100:
            continue
        if row.get("wind_speed_10m", 0) < 0 or row.get("us_aqi", 0) < 0:
            continue
        rows[stamp] = row
    return rows


def rank_windows(weather, air, lat, lon, prefs, now):
    zone = ZoneInfo(weather["timezone"])
    target = now.astimezone(zone).date() + timedelta(days=prefs.day == "tomorrow")
    met = _hourly_rows(weather, WEATHER_UNITS, lat, lon)
    aqi = _hourly_rows(air, AIR_UNITS, lat, lon)
    limits = {"heat_c": prefs.max_heat_c, "wind_kmh": prefs.max_wind_kmh,
              "rain_pct": prefs.max_rain_pct, "us_aqi": prefs.max_aqi}
    # Fixed scales compare margins across unlike units. Higher minimum margin wins.
    scales = {"heat_c": 10, "wind_kmh": 25, "rain_pct": 100, "us_aqi": 100}
    candidates = []
    complete = 0
    eligible = 0
    # Generate all eligible starts independently of gaps in the provider response.
    opening = int(datetime.combine(target, time(6), zone).timestamp())
    closing = int(datetime.combine(target, time(21), zone).timestamp())
    reference = weather["hourly"]["time"][0]
    for start in range(opening, closing - 45 * 60 + 1, 15 * 60):
        if start < now.timestamp():
            continue
        eligible += 1
        end = start + 45 * 60
        hour = start - (start - reference) % 3600
        # Include both bounding hourly samples. Rain probability is labeled by
        # the end of the preceding hour, so exclude the first rain sample.
        stamps = range(hour, end + 3600, 3600)
        if any(t not in met or t not in aqi for t in stamps):
            continue
        complete += 1
        peaks = {
            "heat_c": max(met[t]["apparent_temperature"] for t in stamps),
            "wind_kmh": max(met[t]["wind_speed_10m"] for t in stamps),
            "rain_pct": max(met[t]["precipitation_probability"] for t in stamps[1:]),
            "us_aqi": max(aqi[t]["us_aqi"] for t in stamps),
        }
        margins = {key: (limit - peaks[key]) / scales[key] for key, limit in limits.items()}
        limiting = min(margins, key=margins.get)
        if margins[limiting] >= 0:
            candidates.append((margins[limiting], start, end, {
                "start": datetime.fromtimestamp(start, zone).isoformat(),
                "end": datetime.fromtimestamp(end, zone).isoformat(),
                "sample_times": [datetime.fromtimestamp(t, zone).isoformat() for t in stamps],
                "peaks": peaks, "limiting_factor": limiting,
            }))
    selected = []
    for _, start, end, window in sorted(candidates, key=lambda x: (-x[0], x[1])):
        if selected and start < selected[0][1] and end > selected[0][0]:
            continue
        selected.append((start, end, window))
        if len(selected) == 2:
            break
    if selected:
        status, message = "available", "Ranked by the smallest margin to your limits."
    elif complete:
        status, message = "no_match", "No fully covered window meets all four limits."
    elif eligible == 0:
        status, message = "no_match", "No remaining 45-minute window in today's search hours."
    else:
        status, message = "unavailable", "Insufficient matching hourly weather and AQI for this date."
    return {"status": status, "message": message, "date": str(target), "timezone": zone.key,
            "limits": limits, "complete_windows": complete, "candidate_windows": eligible,
            "windows": [window for _, _, window in selected]}


def plan_run(lat, lon, preferences):
    common = {"latitude": lat, "longitude": lon, "forecast_days": 3, "timezone": "auto", "timeformat": "unixtime"}
    evidence = {"source": "Open-Meteo weather and air-quality forecasts", "latitude": lat, "longitude": lon,
                "source_urls": [WEATHER, AIR], "duration_minutes": 45, "issued_at": None}
    try:
        with httpx.Client(timeout=6) as client:
            weather = client.get(WEATHER, params={**common, "hourly": ",".join(WEATHER_UNITS),
                                                  "wind_speed_unit": "kmh", "temperature_unit": "celsius"})
            weather.raise_for_status()
            air = client.get(AIR, params={**common, "hourly": "us_aqi"})
            air.raise_for_status()
        now = datetime.now(timezone.utc)
        result = rank_windows(weather.json(), air.json(), lat, lon, preferences, now)
        return {**evidence, **result, "retrieved_at": now.isoformat()}
    except (httpx.HTTPError, KeyError, ValueError, TypeError, AttributeError, OverflowError, OSError):
        return {**evidence, "status": "unavailable", "windows": [],
                "message": "Hourly weather and air-quality forecasts could not be verified for this place."}
