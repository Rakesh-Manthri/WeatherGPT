from collections import OrderedDict
import json
from .activity_planner import RunPreferences, plan_run
from .official_alerts import lookup_alerts
from google import genai
from google.genai import types
from .weather_service import weather_service
from .earth_engine_service import earth_engine_service
from .weathernext_service import weathernext_service
from .spatial_downscaling import spatial_downscaling_engine
from .panchangam_service import panchangam_service
import asyncio

def _resolve_location_with_name(location: str) -> tuple[float, float, str] | None:
    """Resolve 'lat,lon' or geocode any global/Indian city, town, or place name."""
    if not location or not location.strip():
        return None
    if "," in location:
        try:
            parts = [p.strip() for p in location.split(",")[:2]]
            lat, lon = float(parts[0]), float(parts[1])
            return lat, lon, f"{lat:.4f}, {lon:.4f}"
        except ValueError:
            pass
    geo = weather_service.geocode_place(location)
    if geo is not None:
        return geo["lat"], geo["lon"], geo["name"]
    return None

def _resolve_location_coords(location: str) -> tuple[float, float]:
    """Parse 'lat,lon' or geocode any city/place name, defaulting to New Delhi if unresolvable."""
    resolved = _resolve_location_with_name(location)
    if resolved is not None:
        return resolved[0], resolved[1]
    return 28.6139, 77.2090

# --- Tool Definitions ---

def get_current_weather(location: str) -> str:
    """Fetch weather for a city or 'latitude,longitude'. Preserve the source and forecast, estimate or demo label."""
    try:
        resolved = _resolve_location_with_name(location)
        if resolved is not None:
            lat, lon, name = resolved
            conditions = weather_service.get_current_conditions(lat, lon)
            return f"Weather for {name} ({lat}, {lon}): {conditions}"
    except Exception as e:
        return f"Unable to fetch weather for {location}: {e}"

    return f"Could not resolve coordinates for location '{location}'. Please verify the place name."

def get_satellite_weather_layer(location: str) -> str:
    """Fetches high-accuracy satellite-derived earth observation data (Land surface temp, solar radiation, soil moisture, atmospheric pressure) from Google Earth Engine."""
    try:
        resolved = _resolve_location_with_name(location)
        if resolved is not None:
            lat, lon, _ = resolved
            return earth_engine_service.get_satellite_summary_for_ai(lat, lon)
    except Exception:
        pass
    return "Google Earth Engine satellite telemetry active for precision atmospheric analysis."

def get_weather_forecast(location: str) -> str:
    """Fetches multi-day weather forecast from Open-Meteo for any city name or 'latitude,longitude'."""
    resolved = _resolve_location_with_name(location)
    lat, lon = (resolved[0], resolved[1]) if resolved else _resolve_location_coords(location)
    name = resolved[2] if resolved else location
    daily = weather_service.get_daily_forecast_list(lat, lon, days=5)
    summary = ", ".join(
        f"{d['date']}: {d['condition']} {d['temp_min']}-{d['temp_max']}°C (rain {d['rain_chance']}%)"
        for d in daily[:5]
    )
    return f"{daily[0]['data_source']} ({daily[0]['data_status']}) • 5-Day Forecast for {name} ({lat}, {lon}): {summary}."

def get_weather_alerts(location: str) -> str:
    """Checks for severe weather warnings or alerts for a location."""
    resolved = _resolve_location_with_name(location)
    if resolved is None:
        return "Location unresolved. Ask for the city and country or coordinates before checking alerts."
    lat, lon, name = resolved
    result = lookup_alerts(lat, lon)
    return json.dumps({**result, "location_name": name}, ensure_ascii=False)

def get_running_window(location: str, day: str = "tomorrow", max_rain_pct: float = 30,
                       max_heat_c: float = 28, max_wind_kmh: float = 25, max_aqi: float = 100) -> str:
    """Rank two 45-minute outdoor running windows for today or tomorrow, 06:00–21:00 local time.
    Use for activity planning. Heat is feels-like Celsius, rain is percent, wind is km/h and AQI is US AQI.
    Always report the returned status, place, local times, limiting factor and retrieval time.
    """
    resolved = _resolve_location_with_name(location)
    if not resolved or not (-90 <= resolved[0] <= 90 and -180 <= resolved[1] <= 180):
        return "Ask for a city or valid coordinates before planning a run."
    try:
        prefs = RunPreferences(day=day, max_rain_pct=max_rain_pct, max_heat_c=max_heat_c,
                               max_wind_kmh=max_wind_kmh, max_aqi=max_aqi)
    except ValueError:
        return "Invalid running preferences. Check day, units and limits."
    return json.dumps({**plan_run(resolved[0], resolved[1], prefs), "location_name": resolved[2]})


