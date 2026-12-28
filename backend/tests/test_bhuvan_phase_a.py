"""
WeatherGPT — Bhuvan Phase A Unit & Endpoint Tests
Tests WMS tile proxy allowlisting, EPSG:3857 projection, mem+disk caching,
GetFeatureInfo vulnerability scoring, alert signature compatibility, and RAG wiring.
"""

import tempfile
import unittest
from unittest.mock import AsyncMock, MagicMock, patch

from fastapi.testclient import TestClient

from backend.app.main import app
from backend.app.services import ai_service
from backend.app.services.alert_signing import alert_signing_service
from backend.app.services.bhuvan_service import (
    BhuvanService,
    is_flood_or_terrain_query,
    tile_intersects_bounds,
    xyz_to_epsg3857_bbox,
)

# Minimal valid PNG bytes (1x1 transparent pixel)
_FAKE_PNG = (
    b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    b"\x08\x06\x00\x00\x00\x1f\x15c4\x00\x00\x00\rIDATx\x9cc`\x00\x00\x00"
    b"\x02\x00\x01\xe2!\xbc3\x00\x00\x00\x00IEND\xaeB`\x82"
)


class TestBhuvanGeometryAndIntent(unittest.TestCase):
    def test_xyz_to_epsg3857_bbox_valid_and_invalid(self):
        minx, miny, maxx, maxy = xyz_to_epsg3857_bbox(0, 0, 0)
        self.assertAlmostEqual(minx, -20037508.342789244, places=3)
        self.assertAlmostEqual(maxx, 20037508.342789244, places=3)
        self.assertLess(miny, maxy)

        # Hyderabad approximate tile at z=12 (lat ~17.385, lon ~78.4867)
        hx, hy = 2940, 1848
        hminx, hminy, hmaxx, hmaxy = xyz_to_epsg3857_bbox(12, hx, hy)
        self.assertTrue(8700000 < hminx < 8800000)
        self.assertTrue(1900000 < hminy < 2000000)
        self.assertLess(hminx, hmaxx)
        self.assertLess(hminy, hmaxy)

        with self.assertRaises(ValueError):
            xyz_to_epsg3857_bbox(25, 0, 0)
        with self.assertRaises(ValueError):
            xyz_to_epsg3857_bbox(2, 4, 0)
        with self.assertRaises(ValueError):
            xyz_to_epsg3857_bbox(2, -1, 0)

    def test_tile_intersects_bounds(self):
        hyd_bounds = (78.30, 17.25, 78.65, 17.55)
        # Central Hyderabad z=12 tile
        self.assertTrue(tile_intersects_bounds(12, 2940, 1848, hyd_bounds))
        # Distant Atlantic Ocean z=12 tile
        self.assertFalse(tile_intersects_bounds(12, 100, 100, hyd_bounds))

    def test_flood_or_terrain_intent_detection(self):
        self.assertTrue(is_flood_or_terrain_query("Is Banjara Hills prone to flooding or waterlogging?"))
        self.assertTrue(is_flood_or_terrain_query("What is the land use and slope near Hussain Sagar lake?"))
        self.assertTrue(is_flood_or_terrain_query("హైదరాబాద్ లో వరద ప్రమాదం ఉందా?"))
        self.assertTrue(is_flood_or_terrain_query("क्या यहाँ जलभराव होगा?"))
        self.assertFalse(is_flood_or_terrain_query("Good morning, how are you?"))
        self.assertFalse(is_flood_or_terrain_query("Tell me a joke"))


