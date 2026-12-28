import re
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel
from typing import Optional, Dict, Any
from ..services import ai_service
from ..services.weather_service import weather_service
from ..services.spatial_downscaling import spatial_downscaling_engine
from ..services.panchangam_service import is_panchangam_query, panchangam_service
from ..services.weathernext_service import weathernext_service
from ..services.indic_voice_service import indic_voice_service
from ..services.bhuvan_service import bhuvan_service, is_flood_or_terrain_query
from ..services.water_body_service import water_body_service
from ..services.threshold_service import threshold_service
from ..middleware.guardrails import LLMGuardrails

router = APIRouter()

class ChatRequest(BaseModel):
    message: str
    lat: float | None = None
    lon: float | None = None
    session_id: str | None = None
    language: str | None = None
    voice_mode: bool = False
    provider: str | None = None

class ChatResponse(BaseModel):
    reply: str
    weather_context_used: bool = False
    weather_data: Optional[Dict[str, Any]] = None
    tts_text: Optional[str] = None
    detected_language: Optional[str] = None
    tts_locale: Optional[str] = None
    stt_locale: Optional[str] = None

def is_weather_query(message: str) -> bool:
    """
    Determines whether a message is seeking meteorological, agricultural,
    panchangam, or outdoor forecast information, as opposed to small talk,
    greetings, or conversational acknowledgments.
    """
    msg = message.strip().lower()
    greetings = {
        "hi", "hello", "hey", "hola", "namaste", "vanakkam", "namaskaram",
        "good morning", "good afternoon", "good evening", "good night",
        "how are you", "how are you?", "who are you", "who are you?",
        "what can you do", "what can you do?", "help", "thanks", "thank you",
        "ok", "okay", "cool", "bye", "goodbye", "test", "testing"
    }
    cleaned = re.sub(r"[^\w\s]", "", msg)
    if cleaned in greetings:
        return False

    ascii_keywords = [
        "weather", "forecast", "temp", "temperature", "rain", "rainy", "raining",
        "raincoat", "precipitation", "umbrella", "shower", "showers", "downpour",
        "storm", "storms", "cyclone", "thunder", "thunderstorm", "lightning",
        "wind", "windy", "breeze", "gale", "humidity", "humid", "hot", "heat",
        "heatwave", "cold", "chill", "chilly", "sunny", "sun", "sunrise", "sunset",
        "cloud", "cloudy", "overcast", "fog", "foggy", "mist", "smog", "aqi",
        "air quality", "pollution", "pressure", "uv", "radar", "satellite",
        "monsoon", "climate", "drizzle", "hail", "snow", "flood", "flooding",
        "drought", "degrees", "celsius", "fahrenheit", "panchang", "panchangam",
        "tithi", "nakshatra", "muhurth", "muhurtham", "sow", "sowing", "crop",
        "crops", "farm", "farming", "outdoor", "wear", "jacket", "attire",
    ]
    indic_keywords = [
        "मौसम", "तापमान", "बारिश", "वर्षा", "हवा", "आंधी", "तूफान", "बादल",
        "వాతావరణం", "వర్షం", "ఎండ", "గాలి", "చలి", "ఉష్ణోగ్రత", "తుఫాను",
        "வானிலை", "மழை", "வெயில்", "காற்று",
        "हवामान", "पाऊस", "ऊन", "वारा",
    ]

    for kw in ascii_keywords:
        if re.search(rf"\b{re.escape(kw)}\b", msg):
            return True
    for kw in indic_keywords:
        if kw in msg:
            return True

    return False

@router.get("/languages")
async def get_supported_voice_languages():
    """Return supported Indic vernacular languages, BCP-47 STT/TTS locales, and sample voice queries."""
    return {"languages": indic_voice_service.get_supported_languages_metadata()}