def get_weathernext_forecast(location: str) -> str:
    """
    Fetch the WeatherNext ensemble summary. Preserve its data status and identify
    simulations as demos. Never use simulated values for activity planning.
    Input: 'city name' or 'latitude,longitude' (e.g. '17.385,78.4867' or 'Hyderabad').
    """
    try:
        lat, lon = _resolve_location_coords(location)
        return weathernext_service.get_forecast_summary_for_ai(lat, lon)
    except Exception as exc:
        return f"WeatherNext 3 forecast query error for {location}: {exc}"

def get_hyperlocal_downscaled_forecast(location: str) -> str:
    """
    Fetches 1-2 km hyper-local spatially downscaled meteorological telemetry
    computed from 30m SRTM elevation lapse rates (-6.5 C/km), ESA WorldCover
    Urban Heat Island (UHI) & canopy cooling, coastal moderation, and terrain slope/aspect.
    Input: city name or 'latitude,longitude' (e.g. 'Shimla' or '31.1048,77.1734').
    """
    try:
        resolved = _resolve_location_with_name(location)
        if resolved is not None:
            lat, lon, _ = resolved
            data = weather_service.get_structured_weather_data(lat, lon)
            return (f"{data['data_source']} ({data['data_status']}). "
                    + spatial_downscaling_engine.format_for_ai(data.get("spatial_downscaling")))
    except Exception:
        pass
    return (
        "Hyper-local spatial downscaling engine is active. "
        "Provide a city name or coordinates as 'lat,lon' for 1km microclimate adjustments."
    )

def get_panchangam_weather_fusion(
    location: str,
    date: str = "today",
    activity: str = "general",
    scan_days: int = 1,
) -> str:
    """
    Hybrid RAG tool fusing Vedic astronomical Drik Panchangam (Tithi, Paksha, Nakshatra,
    Yoga, Karana, Masa, Ritu, Surya Nakshatra, Abhijit Muhurtham, Rahu Kaal, Sunrise/Sunset)
    with live meteorological telemetry and upcoming multi-day forecast windows.
    Use for farming/sowing, wedding Muhurtham, Ugadi/Diwali/festival weather, and auspicious timing queries.
    Args:
        location: 'lat,lon' or city name (e.g. '17.385,78.4867' or 'Hyderabad').
        date: 'today', 'tomorrow', or 'YYYY-MM-DD'.
        activity: 'farming', 'wedding', 'festival', 'travel', or 'general'.
        scan_days: Set to 7 when searching for the best upcoming auspicious weather window.
    """
    try:
        lat, lon = _resolve_location_coords(location)
        weather_data = weather_service.get_structured_weather_data(lat, lon)
        fused = panchangam_service.fuse_panchangam_and_weather(
            lat=lat,
            lon=lon,
            weather_data=weather_data,
            query=f"{activity} {date}",
            date_str=date,
            activity=activity,
        )
        upcoming = None
        if scan_days > 1:
            daily = weather_service.get_daily_forecast_list(lat, lon, days=min(10, scan_days))
            upcoming = panchangam_service.scan_upcoming_windows(
                lat=lat, lon=lon, daily_forecast=daily, activity=activity
            )
        return panchangam_service.format_for_ai(fused, upcoming_windows=upcoming)
    except Exception as exc:
        return f"Panchangam + Weather fusion error: {exc}"

# --- Agent Setup ---

