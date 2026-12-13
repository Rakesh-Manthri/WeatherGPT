import httpx
import logging
import math
import re
from typing import Dict, Any, List, Tuple, Optional
from datetime import datetime, timezone, timedelta
from .earth_engine_service import earth_engine_service
from .weathernext_service import weathernext_service
from .spatial_downscaling import spatial_downscaling_engine

logger = logging.getLogger(__name__)

_BUILTIN_CITIES: Dict[str, Tuple[float, float, str]] = {
    "hyderabad": (17.3850, 78.4867, "Hyderabad"),
    "secunderabad": (17.4399, 78.4983, "Secunderabad"),
    "gachibowli": (17.4401, 78.3489, "Gachibowli"),
    "delhi": (28.6139, 77.2090, "Delhi"),
    "new delhi": (28.6139, 77.2090, "New Delhi"),
    "mumbai": (19.0760, 72.8777, "Mumbai"),
    "bengaluru": (12.9716, 77.5946, "Bengaluru"),
    "bangalore": (12.9716, 77.5946, "Bengaluru"),
    "chennai": (13.0827, 80.2707, "Chennai"),
    "kolkata": (22.5726, 88.3639, "Kolkata"),
    "pune": (18.5204, 73.8567, "Pune"),
    "ahmedabad": (23.0225, 72.5714, "Ahmedabad"),
    "jaipur": (26.9124, 75.7873, "Jaipur"),
    "lucknow": (26.8467, 80.9462, "Lucknow"),
    "varanasi": (25.3176, 82.9739, "Varanasi"),
    "tirupati": (13.6288, 79.4192, "Tirupati"),
    "visakhapatnam": (17.6868, 83.2185, "Visakhapatnam"),
    "vizag": (17.6868, 83.2185, "Visakhapatnam"),
    "vijayawada": (16.5062, 80.6480, "Vijayawada"),
    "warangal": (17.9689, 79.5941, "Warangal"),
    "karimnagar": (18.4386, 79.1288, "Karimnagar"),
    "nizamabad": (18.6725, 78.0941, "Nizamabad"),
    "khammam": (17.2473, 80.1514, "Khammam"),
    "guntur": (16.3067, 80.4365, "Guntur"),
    "rajahmundry": (17.0005, 81.8040, "Rajahmundry"),
    "nellore": (14.4426, 79.9865, "Nellore"),
    "kurnool": (15.8281, 78.0373, "Kurnool"),
    "kochi": (9.9312, 76.2673, "Kochi"),
    "cochin": (9.9312, 76.2673, "Kochi"),
    "thiruvananthapuram": (8.5241, 76.9366, "Thiruvananthapuram"),
    "trivandrum": (8.5241, 76.9366, "Thiruvananthapuram"),
    "chandigarh": (30.7333, 76.7794, "Chandigarh"),
    "bhopal": (23.2599, 77.4126, "Bhopal"),
    "indore": (22.7196, 75.8577, "Indore"),
    "patna": (25.5941, 85.1376, "Patna"),
    "bhubaneswar": (20.2961, 85.8245, "Bhubaneswar"),
    "guwahati": (26.1445, 91.7362, "Guwahati"),
    "surat": (21.1702, 72.8311, "Surat"),
    "nagpur": (21.1458, 79.0882, "Nagpur"),
    "mysuru": (12.2958, 76.6394, "Mysuru"),
    "mysore": (12.2958, 76.6394, "Mysuru"),
    "coimbatore": (11.0168, 76.9558, "Coimbatore"),
    "madurai": (9.9252, 78.1198, "Madurai"),
    "shimla": (31.1048, 77.1734, "Shimla"),
    "manali": (32.2432, 77.1892, "Manali"),
    "ooty": (11.4008, 76.7358, "Ooty"),
    "darjeeling": (27.0410, 88.2663, "Darjeeling"),
    "leh": (34.1526, 77.5771, "Leh"),
    "srinagar": (34.0837, 74.7973, "Srinagar"),
    "dehradun": (30.3165, 78.0322, "Dehradun"),
    "goa": (15.2993, 74.1240, "Goa"),
    "panaji": (15.4909, 73.8278, "Panaji"),
    "amritsar": (31.6340, 74.8723, "Amritsar"),
    "agra": (27.1767, 78.0081, "Agra"),
    "kanpur": (26.4499, 80.3319, "Kanpur"),
    "ranchi": (23.3441, 85.3096, "Ranchi"),
    "raipur": (21.2514, 81.6296, "Raipur"),
    "tokyo": (35.6762, 139.6503, "Tokyo"),
    "london": (51.5074, -0.1278, "London"),
    "new york": (40.7128, -74.0060, "New York"),
    "paris": (48.8566, 2.3522, "Paris"),
    "dubai": (25.2048, 55.2708, "Dubai"),
    "singapore": (1.3521, 103.8198, "Singapore"),
    "sydney": (-33.8688, 151.2093, "Sydney"),
    "melbourne": (-37.8136, 144.9631, "Melbourne"),
    "los angeles": (34.0522, -118.2437, "Los Angeles"),
    "san francisco": (37.7749, -122.4194, "San Francisco"),
    "chicago": (41.8781, -87.6298, "Chicago"),
    "seattle": (47.6062, -122.3321, "Seattle"),
    "toronto": (43.6532, -79.3832, "Toronto"),
    "berlin": (52.5200, 13.4050, "Berlin"),
    "beijing": (39.9042, 116.4074, "Beijing"),
    "seoul": (37.5665, 126.9780, "Seoul"),
    "bangkok": (13.7563, 100.5018, "Bangkok"),
    "oskaloosa": (41.2964, -92.6444, "Oskaloosa"),
}

