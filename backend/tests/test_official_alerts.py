import json
import unittest
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient

from backend.app.main import app
from backend.app.services.ai_service import get_weather_alerts
from backend.app.services.official_alerts import SACHET, lookup_alerts


class OfficialAlertsTest(unittest.TestCase):
    def test_chat_alert_check_uses_publisher_without_gemini(self):
        report = {"alerts": [], "status": "unavailable", "message": "Coverage unavailable."}
        with patch("backend.app.routers.chat.lookup_alerts", return_value=report) as lookup, \
                patch("backend.app.routers.chat.ai_service.ai_agent", None), \
                patch("backend.app.routers.chat.weather_service.resolve_requested_location", return_value=None):
            response = TestClient(app).post("/api/chat/completions", json={
                "message": "Check local weather alerts", "lat": 17.4, "lon": 78.5,
            })
            lookup.assert_called_once_with(17.4, 78.5, "")
            self.assertEqual(response.json()["reply"], "Coverage unavailable.")
            self.assertIsNone(response.json()["weather_data"])

    def test_outage_is_not_an_all_clear(self):
        with patch.object(httpx.Client, "get", side_effect=httpx.ReadTimeout("Unavailable")):
            report = json.loads(get_weather_alerts("17.4,78.5"))
            self.assertEqual(report["status"], "unavailable")
            self.assertEqual(report["alerts"], [])

    def test_public_routes_do_not_use_seeds(self):
        client = TestClient(app)
        self.assertEqual(client.get("/api/alerts/risk-cells").json()["risk_cells"], [])
        with patch("backend.app.routers.alerts.lookup_alerts", return_value={"alerts": [], "status": "partial"}):
            report = client.get("/api/alerts/active?lat=17.385&lon=78.4867").json()
            self.assertEqual(report, {"status": "partial", "alerts": [], "count": 0})

    def test_us_point_coverage_and_expiration(self):
        request = httpx.Request("GET", "https://api.weather.gov")
        props = {"id": "1", "status": "Actual", "event": "Test event", "messageType": "Alert",
                 "sent": "2020-01-01T00:00:00Z", "expires": "2099-01-01T00:00:00Z"}
        items = [{"id": "link", "properties": {**props, **change}}
                 for change in ({}, {"messageType": "Cancel"}, {"expires": "2020-01-02T00:00:00Z"})]
        with patch.object(httpx.Client, "get", side_effect=[
            httpx.Response(200, json={"properties": {"gridId": "ABC"}}, request=request),
            httpx.Response(200, json={"type": "FeatureCollection", "features": items}, request=request),
            httpx.Response(404, request=request),
        ]):
            report = lookup_alerts(40, -74)
            self.assertEqual(report["status"], "checked")
            self.assertEqual(len(report["alerts"]), 1)
            self.assertEqual(lookup_alerts(51, 0)["status"], "unsupported")

    def test_india_update_replaces_original_and_retains_partial_status(self):
        url = SACHET + "/cap_public_website/FetchXMLFile?identifier="
        index = f'<html><a href="{url}1">Fog in Bikaner</a><a href="{url}2">Bikaner update</a></html>'
        cap = """<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
            <identifier>{id}</identifier><sender>Publisher</sender><status>Actual</status>
            <scope>Public</scope><msgType>{kind}</msgType><references>{ref}</references>
            <sent>2020-01-01T00:00:00+05:30</sent><info><headline>Fog in Bikaner</headline>
            <expires>2099-01-01T00:00:00+05:30</expires></info></alert>"""
        request = httpx.Request("GET", SACHET)
        with patch.object(httpx.Client, "get", side_effect=[
            httpx.Response(200, json={"address": {"country_code": "in", "city": "Bikaner"}}, request=request),
            httpx.Response(200, text=index, request=request),
            httpx.Response(200, text=cap.format(id=1, kind="Alert", ref=""), request=request),
            httpx.Response(200, text=cap.format(id=2, kind="Update", ref="Publisher,1,time"), request=request),
        ]):
            report = lookup_alerts(28, 73)
            self.assertEqual(report["status"], "partial")
            self.assertEqual([a["alert_id"] for a in report["alerts"]], ["2"])