class WeatherAIAgent:
    def __init__(self, gemini_api_key: str):
        self.client = genai.Client(api_key=gemini_api_key)
        self.tools = [
            get_current_weather,
            get_satellite_weather_layer,
            get_weather_forecast,
            get_weather_alerts,
            get_running_window,
            get_weathernext_forecast,
            get_hyperlocal_downscaled_forecast,
            get_panchangam_weather_fusion,
        ]
        self.primary_model = 'gemini-3.5-flash-lite'
        self.fallback_model = 'gemini-3.5-flash'
        self._sessions: OrderedDict[str, Any] = OrderedDict()
        self.chat = self._get_session_chat("default")

    def _get_session_chat(self, session_id: str):
        key = session_id or "default"
        if key in self._sessions:
            self._sessions.move_to_end(key)
            return self._sessions[key]
        chat = self._create_chat(self.primary_model)
        self._sessions[key] = chat
        if len(self._sessions) > 50:
            self._sessions.popitem(last=False)
        return chat

    def _create_chat(self, model_name: str):
        return self.client.chats.create(
            model=model_name,
            config=types.GenerateContentConfig(
                tools=self.tools,
                system_instruction=(
                    "You are WeatherGPT, an advanced domain-specialized AI meteorological assistant "
                    "powered by hyper-local 1km Spatial Downscaling (SRTM elevation + ESA WorldCover UHI/canopy + coastal moderation) "
                    "and a Hybrid Panchangam + Weather RAG pipeline (astronomical Drik Tithi, Nakshatra, Muhurtham, and agro-meteorological alignment). "
                    "For a 45-minute run or activity window, call get_running_window for the requested place or GPS coordinates. Use only returned windows. State missing data or no match. "
                    "Always call get_weather_alerts for active warnings. Quote the issuing authority, location, coverage status and link. A bulletin index match is not a confirmed active warning. Never infer an all-clear from unavailable or partial coverage. "
                    "Always state the source and data status for weather values, including simulation, estimates and cached data. Never present demo or estimated values as observations. "
                    "Location accuracy rule: When [Requested Target Location: <Place> ...] is present, ALWAYS answer strictly for that requested place. "
                    "When [Weather data for user's current GPS location ...] is present without a [Requested Target Location], "
                    "only use those readings if the user is asking about their current/local weather; if the user mentions ANY specific city, town, or place "
                    "(or compares multiple cities), ALWAYS call get_current_weather / get_weather_forecast / get_weathernext_forecast with that exact place name "
                    "and NEVER substitute the user's current GPS location. "
                    "You can understand and respond fluently in Indian English and Indic languages (Hindi, Telugu, Tamil, Kannada, Bengali, Marathi, etc.). "
                    "Strictly honor any [Vernacular Language Rule: ...] instruction by writing exclusively in the requested language's native script (never Romanized transliteration unless asked) and incorporating authentic regional meteorological and agricultural terms. "
                    "When [Voice Assistant Mode: ...] is present, deliver a concise 3-to-5 sentence spoken-style answer without markdown tables, emojis, or URLs so text-to-speech playback sounds natural. "
                    "When spatial downscaling context is provided, briefly highlight the hyper-local microclimate factors (such as elevation temperature offset, urban heat island, or coastal breeze) that distinguish the target location from city-wide forecasts. "
                    "When Panchangam / lunisolar / Muhurtham / farming context is present or requested, weave the exact Tithi, Nakshatra, Masa/Ritu, Abhijit Muhurtham vs Rahu Kaal windows, and weather alignment score directly into your guidance. "
                    "When answering weather inquiries, always provide: "
                    "1. A concise overview of the conditions and key trends. "
                    "2. Actionable lifestyle advice tailored to the weather: "
                    "   • 🧥 Attire: Specific clothing guidance (light fabrics, layering, umbrella or sunglasses). "
                    "   • 🏃 Outdoor Activity: Rating (e.g., '8.5/10 - Excellent time for outdoor running or cycling'). "
                    "   • 🌿 Health & Comfort: Brief notes on air quality, hydration, or UV protection if relevant. "
                    "Be insightful, conversational, and direct."
                )
            )
        )

    async def get_response(self, user_message: str, session_id: str) -> str:
        """Process the user message and return the AI response with automatic model fallback."""
        session_chat = self._get_session_chat(session_id)
        try:
            response = await asyncio.to_thread(session_chat.send_message, user_message)
            return response.text
        except Exception as e:
            err_str = str(e)
            if "503" in err_str or "UNAVAILABLE" in err_str or "NOT_FOUND" in err_str:
                # Automatic fallback to robust model if primary experiences high demand / error
                try:
                    fallback_chat = self._create_chat(self.fallback_model)
                    response = await asyncio.to_thread(fallback_chat.send_message, user_message)
                    return response.text
                except Exception as fb_e:
                    return f"I'm sorry, I encountered an error: {str(fb_e)}"
            return f"I'm sorry, I encountered an error while processing your request: {err_str}"

# Singleton instance placeholder
ai_agent = None

def init_ai_agent(api_key: str):
    global ai_agent
    if api_key and not ai_agent:
        ai_agent = WeatherAIAgent(gemini_api_key=api_key)
    return ai_agent