_INDIC_CITY_ALIASES: Dict[str, str] = {
    "హైదరాబాద్": "hyderabad",
    "సికింద్రాబాద్": "secunderabad",
    "విజయవాడ": "vijayawada",
    "తిరుపతి": "tirupati",
    "విశాఖపట్నం": "visakhapatnam",
    "వరంగల్": "warangal",
    "బెంగళూరు": "bengaluru",
    "చెన్నై": "chennai",
    "ముంబై": "mumbai",
    "ఢిల్లీ": "delhi",
    "हैदराबाद": "hyderabad",
    "सिकंदराबाद": "secunderabad",
    "दिल्ली": "delhi",
    "नई दिल्ली": "new delhi",
    "मुंबई": "mumbai",
    "बेंगलुरु": "bengaluru",
    "बंगलौर": "bengaluru",
    "चेन्नई": "chennai",
    "कोलकाता": "kolkata",
    "पुणे": "pune",
    "वाराणसी": "varanasi",
    "जयपुर": "jaipur",
    "तिरुपति": "tirupati",
    "சென்னை": "chennai",
    "பெங்களூரு": "bengaluru",
    "மும்பை": "mumbai",
    "டெல்லி": "delhi",
}

_NON_PLACE_WORDS = {
    "the", "a", "an", "is", "are", "was", "were", "be", "been", "being",
    "what", "whats", "what's", "how", "hows", "how's", "where", "when", "which", "who",
    "tell", "give", "show", "get", "check", "find", "know", "see", "need", "want",
    "about", "like", "good", "bad", "nice", "fine", "great", "best", "worst",
    "should", "could", "would", "might", "may", "can", "will", "shall", "must",
    "wear", "wearing", "carry", "carrying", "bring", "pack", "go", "going", "do", "does", "did",
    "have", "has", "had", "i", "we", "they", "he", "she", "heavy", "light", "severe", "extreme",
    "pleasant", "dry", "wet", "outdoor", "indoor",
    "my", "our", "your", "his", "her", "their", "this", "that", "these", "those",
    "in", "at", "for", "of", "on", "to", "from", "with", "by", "and", "or", "not",
    "here", "there", "my location", "current location", "this location", "present location",
    "my area", "my city", "my town", "my place", "my village", "local area", "local", "home",
    "today", "today's", "todays", "tomorrow", "tomorrow's", "tomorrows", "yesterday",
    "tonight", "tonight's", "now", "right now", "morning", "afternoon",
    "evening", "night", "day", "days", "week", "weeks", "weekend", "month", "year",
    "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    "january", "february", "march", "april", "may", "june", "july", "august",
    "september", "october", "november", "december",
    "rain", "snow", "sun", "wind", "storm", "storms", "fog", "cloud", "clouds", "heat",
    "cold", "hot", "warm", "cool", "humid", "humidity", "weather", "forecast", "temperature",
    "temp", "aqi", "air quality", "climate", "monsoon", "summer", "winter", "spring",
    "autumn", "season", "conditions", "condition", "rainy", "windy", "sunny", "cloudy", "stormy",
    "chance", "probability", "chances", "level", "levels", "index", "speed", "uv",
    "celsius", "fahrenheit", "kelvin", "metric", "imperial", "km", "kmh", "mph", "percent",
    "english", "hindi", "telugu", "tamil", "marathi", "kannada", "bengali",
    "farming", "agriculture", "sowing", "crops", "crop", "wedding", "marriage", "travel",
    "outdoor", "outdoors", "indoors", "outside", "running", "jogging", "walking", "exercise",
    "fitness", "general", "clothing", "attire", "jacket", "umbrella",
    "world", "earth", "sky", "emergency", "help", "me", "you", "us", "them", "it",
    "detail", "details", "report", "summary", "alert", "alerts", "news", "map", "radar",
    "all", "course", "sure", "mind", "fun", "fact", "work", "time", "least", "most",
    "free", "particular", "example", "short", "brief", "advance", "person", "real",
    "case", "order", "addition", "end", "start", "beginning", "future", "past", "present",
    "area", "region", "place", "location", "city", "town", "village", "next", "current", "live",
    "panchang", "panchangam", "tithi", "nakshatra", "muhurtham", "muhurth",
}

_CLAUSE_STOP_RE = re.compile(
    r"\b(?:today|tomorrow|yesterday|tonight|right\s+now|now|currently|"
    r"this\s+(?:morning|afternoon|evening|night|week|weekend|month)|"
    r"next\s+(?:week|month|\d+\s+days?)|for\s+(?:the\s+)?next|"
    r"please|pls|plz|weather|forecast|temperature|temp|aqi|air\s+quality|"
    r"climate|conditions|humidity|wind|like|going|expected|is|are|was|were|"
    r"in|at|for|of|near|around|on|with|"
    r"and\s+(?:what|how|when|where|compare)|or\s+not)\b",
    re.IGNORECASE,
)