class TestBhuvanCachingAndScoring(unittest.IsolatedAsyncioTestCase):
    async def test_tile_proxy_caches_mem_and_disk(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            svc = BhuvanService(cache_dir=tmpdir)
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.headers = {"content-type": "image/png"}
            mock_resp.content = _FAKE_PNG

            mock_client = AsyncMock()
            mock_client.get.return_value = mock_resp
            mock_client.__aenter__.return_value = mock_client
            mock_client.__aexit__.return_value = False

            with patch("backend.app.services.bhuvan_service.httpx.AsyncClient", return_value=mock_client):
                data1, status1, _ = await svc.get_wms_tile("hyderabad_lulc", 12, 2940, 1848)
                self.assertEqual(status1, "miss_live")
                self.assertEqual(data1, _FAKE_PNG)
                self.assertEqual(mock_client.get.call_count, 1)

                # Second hit comes from memory cache
                data2, status2, _ = await svc.get_wms_tile("hyderabad_lulc", 12, 2940, 1848)
                self.assertEqual(status2, "hit_mem")
                self.assertEqual(data2, _FAKE_PNG)
                self.assertEqual(mock_client.get.call_count, 1)

                # Clear memory cache -> third hit comes from disk cache
                svc._tile_mem_cache.clear()
                data3, status3, _ = await svc.get_wms_tile("hyderabad_lulc", 12, 2940, 1848)
                self.assertEqual(status3, "hit_disk")
                self.assertEqual(data3, _FAKE_PNG)
                self.assertEqual(mock_client.get.call_count, 1)

    async def test_disallowed_layer_and_upstream_failure_fallback(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            svc = BhuvanService(cache_dir=tmpdir)
            with self.assertRaises(KeyError):
                await svc.get_wms_tile("evil_ssrf_layer", 12, 2940, 1848)

            mock_client = AsyncMock()
            mock_client.get.side_effect = RuntimeError("network timeout")
            mock_client.__aenter__.return_value = mock_client
            mock_client.__aexit__.return_value = False

            with patch("backend.app.services.bhuvan_service.httpx.AsyncClient", return_value=mock_client):
                data, status, max_age = await svc.get_wms_tile("ts_slope", 12, 2940, 1848)
                self.assertEqual(status, "fallback_empty")
                self.assertTrue(data.startswith(b"\x89PNG"))
                self.assertLessEqual(max_age, 600)

    def test_vulnerability_scoring_classes(self):
        # Core Urban + Level slope (0-1%) => HIGH (0.65 + 0.35 = 1.0)
        high = BhuvanService.score_vulnerability(
            lat=17.385,
            lon=78.4867,
            lulc_features=[
                {"properties": {"lc_code": "BUTP", "dscr1": "Built up", "dscr2": "Transportation"}},
                {"properties": {"lc_code": "BUUC", "dscr1": "Built up", "dscr3": "Core urban"}},
            ],
            slope_features=[
                {"properties": {"gridcode": 3, "range": "> 3% <= 8%"}},
                {"properties": {"gridcode": 1, "range": "0% <= 1%"}},
            ],
            boundary_features=[{"properties": {"DNAME": "HYDERABAD", "DMNAME": "MCH"}}],
        )
        self.assertEqual(high["level"], "HIGH")
        self.assertEqual(high["score"], 1.0)
        self.assertEqual(high["lulc"]["lc_code"], "BUUC")  # prefers non-BUTP polygon
        self.assertEqual(high["slope"]["gridcode"], 1)  # conservative lowest slope
        self.assertEqual(high["boundary"]["district"], "HYDERABAD")
        self.assertIn("bhuvan_sisdpv2_lulc", high["sources"])
        self.assertIn("bhuvan_sdv_slope", high["sources"])

        # Dense Forest + Moderately Sloping (8-15%) => LOW (0.08 + 0.08 = 0.16)
        low = BhuvanService.score_vulnerability(
            lat=17.42,
            lon=78.41,
            lulc_features=[{"properties": {"lc_code": "FRDE", "dscr1": "Forest"}}],
            slope_features=[{"properties": {"gridcode": 4, "range": "> 8% <= 15%"}}],
            boundary_features=[],
        )
        self.assertEqual(low["level"], "LOW")
        self.assertAlmostEqual(low["score"], 0.16, places=2)

        # Hussain Sagar lake + very gentle slope => HIGH (0.52 + 0.28 = 0.80)
        lake = BhuvanService.score_vulnerability(
            lat=17.4239,
            lon=78.4738,
            lulc_features=[{"properties": {"lc_code": "WBRT", "PI_CODE": "Hussain Sagar", "dscr2": "Reservoir / Tanks"}}],
            slope_features=[{"properties": {"gridcode": 2, "range": "> 1% <= 3%"}}],
            boundary_features=[],
        )
        self.assertEqual(lake["level"], "HIGH")
        self.assertEqual(lake["lulc"]["feature_name"], "Hussain Sagar")

        # Fallback to GEE when Bhuvan unavailable
        gee = BhuvanService.score_vulnerability(
            lat=18.0,
            lon=79.5,
            lulc_features=[],
            slope_features=[],
            boundary_features=[],
            gee_fallback={"status": "live", "built_up_fraction": 0.7, "water_1km_fraction": 0.0, "slope_deg": 0.5},
        )
        self.assertEqual(gee["level"], "HIGH")
        self.assertIn("gee_worldcover_fallback", gee["sources"])
        self.assertIn("gee_dem_slope_fallback", gee["sources"])

        # Unknown when both unavailable
        unknown = BhuvanService.score_vulnerability(
            lat=51.5, lon=-0.1, lulc_features=[], slope_features=[], boundary_features=[]
        )
        self.assertEqual(unknown["level"], "UNKNOWN")
        self.assertIsNone(unknown["score"])


class TestBhuvanEndpointsAndIntegrations(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        self.sample_vuln = {
            "location": {"lat": 17.385, "lon": 78.4867},
            "score": 0.93,
            "level": "HIGH",
            "completeness": "full",
            "summary": "High waterlogging susceptibility.",
            "reasons": ["Core urban impervious surface strongly restricts infiltration"],
            "lulc": {"source": "bhuvan_sisdpv2_lulc", "lc_code": "BUUC", "class_l3": "Core urban"},
            "slope": {"source": "bhuvan_sdv_slope", "gridcode": 2, "range": "> 1% <= 3%"},
            "boundary": {"district": "HYDERABAD", "mandal": "MCH"},
            "sources": ["bhuvan_sisdpv2_lulc", "bhuvan_sdv_slope"],
            "attribution": "ISRO/NRSC Bhuvan (SISDP v2 / SDV)",
        }

    def test_layers_and_legend_endpoints(self):
        res = self.client.get("/api/gis/bhuvan/layers")
        self.assertEqual(res.status_code, 200)
        data = res.json()
        layer_ids = [l["id"] for l in data["layers"]]
        self.assertIn("hyderabad_lulc", layer_ids)
        self.assertIn("ts_slope", layer_ids)
        self.assertIn("ts_mandal_boundaries", layer_ids)
        self.assertFalse(data["phase_b"]["enabled"])
        self.assertIn("bhuvan-app1.nrsc.gov.in/api", data["phase_b"]["api_portal_url"])

        leg = self.client.get("/api/gis/bhuvan/legend/ts_slope")
        self.assertEqual(leg.status_code, 200)
        self.assertEqual(len(leg.json()["legend"]), 7)

        self.assertEqual(self.client.get("/api/gis/bhuvan/legend/nonexistent").status_code, 404)

    def test_tile_proxy_endpoint_validation(self):
        self.assertEqual(self.client.get("/api/gis/bhuvan/tiles/bad_layer/12/2940/1848.png").status_code, 404)
        self.assertEqual(self.client.get("/api/gis/bhuvan/tiles/hyderabad_lulc/12/2940/1848.png?size=999").status_code, 400)
        self.assertEqual(self.client.get("/api/gis/bhuvan/tiles/hyderabad_lulc/30/0/0.png").status_code, 400)

        with patch(
            "backend.app.routers.gis.bhuvan_service.get_wms_tile",
            new=AsyncMock(return_value=(_FAKE_PNG, "hit_mem", 604800)),
        ):
            r = self.client.get("/api/gis/bhuvan/tiles/hyderabad_lulc/12/2940/1848.png")
            self.assertEqual(r.status_code, 200)
            self.assertEqual(r.headers["content-type"], "image/png")
            self.assertEqual(r.headers["x-bhuvan-cache"], "hit_mem")
            self.assertEqual(r.content, _FAKE_PNG)

    def test_vulnerability_endpoint_and_alert_signature_compatibility(self):
        with patch(
            "backend.app.services.bhuvan_service.bhuvan_service.get_flood_vulnerability_async",
            new=AsyncMock(return_value=self.sample_vuln),
        ):
            vres = self.client.get("/api/gis/bhuvan/vulnerability?lat=17.385&lon=78.4867")
            self.assertEqual(vres.status_code, 200)
            self.assertEqual(vres.json()["level"], "HIGH")

            ares = self.client.get("/api/alerts/active?lat=17.385&lon=78.4867")
            self.assertEqual(ares.status_code, 200)
            body = ares.json()
            self.assertEqual(body["terrain_vulnerability"]["level"], "HIGH")
            self.assertGreater(len(body["alerts"]), 0)
            first_alert = body["alerts"][0]
            self.assertEqual(first_alert["terrain_vulnerability"]["level"], "HIGH")

            # Signatures MUST still verify cleanly with terrain_vulnerability attached
            self.assertTrue(alert_signing_service.verify_alert_hmac(first_alert, first_alert["signature_hmac"]))
            self.assertTrue(alert_signing_service.verify_alert_ecdsa(first_alert, first_alert["signature_ecdsa"]))

    def test_chat_rag_and_ai_tool_include_bhuvan_context(self):
        captured = {}

        class _FakeAgent:
            async def get_response(self, user_message: str, session_id: str) -> str:
                captured["prompt"] = user_message
                return "High waterlogging risk near Hyderabad core urban area."

        orig_agent = ai_service.ai_agent
        ai_service.ai_agent = _FakeAgent()
        try:
            with patch(
                "backend.app.routers.chat.bhuvan_service.get_flood_vulnerability_async",
                new=AsyncMock(return_value=self.sample_vuln),
            ), patch(
                "backend.app.routers.chat.weather_service.get_structured_weather_data",
                return_value={
                    "location_name": "Hyderabad",
                    "temperature": 27.0,
                    "condition": "Heavy Rain",
                    "temp_max": 29.0,
                    "temp_min": 23.0,
                    "humidity": 88,
                    "wind_speed": 18.0,
                    "rain_chance": 90,
                    "aqi": 45,
                },
            ):
                res = self.client.post(
                    "/api/chat/completions",
                    json={"message": "Will heavy rain cause flooding here?", "lat": 17.385, "lon": 78.4867},
                )
                self.assertEqual(res.status_code, 200)
                data = res.json()
                self.assertTrue(data["weather_context_used"])
                self.assertEqual(data["weather_data"]["bhuvan_vulnerability"]["level"], "HIGH")
                self.assertIn("Bhuvan Terrain & LULC Vulnerability", captured["prompt"])
                self.assertIn("BUUC", captured["prompt"])
        finally:
            ai_service.ai_agent = orig_agent

        with patch(
            "backend.app.services.ai_service.bhuvan_service.get_flood_vulnerability_sync",
            return_value=self.sample_vuln,
        ):
            tool_out = ai_service.get_terrain_vulnerability("17.385,78.4867")
            self.assertIn("HIGH", tool_out)
            self.assertIn("ISRO/NRSC Bhuvan", tool_out)


if __name__ == "__main__":
    unittest.main()
