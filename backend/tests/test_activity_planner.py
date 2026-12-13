import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient

from backend.app.main import app
from backend.app.services import activity_planner as planner


class ActivityPlannerTest(unittest.TestCase):
    def setUp(self):
        # The local date in India is already Jan 2, even though UTC is Jan 1.
        self.now = datetime(2026, 1, 1, 20, tzinfo=timezone.utc)
        start = datetime.fromisoformat("2026-01-03T06:00:00+05:30")
        self.times = [int((start + timedelta(hours=i)).timestamp()) for i in range(16)]
        self.weather = self.payload(planner.WEATHER_UNITS, apparent_temperature=20,
                                    precipitation_probability=10, wind_speed_10m=5)
        self.air = self.payload(planner.AIR_UNITS, us_aqi=50)

    def payload(self, units, **values):
        return {
            "timezone": "Asia/Kolkata", "latitude": 17.4, "longitude": 78.5,
            "hourly_units": {"time": "unixtime", **units},
            "hourly": {"time": self.times.copy(), **{k: [v] * len(self.times) for k, v in values.items()}},
        }

    def rank(self, **limits):
        return planner.rank_windows(self.weather, self.air, 17.4, 78.5, planner.RunPreferences(**limits), self.now)

    def test_local_date_nonoverlap_and_rain_interval(self):
        self.weather["hourly"]["precipitation_probability"][0] = 99
        result = self.rank()
        self.assertEqual(result["complete_windows"], 58)
        first, second = result["windows"]
        self.assertEqual(first["start"], "2026-01-03T06:00:00+05:30")
        self.assertEqual(first["peaks"]["rain_pct"], 10)
        self.assertEqual(first["end"], "2026-01-03T06:45:00+05:30")
        self.assertEqual(first["sample_times"], [first["start"], "2026-01-03T07:00:00+05:30"])
        self.assertGreaterEqual(second["start"], first["end"])
        self.assertEqual(self.rank(max_rain_pct=9)["status"], "no_match")

    def test_cross_hour_requires_every_sample(self):
        self.now = datetime.fromisoformat("2026-01-03T06:24:00+05:30")
        self.weather["hourly"]["precipitation_probability"][2] = 70
        self.air["hourly"]["us_aqi"][3] = None
        result = self.rank(day="today")
        self.assertEqual(result["windows"][0]["start"], "2026-01-03T10:00:00+05:30")
        self.assertLess(result["complete_windows"], result["candidate_windows"])
        self.air["hourly"]["time"] = [t - 86400 for t in self.times]
        self.assertEqual(self.rank(day="today")["status"], "unavailable")

    def test_missing_weather_hour_cannot_be_bridged(self):
        for series in self.weather["hourly"].values():
            del series[1]
        result = self.rank()
        self.assertEqual(result["candidate_windows"], 58)
        self.assertEqual(result["windows"][0]["start"], "2026-01-03T08:00:00+05:30")

    def test_bad_units_and_provider_failure_return_no_windows(self):
        self.air["hourly_units"]["us_aqi"] = "unknown"
        request = httpx.Request("GET", planner.WEATHER)
        with patch.object(httpx.Client, "get", side_effect=[
            httpx.Response(200, json=self.weather, request=request),
            httpx.Response(200, json=self.air, request=request),
            httpx.ReadTimeout("Offline"),
        ]):
            for _ in range(2):
                result = planner.plan_run(17.4, 78.5, planner.RunPreferences())
                self.assertEqual(result["status"], "unavailable")
                self.assertFalse(result["windows"])

    def test_planner_route_validates_location_and_preferences(self):
        client = TestClient(app)
        url = "/api/weather/activity-plan"
        for body in ({}, {"lat": 17}, {"lat": 17, "lon": 78, "max_rain_pct": 101}):
            self.assertEqual(client.post(url, json=body).status_code, 422)
        with patch("backend.app.routers.weather.plan_run", return_value=self.rank()) as run:
            result = client.post(url, json={"lat": 17.4, "lon": 78.5, "max_aqi": 75}).json()
            self.assertEqual(result["status"], "available")
            self.assertEqual(run.call_args.args[2].max_aqi, 75)