@router.post("/completions", response_model=ChatResponse)
async def chat_completions(req: ChatRequest):
    # Guardrail: Defend against prompt injection, jailbreaks, and exfiltration
    is_safe, threat_type, refusal_msg = LLMGuardrails.evaluate_prompt(req.message)
    lang_spec = indic_voice_service.resolve_language(req.language, req.message)

    if not is_safe and refusal_msg:
        tts_text = indic_voice_service.sanitize_for_tts(refusal_msg, lang_spec)
        return ChatResponse(
            reply=refusal_msg,
            weather_context_used=False,
            weather_data=None,
            tts_text=tts_text,
            detected_language=lang_spec.english_name,
            tts_locale=lang_spec.tts_locale,
            stt_locale=lang_spec.stt_locale,
        )

    req.message = LLMGuardrails.sanitize_user_input(req.message)

    structured_weather: Optional[Dict[str, Any]] = None
    context_prefix = indic_voice_service.build_prompt_directive(
        lang_spec, voice_mode=req.voice_mode
    ) + " "

    # Fetch structured weather data: prioritize explicitly requested place over GPS coordinates
    lat = req.lat
    lon = req.lon
    location_name_override = ""
    using_requested_location = False

    requested_place = weather_service.resolve_requested_location(req.message)
    if requested_place is not None:
        lat = requested_place["lat"]
        lon = requested_place["lon"]
        location_name_override = requested_place["name"]
        using_requested_location = True

    if lat is not None and lon is not None:
        try:
            structured_weather = weather_service.get_structured_weather_data(
                lat,
                lon,
                location_name=location_name_override,
                provider=req.provider,
            )
            if using_requested_location:
                structured_weather["is_requested_location"] = True

            loc_label = structured_weather.get("location_name") or location_name_override or "Current Location"
            if using_requested_location:
                context_prefix += (
                    f"[Requested Target Location: {loc_label} ({lat}, {lon}). "
                    f"IMPORTANT: Answer specifically for {loc_label} using these meteorological readings and ignore the user's device GPS location: "
                )
            else:
                context_prefix += (
                    f"[Live Meteorological Telemetry for user's current GPS location {loc_label} ({lat}, {lon}) "
                    f"(if the user asked about a different city/place, ignore these GPS readings and call your weather tools for that requested place): "
                )
            context_prefix += (
                f"Temp={structured_weather['temperature']}°C, Condition={structured_weather['condition']}, "
                f"High={structured_weather['temp_max']}°C, Low={structured_weather['temp_min']}°C, "
                f"Humidity={structured_weather['humidity']}%, Wind={structured_weather['wind_speed']}km/h, "
                f"RainChance={structured_weather['rain_chance']}%, AQI={structured_weather['aqi']}] "
            )
            if structured_weather.get("spatial_downscaling"):
                context_prefix += (
                    f"[{spatial_downscaling_engine.format_for_ai(structured_weather['spatial_downscaling'])}] "
                )
            next_forecast = structured_weather.get("weathernext_forecast") or {}
            if next_forecast.get("status") == "live":
                context_prefix += (
                    "[WeatherNext 3 ensemble forecast: "
                    f"{next_forecast['temperature_2m_c']}°C, "
                    f"dew point {next_forecast['dewpoint_2m_c']}°C, "
                    f"wind {next_forecast['wind_speed_kmh']} km/h, "
                    f"1-hour precipitation {next_forecast['precipitation_1hr_mm']} mm, "
                    f"cloud cover {round(next_forecast['total_cloud_cover_fraction'] * 100)}%, "
                    f"ensemble spread ±{next_forecast['temperature_ensemble_spread_c']}°C.] "
                )
        except Exception as e:
            print(f"Error fetching telemetry: {e}")

    # Hybrid RAG: Attach Panchangam + Weather fusion when cultural/agro/muhurtham intent is detected
    is_panchangam = is_panchangam_query(req.message)
    if is_panchangam:
        try:
            p_lat = lat if lat is not None else 28.6139
            p_lon = lon if lon is not None else 77.2090
            msg_lower = req.message.lower()
            date_match = re.search(r"\b(\d{4}-\d{2}-\d{2})\b", req.message)
            date_hint = (
                date_match.group(1)
                if date_match
                else ("tomorrow" if "tomorrow" in msg_lower else "today")
            )
            fused_panchangam = panchangam_service.fuse_panchangam_and_weather(
                lat=p_lat,
                lon=p_lon,
                weather_data=structured_weather,
                query=req.message,
                date_str=date_hint,
            )
            upcoming_windows = None
            if any(w in msg_lower for w in ("week", "upcoming", "best", "when", "next")):
                daily = weather_service.get_daily_forecast_list(p_lat, p_lon, days=7)
                upcoming_windows = panchangam_service.scan_upcoming_windows(
                    lat=p_lat,
                    lon=p_lon,
                    daily_forecast=daily,
                    activity=fused_panchangam.get("activity_focus", "general"),
                )
                fused_panchangam["upcoming_windows"] = upcoming_windows[:5]

            if structured_weather is None:
                structured_weather = {}
            structured_weather["panchangam_fusion"] = fused_panchangam
            context_prefix += f"[{panchangam_service.format_for_ai(fused_panchangam, upcoming_windows)}] "
        except Exception as e:
            print(f"Error computing Panchangam fusion: {e}")

    # Bhuvan Phase A + M2 Water Bodies + M3 Historical Rainfall RAG
    is_terrain_flood = is_flood_or_terrain_query(req.message)
    if is_terrain_flood and lat is not None and lon is not None:
        try:
            vuln = await bhuvan_service.get_flood_vulnerability_async(lat, lon)
            if structured_weather is None:
                structured_weather = {}
            structured_weather["bhuvan_vulnerability"] = vuln
            context_prefix += f"[{bhuvan_service.format_for_ai(vuln)}] "
        except Exception as e:
            print(f"Error computing Bhuvan vulnerability context: {e}")
        try:
            lake_risk = water_body_service.get_nearby_water_body_risk(lat, lon, radius_km=3.0)
            if lake_risk.get("lakes"):
                structured_weather["nearby_water_bodies"] = lake_risk
                context_prefix += f"[{water_body_service.format_for_ai(lake_risk)}] "
        except Exception as e:
            print(f"Error checking nearby water bodies: {e}")
        try:
            baseline = threshold_service.get_baseline(lat, lon)
            if baseline.get("status") == "calibrated":
                structured_weather["historical_rainfall_baseline"] = {
                    "matched_district": baseline["matched_district"],
                    "years_covered": baseline["years_covered"],
                    "calibrated_thresholds": baseline["calibrated_thresholds"],
                    "return_levels_1d_mm": baseline["return_periods"]["1d"]["return_levels_mm"],
                }
                context_prefix += f"[{threshold_service.format_for_ai(baseline)}] "
        except Exception as e:
            print(f"Error fetching historical rainfall baseline: {e}")

    has_weather_intent = bool(structured_weather) and (
        is_weather_query(req.message) or is_panchangam or is_terrain_flood
    )

    if not ai_service.ai_agent:
        # Fallback if Gemini key is missing
        fallback_reply = "AI agent is not initialized. Please check GEMINI_API_KEY."
        return ChatResponse(
            reply=fallback_reply,
            weather_context_used=has_weather_intent,
            weather_data=structured_weather if has_weather_intent else None,
            tts_text=indic_voice_service.sanitize_for_tts(fallback_reply, lang_spec),
            detected_language=lang_spec.english_name,
            tts_locale=lang_spec.tts_locale,
            stt_locale=lang_spec.stt_locale,
        )

    # Process via Generative AI
    reply = await ai_service.ai_agent.get_response(
        user_message=context_prefix + req.message,
        session_id=req.session_id or "default"
    )
    tts_text = indic_voice_service.sanitize_for_tts(reply, lang_spec)

    return ChatResponse(
        reply=reply,
        weather_context_used=has_weather_intent,
        weather_data=structured_weather if has_weather_intent else None,
        tts_text=tts_text,
        detected_language=lang_spec.english_name,
        tts_locale=lang_spec.tts_locale,
        stt_locale=lang_spec.stt_locale,
    )
