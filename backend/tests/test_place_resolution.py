import sys
import os
import unittest
from unittest.mock import patch, AsyncMock

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from app.services.weather_service import WeatherService
from app.services import ai_service


class TestPlaceResolutionAndRouting(unittest.TestCase):
    def setUp(self):
        self.ws = WeatherService()

    def test_extracts_requested_cities_from_varied_queries(self):
        cases = [
            ("What is the weather in Tokyo?", "Tokyo", 35.6, 139.6),
            ("What is the weather like in New York today?", "New York", 40.7, -74.0),
            ("Tell me weather details of Secunderabad", "Secunderabad", 17.4, 78.5),
            ("Tell me the chance of rain in Bengaluru tomorrow", "Bengaluru", 12.9, 77.6),
            ("Mumbai weather forecast", "Mumbai", 19.0, 72.8),
            ("How hot is Dubai right now?", "Dubai", 25.2, 55.2),
            ("Paris's weather today", "Paris", 48.8, 2.3),
            ("హైదరాబాద్ లో వాతావరణం ఎలా ఉంది?", "Hyderabad", 17.3, 78.4),
        ]
        for query, expected_name, expected_lat, expected_lon in cases:
            with self.subTest(query=query):
                res = self.ws.resolve_requested_location(query)
                self.assertIsNotNone(res, f"Expected place for '{query}'")
                self.assertEqual(res["name"].lower(), expected_name.lower())
                self.assertAlmostEqual(res["lat"], expected_lat, delta=0.6)
                self.assertAlmostEqual(res["lon"], expected_lon, delta=0.6)

    def test_returns_none_for_current_location_and_non_place_queries(self):
        non_place_queries = [
            "What is the weather today?",
            "What is the weather here?",
            "How is the weather at my current location?",
            "Will it rain tomorrow morning?",
            "What should I wear in cold weather?",
            "Good afternoon",
            "Best day for running outdoors",
        ]
        for query in non_place_queries:
            with self.subTest(query=query):
                res = self.ws.resolve_requested_location(query)
                self.assertIsNone(res, f"Did not expect place resolution for '{query}', got {res}")

    def test_chat_completions_overrides_gps_when_specific_city_asked(self):
        from fastapi.testclient import TestClient
        from app.main import app

        captured = {}

        def fake_get_structured(lat, lon, location_name="", provider=None):
            captured["lat"] = lat
            captured["lon"] = lon
            captured["location_name"] = location_name
            return {
                "location_name": location_name or "ResolvedCity",
                "latitude": lat,
                "longitude": lon,
                "temperature": 14.2,
                "apparent_temperature": 13.0,
                "condition": "Clear Sky",
                "weather_code": 0,
                "humidity": 52,
                "wind_speed": 11.0,
                "rain_chance": 5,
                "temp_max": 17,
                "temp_min": 9,
                "aqi": 32,
                "hourly": [],
            }

        mock_agent = unittest.mock.MagicMock()
        mock_agent.get_response = AsyncMock(return_value="In Tokyo it is 14.2°C and Clear Sky.")

        with patch("app.routers.chat.ai_service.ai_agent", mock_agent), patch(
            "app.routers.chat.weather_service.get_structured_weather_data",
            side_effect=fake_get_structured,
        ):
            # User GPS is Secunderabad (17.44, 78.50), but asks about Tokyo
            resp = TestClient(app).post(
                "/api/chat/completions",
                json={
                    "message": "What is the weather in Tokyo right now?",
                    "lat": 17.4399,
                    "lon": 78.4983,
                    "session_id": "test_place_override",
                },
            )

        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        # Backend should have fetched telemetry for Tokyo, NOT Secunderabad GPS
        self.assertAlmostEqual(captured["lat"], 35.6762, delta=0.5)
        self.assertAlmostEqual(captured["lon"], 139.6503, delta=0.5)
        self.assertEqual(body["weather_data"]["location_name"], "Tokyo")
        self.assertTrue(body["weather_data"]["is_requested_location"])

        sent_prompt = mock_agent.get_response.call_args.kwargs["user_message"]
        self.assertIn("Requested Target Location: Tokyo", sent_prompt)
        self.assertIn("14.2°C", sent_prompt)

    def test_chat_completions_uses_gps_for_local_query(self):
        from fastapi.testclient import TestClient
        from app.main import app

        captured = {}

        def fake_get_structured(lat, lon, location_name="", provider=None):
            captured["lat"] = lat
            captured["lon"] = lon
            return {
                "location_name": "Secunderabad",
                "latitude": lat,
                "longitude": lon,
                "temperature": 29.0,
                "apparent_temperature": 30.0,
                "condition": "Partly Cloudy",
                "weather_code": 1,
                "humidity": 60,
                "wind_speed": 10.0,
                "rain_chance": 10,
                "temp_max": 32,
                "temp_min": 21,
                "aqi": 70,
                "hourly": [],
            }

        mock_agent = unittest.mock.MagicMock()
        mock_agent.get_response = AsyncMock(return_value="Today in Secunderabad it is 29°C.")

        with patch("app.routers.chat.ai_service.ai_agent", mock_agent), patch(
            "app.routers.chat.weather_service.get_structured_weather_data",
            side_effect=fake_get_structured,
        ):
            resp = TestClient(app).post(
                "/api/chat/completions",
                json={
                    "message": "What is the weather today?",
                    "lat": 17.4399,
                    "lon": 78.4983,
                    "session_id": "test_gps_fallback",
                },
            )

        self.assertEqual(resp.status_code, 200)
        self.assertAlmostEqual(captured["lat"], 17.4399, delta=0.01)
        self.assertAlmostEqual(captured["lon"], 78.4983, delta=0.01)
        self.assertFalse(resp.json()["weather_data"].get("is_requested_location", False))

    def test_ai_tool_get_current_weather_uses_real_geocoding(self):
        with patch.object(
            ai_service.weather_service,
            "get_current_conditions",
            return_value="Weather Data (1km Downscaled): 15.0°C",
        ) as mock_cond:
            out = ai_service.get_current_weather("Tokyo")
        mock_cond.assert_called_once()
        lat_arg, lon_arg = mock_cond.call_args[0]
        self.assertAlmostEqual(lat_arg, 35.6762, delta=0.5)
        self.assertAlmostEqual(lon_arg, 139.6503, delta=0.5)
        self.assertIn("Tokyo", out)
        self.assertIn("15.0°C", out)


if __name__ == "__main__":
    unittest.main()