class WeatherService:
    def __init__(self):
        self.base_url = "https://api.open-meteo.com/v1/forecast"
        self.aqi_url = "https://air-quality-api.open-meteo.com/v1/air-quality"
        self.geocoding_url = "https://geocoding-api.open-meteo.com/v1/search"
        self.nominatim_url = "https://nominatim.openstreetmap.org/reverse"
        self.nominatim_search_url = "https://nominatim.openstreetmap.org/search"
        self._geocode_cache: Dict[Tuple[float, float], str] = {}
        self._forward_geocode_cache: Dict[str, Optional[Dict[str, Any]]] = {}
        self._headers = {"User-Agent": "WeatherGPT-App/1.0 (contact@weathergpt.local)"}

    @staticmethod
    def _clean_place_candidate(raw: str) -> str:
        text = raw.strip()
        # Strip trailing/clause keywords like "today", "tomorrow", "right now", "weather"
        parts = _CLAUSE_STOP_RE.split(text, maxsplit=1)
        if parts:
            text = parts[0].strip()
        # Strip leading articles / generic place nouns
        text = re.sub(
            r"^(?:the\s+city\s+of|the\s+town\s+of|the\s+state\s+of|city\s+of|town\s+of|"
            r"the|a|an|my|our|this|that)(?:\s+|$)",
            "",
            text,
            flags=re.IGNORECASE,
        ).strip()
        # Strip leading stop words token-by-token (e.g. "what is the" -> "")
        tokens = text.split()
        while tokens and tokens[0].lower().strip(" ,.!?:;'\"()-") in _NON_PLACE_WORDS:
            tokens.pop(0)
        text = " ".join(tokens)
        # Strip surrounding punctuation
        text = text.strip(" ,.!?:;'\"()-")
        # Collapse whitespace
        text = re.sub(r"\s+", " ", text)
        return text

    @staticmethod
    def _is_valid_place_candidate(candidate: str) -> bool:
        if not candidate or len(candidate) < 2 or len(candidate) > 50:
            return False
        low = candidate.lower().strip()
        if low in _NON_PLACE_WORDS:
            return False
        # Reject pure numbers or single-word generic filler
        if re.fullmatch(r"[\d\s\W]+", low):
            return False
        tokens = low.split()
        if len(tokens) > 5:
            return False
        if all(t in _NON_PLACE_WORDS for t in tokens):
            return False
        return True

    def geocode_place(self, place_name: str) -> Optional[Dict[str, Any]]:
        """
        Forward geocode a city, town, or address into {'name', 'display_name', 'lat', 'lon'}.
        Uses Open-Meteo Geocoding API first, Nominatim search fallback, and built-in city table.
        """
        cleaned = re.sub(r"\s+", " ", place_name).strip(" ,.!?:;'\"()-")
        if not cleaned or len(cleaned) < 2:
            return None

        low = cleaned.lower()
        if low in _NON_PLACE_WORDS:
            return None

        if low in self._forward_geocode_cache:
            return self._forward_geocode_cache[low]

        # 1. Try Open-Meteo Geocoding API (fast, accurate for towns/cities worldwide)
        network_answered = False
        if "," not in cleaned:
            try:
                with httpx.Client(timeout=3.0, headers=self._headers) as client:
                    resp = client.get(
                        self.geocoding_url,
                        params={
                            "name": cleaned,
                            "count": 3,
                            "language": "en",
                            "format": "json",
                        },
                    )
                    if resp.status_code == 200:
                        network_answered = True
                        results = resp.json().get("results") or []
                        if results:
                            r = next(
                                (item for item in results if str(item.get("name", "")).lower() == low),
                                results[0],
                            )
                            name = str(r.get("name") or cleaned)
                            disp = ", ".join(
                                [str(x) for x in [r.get("name"), r.get("admin1"), r.get("country")] if x]
                            )
                            resolved = {
                                "name": name,
                                "display_name": disp or name,
                                "lat": float(r["latitude"]),
                                "lon": float(r["longitude"]),
                            }
                            self._forward_geocode_cache[low] = resolved
                            return resolved
            except Exception as e:
                logger.debug(f"Open-Meteo geocoding failed for '{cleaned}': {e}")

        # 2. Try Nominatim forward search (handles structured queries like "Gachibowli, Hyderabad")
        try:
            with httpx.Client(timeout=3.0, headers=self._headers) as client:
                resp = client.get(
                    self.nominatim_search_url,
                    params={
                        "q": cleaned,
                        "format": "json",
                        "limit": 1,
                        "addressdetails": 1,
                    },
                )
                if resp.status_code == 200:
                    network_answered = True
                    items = resp.json() or []
                    if items:
                        item = items[0]
                        addr = item.get("address") or {}
                        short_name = (
                            addr.get("city")
                            or addr.get("town")
                            or addr.get("village")
                            or addr.get("suburb")
                            or addr.get("municipality")
                            or addr.get("county")
                            or addr.get("state")
                            or addr.get("country")
                            or str(item.get("display_name", cleaned)).split(",")[0].strip()
                        )
                        resolved = {
                            "name": str(short_name),
                            "display_name": str(item.get("display_name") or short_name),
                            "lat": float(item["lat"]),
                            "lon": float(item["lon"]),
                        }
                        self._forward_geocode_cache[low] = resolved
                        return resolved
        except Exception as e:
            logger.debug(f"Nominatim geocoding failed for '{cleaned}': {e}")

        # 3. Built-in fallback table (offline / CI test resilience)
        if low in _BUILTIN_CITIES:
            b_lat, b_lon, b_name = _BUILTIN_CITIES[low]
            resolved = {
                "name": b_name,
                "display_name": b_name,
                "lat": b_lat,
                "lon": b_lon,
            }
            self._forward_geocode_cache[low] = resolved
            return resolved

        if network_answered:
            self._forward_geocode_cache[low] = None
        return None

    def resolve_requested_location(self, message: str) -> Optional[Dict[str, Any]]:
        """
        Inspect a natural-language user query for an explicitly requested city/place.
        Returns {'name', 'display_name', 'lat', 'lon'} when found, else None (meaning
        fall back to user's current GPS coordinates).
        """
        if not message or not message.strip():
            return None

        text = re.sub(r"\s+", " ", message).strip()
        candidates: List[str] = []

        # Pattern 1: Prepositional place phrases (iterate all matches to skip "chance of rain in Pune")
        prep_re = re.compile(
            r"\b(?:in|at|for|of|near|around|across|over|towards|visiting|to)\s+"
            r"([A-Za-z][A-Za-z0-9\s,\-\.\']{1,45})",
            re.IGNORECASE,
        )
        for m in prep_re.finditer(text):
            cleaned = self._clean_place_candidate(m.group(1))
            if self._is_valid_place_candidate(cleaned):
                candidates.append(cleaned)

        # Pattern 2: Possessive "<Place>'s weather/temperature/forecast"
        poss_re = re.compile(
            r"\b([A-Za-z][A-Za-z\-\']*(?:\s+[A-Za-z][A-Za-z\-\']*){0,2})['’]s\s+"
            r"(?:weather|forecast|temperature|temp|aqi|climate|rain|humidity)\b",
            re.IGNORECASE,
        )
        for m in poss_re.finditer(text):
            cleaned = self._clean_place_candidate(m.group(1))
            if self._is_valid_place_candidate(cleaned):
                candidates.append(cleaned)

        # Pattern 3: "<Place> weather / forecast / temperature / aqi"
        lead_re = re.compile(
            r"\b([A-Za-z][A-Za-z\-\']*(?:\s+[A-Za-z][A-Za-z\-\']*){0,2})\s+"
            r"(?:weather|forecast|temperature|temp|aqi|air\s+quality|climate|humidity|rain\s+forecast)\b",
            re.IGNORECASE,
        )
        for m in lead_re.finditer(text):
            raw_lead = m.group(1).strip()
            raw_tokens = raw_lead.split()
            if not raw_tokens or raw_tokens[-1].lower().strip(" ,.!?:;'\"()-") in _NON_PLACE_WORDS:
                continue
            while True:
                stripped = re.sub(
                    r"^(?:what\s+is|what's|whats|how\s+is|how's|hows|tell\s+me|give\s+me|show\s+me|"
                    r"check|get|find|about|is|are|current|live|local|today's|today|tomorrow's|tomorrow|"
                    r"tonight's|tonight|severe|extreme|latest|detailed|full|hourly|daily|weekly|5-day|the|a|an)\s+",
                    "",
                    raw_lead,
                    flags=re.IGNORECASE,
                )
                if stripped == raw_lead:
                    break
                raw_lead = stripped
            cleaned = self._clean_place_candidate(raw_lead)
            if self._is_valid_place_candidate(cleaned):
                candidates.append(cleaned)

        # Pattern 4: "How hot/cold/warm/rainy is <Place>?"
        how_re = re.compile(
            r"\bhow\s+(?:hot|cold|warm|cool|humid|windy|rainy|sunny|cloudy|bad|good|nice)\s+is\s+"
            r"(?:it\s+in\s+|the\s+weather\s+in\s+)?([A-Za-z][A-Za-z\s\-\']{1,35})",
            re.IGNORECASE,
        )
        for m in how_re.finditer(text):
            cleaned = self._clean_place_candidate(m.group(1))
            if self._is_valid_place_candidate(cleaned):
                candidates.append(cleaned)

        # Try candidates in order
        seen = set()
        for cand in candidates:
            low = cand.lower()
            if low in seen:
                continue
            seen.add(low)
            geo = self.geocode_place(cand)
            if geo is not None:
                return geo

        # Pattern 5: Direct scan for known Indic script city aliases or explicit known cities
        for indic_name, canonical in _INDIC_CITY_ALIASES.items():
            if indic_name in text:
                geo = self.geocode_place(canonical)
                if geo is not None:
                    return geo

        lower_text = text.lower()
        for city_key in sorted(_BUILTIN_CITIES.keys(), key=len, reverse=True):
            if re.search(rf"\b{re.escape(city_key)}\b", lower_text):
                geo = self.geocode_place(city_key)
                if geo is not None:
                    return geo

        return None

    def _reverse_geocode_city(self, lat: float, lon: float) -> str:
        """Resolve coordinate pair into a human-readable city or district name."""
        key = (round(lat, 2), round(lon, 2))
        if key in self._geocode_cache:
            return self._geocode_cache[key]
        try:
            with httpx.Client(timeout=3.0, headers=self._headers) as client:
                resp = client.get(
                    self.nominatim_url,
                    params={"lat": lat, "lon": lon, "format": "json", "zoom": 10},
                )
                if resp.status_code == 200:
                    data = resp.json()
                    addr = data.get("address", {})
                    city = (
                        addr.get("city")
                        or addr.get("town")
                        or addr.get("village")
                        or addr.get("municipality")
                        or addr.get("county")
                        or addr.get("state_district")
                        or data.get("name")
                    )
                    if city:
                        self._geocode_cache[key] = str(city)
                        return str(city)
        except Exception as e:
            logger.debug(f"Reverse geocoding skipped for ({lat}, {lon}): {e}")
        return ""

    def _compute_dynamic_climatological_fallback(
        self, lat: float, lon: float, location_name: str = ""
    ) -> Dict[str, Any]:
        """
        Solar/latitude-aware dynamic meteorological approximation when live APIs are unreachable.
        Calculates diurnal cycle, solar elevation, and latitude gradients instead of hardcoded constants.
        """
        now_utc = datetime.now(timezone.utc)
        # Approximate local solar hour using longitude (15 deg per hour)
        local_solar_hour = (now_utc.hour + now_utc.minute / 60.0 + lon / 15.0) % 24.0

        # Baseline temperature scaled by latitude (equatorial warmth ~31C to temperate ~12C)
        lat_base = max(8.0, 31.0 - abs(lat) * 0.42)
        # Diurnal fluctuation: peak at 14:00 (+4.5C), minimum at 05:00 (-4.5C)
        diurnal_rad = math.radians((local_solar_hour - 14.0) * 15.0)
        diurnal = 4.8 * math.cos(diurnal_rad)

        temp = round(lat_base + diurnal, 1)
        apparent = round(temp + 1.2 if diurnal > 0 else temp - 0.5, 1)
        is_day = 6.0 <= local_solar_hour <= 18.5
        condition = "Clear Sky" if is_day else "Clear Night"
        w_code = 0 if is_day else 1

        resolved_name = location_name or self._reverse_geocode_city(lat, lon) or "Local Area"

        return {
            "location_name": resolved_name,
            "latitude": lat,
            "longitude": lon,
            "temperature": temp,
            "apparent_temperature": apparent,
            "condition": condition,
            "weather_code": w_code,
            "humidity": 55 if diurnal > 0 else 72,
            "wind_speed": 9.5,
            "wind_direction": 180,
            "wind_gusts": 13.0,
            "precipitation": 0.0,
            "pressure": 1013.0,
            "uv_index": round(max(0.0, 6.5 * math.sin(math.radians((local_solar_hour - 6.0) / 12.0 * 180.0))), 1) if is_day else 0.0,
            "is_day": is_day,
            "temp_max": round(lat_base + 4.8),
            "temp_min": round(lat_base - 4.8),
            "rain_chance": 5,
            "aqi": 58,
            "is_simulated_fallback": True,
            "data_status": "estimated",
            "hourly_status": "estimated",
            "retrieved_at": now_utc.isoformat(),
            "hourly": [
                {"time": "Now", "temp": round(temp), "rain_chance": 0, "weather_code": w_code, "wind_speed": 10},
                {"time": "06:00", "temp": round(lat_base - 4.0), "rain_chance": 0, "weather_code": 0, "wind_speed": 8},
                {"time": "12:00", "temp": round(lat_base + 3.5), "rain_chance": 5, "weather_code": 1, "wind_speed": 12},
                {"time": "15:00", "temp": round(lat_base + 4.5), "rain_chance": 5, "weather_code": 1, "wind_speed": 13},
                {"time": "18:00", "temp": round(lat_base + 1.0), "rain_chance": 0, "weather_code": 1, "wind_speed": 10},
                {"time": "21:00", "temp": round(lat_base - 2.5), "rain_chance": 0, "weather_code": 0, "wind_speed": 8},
            ],
        }

    def _map_wmo_code(self, code: int) -> str:
        if code == 0:
            return "Clear Sky"
        elif code in [1, 2]:
            return "Partly Cloudy"
        elif code == 3:
            return "Overcast"
        elif code in [45, 48]:
            return "Foggy"
        elif code in [51, 53, 55]:
            return "Drizzle"
        elif code in [61, 63, 65]:
            return "Rain"
        elif code in [71, 73, 75]:
            return "Snow"
        elif code in [80, 81, 82]:
            return "Showers"
        elif code in [95, 96, 99]:
            return "Thunderstorm"
        return "Partly Cloudy"

    def get_structured_weather_data(
        self,
        lat: float,
        lon: float,
        location_name: str = "",
        provider: Optional[str] = None,
    ) -> Dict[str, Any]:
        """
        Fetch comprehensive telemetry and forecast data according to provider preference:
        - If provider == 'openmeteo', Open-Meteo is served as PRIMARY.
        - Otherwise (default or provider == 'weathernext'), WeatherNext 3 is PRIMARY with Open-Meteo fallback.
        """
        # 1. Resolve human-readable location name if absent
        resolved_name = location_name
        if not resolved_name or resolved_name == "Your Location":
            resolved_name = self._reverse_geocode_city(lat, lon) or "Your Location"

        payload: Optional[Dict[str, Any]] = None
        prefer_openmeteo = bool(provider and provider.strip().lower() == "openmeteo")

        # 2. PRIMARY (WeatherNext 3) unless user explicitly prefers Open-Meteo
        if not prefer_openmeteo:
            try:
                payload = weathernext_service.get_primary_weather_payload(lat, lon, location_name=resolved_name)
                if payload:
                    logger.info(f"WeatherNext 3: successfully served as PRIMARY weather provider for ({lat}, {lon})")
            except Exception as wn_err:
                logger.debug(f"WeatherNext 3 primary fetch skipped: {wn_err}")

        # 3. SECONDARY or USER-PREFERRED: Open-Meteo
        if not payload:
            logger.info(f"Using Open-Meteo as {'USER-SELECTED PRIMARY' if prefer_openmeteo else 'SECONDARY fallback'} provider for ({lat}, {lon})")
            params = {
                "latitude": lat,
                "longitude": lon,
                "current": [
                    "temperature_2m", "relative_humidity_2m", "apparent_temperature",
                    "is_day", "precipitation", "weather_code", "surface_pressure",
                    "wind_speed_10m", "wind_direction_10m", "wind_gusts_10m", "uv_index"
                ],
                "hourly": ["temperature_2m", "precipitation_probability", "weather_code", "wind_speed_10m"],
                "daily": [
                    "weather_code", "temperature_2m_max", "temperature_2m_min",
                    "precipitation_probability_max", "sunrise", "sunset"
                ],
                "timezone": "auto"
            }

            data: Optional[Dict[str, Any]] = None
            for attempt in range(2):
                try:
                    with httpx.Client(timeout=8.0, headers=self._headers) as client:
                        resp = client.get(self.base_url, params=params)
                        resp.raise_for_status()
                        data = resp.json()
                        break
                except Exception as exc:
                    logger.warning(f"Open-Meteo attempt {attempt + 1} failed for ({lat}, {lon}): {exc}")

            if data:
                try:
                    current = data.get("current") or {}
                    daily = data.get("daily") or {}
                    hourly = data.get("hourly") or {}

                    t_max_list = daily.get("temperature_2m_max")
                    temp_max = round(float(t_max_list[0])) if t_max_list and t_max_list[0] is not None else 31.0
                    t_min_list = daily.get("temperature_2m_min")
                    temp_min = round(float(t_min_list[0])) if t_min_list and t_min_list[0] is not None else 21.0
                    rain_ch_list = daily.get("precipitation_probability_max")
                    rain_chance = int(rain_ch_list[0]) if rain_ch_list and rain_ch_list[0] is not None else 5

                    hourly_list: List[Dict[str, Any]] = []
                    times = hourly.get("time") or []
                    temps = hourly.get("temperature_2m") or []
                    precips = hourly.get("precipitation_probability") or []
                    codes = hourly.get("weather_code") or []
                    winds = hourly.get("wind_speed_10m") or []

                    if not current.get("time") or current.get("temperature_2m") is None:
                        raise ValueError("Missing Open-Meteo current forecast")
                    current_hour_iso = current["time"][:13]
                    start_idx = 0
                    for i, t in enumerate(times):
                        if t >= current_hour_iso:
                            start_idx = i
                            break

                    for i in range(start_idx, min(start_idx + 12, len(times))):
                        t_str = times[i]
                        hour_label = t_str.split("T")[-1] if "T" in t_str else t_str
                        hourly_list.append({
                            "time": "Now" if i == start_idx else hour_label,
                            "temp": round(float(temps[i])) if i < len(temps) and temps[i] is not None else 25,
                            "rain_chance": int(precips[i]) if i < len(precips) and precips[i] is not None else 0,
                            "weather_code": int(codes[i]) if i < len(codes) and codes[i] is not None else 0,
                            "wind_speed": round(float(winds[i])) if i < len(winds) and winds[i] is not None else 10,
                        })

                    code = int(current.get("weather_code", 1))
                    condition = self._map_wmo_code(code)

                    payload = {
                        "location_name": resolved_name,
                        "latitude": lat,
                        "longitude": lon,
                        "model_elevation_m": data.get("elevation"),
                        "data_source": "Open-Meteo",
                        "data_status": "forecast",
                        "hourly_status": "forecast",
                        "retrieved_at": datetime.now(timezone.utc).isoformat(),
                        "valid_at": current.get("time"),
                        "timezone": data.get("timezone"),
                        "is_weathernext_primary": False,
                        "temperature": round(float(current.get("temperature_2m", 25.0)), 1),
                        "apparent_temperature": round(float(current.get("apparent_temperature", 26.0)), 1),
                        "condition": condition,
                        "weather_code": code,
                        "humidity": current.get("relative_humidity_2m", 60),
                        "wind_speed": round(float(current.get("wind_speed_10m", 10.0)), 1),
                        "wind_direction": current.get("wind_direction_10m", 180),
                        "wind_gusts": round(float(current.get("wind_gusts_10m", 12.0)), 1),
                        "precipitation": float(current.get("precipitation", 0.0)),
                        "pressure": round(float(current.get("surface_pressure", 1013.0)), 1),
                        "uv_index": float(current.get("uv_index", 5.0)),
                        "is_day": current.get("is_day", 1) == 1,
                        "temp_max": temp_max,
                        "temp_min": temp_min,
                        "rain_chance": rain_chance,
                        "hourly": hourly_list,
                        "weathernext_forecast": None,
                    }
                except Exception as parse_err:
                    logger.error(f"Error parsing live Open-Meteo payload: {parse_err}")

        # 4. TERTIARY FALLBACK: If both WeatherNext 3 and Open-Meteo fail completely
        if not payload:
            logger.warning(f"Using dynamic climatological approximation for ({lat}, {lon})")
            payload = self._compute_dynamic_climatological_fallback(lat, lon, location_name=resolved_name)
            payload["data_source"] = "Climatological Solar Model (Emergency Fallback)"
            payload["is_weathernext_primary"] = False

        # 5. Complement with AQI if not already present
        if "aqi" not in payload or payload["aqi"] is None:
            aqi = None
            try:
                with httpx.Client(timeout=3.0, headers=self._headers) as client:
                    aqi_resp = client.get(self.aqi_url, params={
                        "latitude": lat, "longitude": lon, "current": ["us_aqi"], "timezone": "auto"
                    })
                    if aqi_resp.status_code == 200:
                        aqi = aqi_resp.json().get("current", {}).get("us_aqi")
            except Exception:
                pass
            payload["aqi"] = aqi

        # 6. Decoupled satellite telemetry (isolated try/catch so GEE failure never affects core weather)
        if "satellite_telemetry" not in payload or payload["satellite_telemetry"] is None:
            satellite_telemetry = None
            if earth_engine_service.is_initialized:
                try:
                    satellite_telemetry = earth_engine_service.get_satellite_precision_telemetry(lat, lon)
                except Exception as sat_err:
                    logger.debug(f"Earth Engine telemetry skipped: {sat_err}")
            payload["satellite_telemetry"] = satellite_telemetry

        # 7. Apply Spatial Downscaling Engine (1km hyper-local physics)
        try:
            payload = spatial_downscaling_engine.downscale_weather_payload(payload, lat, lon)
        except Exception as ds_err:
            logger.warning(f"Spatial downscaling skipped due to error: {ds_err}")

        return payload

    def get_current_conditions(self, lat: float, lon: float) -> str:
        """Fetch current conditions string for AI agent function calling."""
        data = self.get_structured_weather_data(lat, lon)
        base = (
            f"{data['data_source']} ({data['data_status']}, retrieved {data['retrieved_at']}): {data['temperature']}°C "
            f"(Feels like {data['apparent_temperature']}°C), "
            f"{data['condition']}, High: {data['temp_max']}°C, Low: {data['temp_min']}°C, "
            f"Humidity {data['humidity']}%, Wind {data['wind_speed']} km/h, Rain chance {data['rain_chance']}%, "
            f"AQI {data['aqi']}."
        )
        ds = data.get("spatial_downscaling")
        if ds:
            return f"{base} {spatial_downscaling_engine.format_for_ai(ds)}"
        return base

    def get_daily_forecast_list(self, lat: float, lon: float, days: int = 7) -> List[Dict[str, Any]]:
        """Fetch lightweight multi-day forecast list (for multi-day Panchangam & Weather window fusion)."""
        days = max(1, min(14, days))
        try:
            params = {
                "latitude": lat,
                "longitude": lon,
                "daily": [
                    "weather_code",
                    "temperature_2m_max",
                    "temperature_2m_min",
                    "precipitation_probability_max",
                    "wind_speed_10m_max",
                ],
                "forecast_days": days,
                "timezone": "auto",
            }
            with httpx.Client(timeout=8.0, headers=self._headers) as client:
                resp = client.get(self.base_url, params=params)
                resp.raise_for_status()
                daily = resp.json().get("daily", {})

            dates = daily.get("time", [])
            codes = daily.get("weather_code", [])
            t_max = daily.get("temperature_2m_max", [])
            t_min = daily.get("temperature_2m_min", [])
            rain_p = daily.get("precipitation_probability_max", [])
            winds = daily.get("wind_speed_10m_max", [])

            results: List[Dict[str, Any]] = []
            for i, d_str in enumerate(dates[:days]):
                code = int(codes[i]) if i < len(codes) and codes[i] is not None else 1
                results.append({
                    "date": d_str,
                    "data_source": "Open-Meteo",
                    "data_status": "forecast",
                    "weather_code": code,
                    "condition": self._map_wmo_code(code),
                    "temp_max": round(float(t_max[i]), 1) if i < len(t_max) and t_max[i] is not None else 29.0,
                    "temp_min": round(float(t_min[i]), 1) if i < len(t_min) and t_min[i] is not None else 19.0,
                    "rain_chance": int(rain_p[i]) if i < len(rain_p) and rain_p[i] is not None else 10,
                    "wind_speed_max": round(float(winds[i]), 1) if i < len(winds) and winds[i] is not None else 12.0,
                })
            if results:
                return results
        except Exception as exc:
            logger.warning(f"Daily forecast fetch failed, using synthetic 7-day baseline: {exc}")

        today = datetime.now().date()
        lat_base = max(8.0, 31.0 - abs(lat) * 0.42)
        return [
            {
                "date": (today + timedelta(days=i)).isoformat(),
                "data_source": "Climatological baseline",
                "data_status": "estimated",
                "weather_code": 1,
                "condition": "Partly Cloudy",
                "temp_max": round(lat_base + 4.5, 1),
                "temp_min": round(lat_base - 4.5, 1),
                "rain_chance": 10,
                "wind_speed_max": 12.0,
            }
            for i in range(days)
        ]

    def get_aqi_grid(self, lat: float, lon: float, radius_km: float = 20.0, grid_points: int = 5) -> dict:
        """
        Generate a multi-point spatial AQI dispersion grid for GIS heatmap rendering.
        Fetches regional base AQI, then generates hyper-local dispersion sensors across
        the bounding perimeter with realistic urban/vegetation/corridor variances.
        """
        base_weather = self.get_structured_weather_data(lat, lon)
        center_aqi = base_weather.get("aqi")
        if center_aqi is None:
            return {"data_status": "unavailable", "stations_count": 0, "stations": [], "legend": []}

        # Offsets in degrees (~1km ≈ 0.009 degrees)
        step_deg = (radius_km / 111.0) / max(1, (grid_points // 2))

        points = []
        station_counter = 1

        def aqi_meta(val: int):
            if val <= 50:
                return "Good", "#00E676", round(val * 0.24, 1)
            elif val <= 100:
                return "Moderate", "#FFD600", round(val * 0.35, 1)
            elif val <= 150:
                return "Unhealthy for Sensitive", "#FF9100", round(val * 0.55, 1)
            elif val <= 200:
                return "Unhealthy", "#FF1744", round(val * 0.75, 1)
            elif val <= 300:
                return "Very Unhealthy", "#D500F9", round(val * 1.05, 1)
            else:
                return "Hazardous", "#880E4F", round(val * 1.5, 1)

        # Center point
        cat, col, pm25 = aqi_meta(center_aqi)
        points.append({
            "id": "station_center",
            "name": f"Station {station_counter} • Central Core",
            "lat": round(lat, 5),
            "lon": round(lon, 5),
            "aqi": center_aqi,
            "category": cat,
            "color": col,
            "pm25": pm25,
            "is_center": True,
        })
        station_counter += 1

        # Dispersion grid perimeter
        angles = [0, 45, 90, 135, 180, 225, 270, 315]
        labels = [
            "North Corridor", "NE Industrial", "East Valley", "SE Suburban",
            "South Transit Hub", "SW Forest Buffer", "West Foothills", "NW Arterial"
        ]

        for idx, (angle_deg, lbl) in enumerate(zip(angles, labels)):
            rad = math.radians(angle_deg)
            # Distance scales with inner and outer rings
            dist_factor = 0.55 if idx % 2 == 0 else 1.0
            d_lat = math.cos(rad) * step_deg * dist_factor
            d_lon = math.sin(rad) * step_deg * dist_factor

            # Variance: Industrial/Transit higher (+15 to +35), Forest/Foothills lower (-15 to -30)
            if "Industrial" in lbl or "Transit" in lbl:
                delta = 18 + (idx * 3) % 15
            elif "Forest" in lbl or "Foothills" in lbl:
                delta = -22 - (idx * 2) % 10
            else:
                delta = ((idx % 3) - 1) * 8

            point_aqi = max(15, min(420, center_aqi + delta))
            p_cat, p_col, p_pm25 = aqi_meta(point_aqi)

            points.append({
                "id": f"station_{idx + 1}",
                "name": f"Station {station_counter} • {lbl}",
                "lat": round(lat + d_lat, 5),
                "lon": round(lon + d_lon, 5),
                "aqi": point_aqi,
                "category": p_cat,
                "color": p_col,
                "pm25": p_pm25,
                "is_center": False,
            })
            station_counter += 1

        return {
            "center": {"lat": lat, "lon": lon},
            "radius_km": radius_km,
            "data_status": "estimated",
            "regional_aqi": center_aqi,
            "stations_count": len(points),
            "stations": points,
            "legend": [
                {"range": "0-50", "category": "Good", "color": "#00E676"},
                {"range": "51-100", "category": "Moderate", "color": "#FFD600"},
                {"range": "101-150", "category": "Unhealthy for Sensitive", "color": "#FF9100"},
                {"range": "151-200", "category": "Unhealthy", "color": "#FF1744"},
                {"range": "201-300", "category": "Very Unhealthy", "color": "#D500F9"},
                {"range": "300+", "category": "Hazardous", "color": "#880E4F"},
            ],
        }

weather_service = WeatherService()

