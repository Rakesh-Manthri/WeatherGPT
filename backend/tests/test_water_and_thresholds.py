"""
WeatherGPT — Milestones M2 (Surface Water Bodies) & M3 (Historical Rainfall Thresholds) Tests
"""

import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

from backend.app.main import app
from backend.app.services import ai_service
from backend.app.services.alert_signing import alert_signing_service
from backend.app.services.threshold_service import ThresholdService
from backend.app.services.water_body_service import (
    WaterBodyService,
    compute_buffer_capacity_index,
    compute_shrinkage_trend,
    compute_water_index,
)
from backend.scripts.analyze_historical_rainfall import (
    derive_alert_thresholds,
    extract_annual_maxima,
    fit_gumbel_mom,
)


class TestWaterBodyMathAndService(unittest.TestCase):
    def test_ndwi_mndwi_formula_and_zero_guard(self):
        # Water reflects Green (0.12) > SWIR (0.02) -> positive MNDWI
        self.assertGreater(compute_water_index(0.12, 0.02), 0.5)
        # Urban concrete reflects SWIR (0.25) > Green (0.15) -> negative MNDWI
        self.assertLess(compute_water_index(0.15, 0.25), 0.0)
        self.assertIsNone(compute_water_index(0.0, 0.0))

    def test_shrinkage_trend_detection(self):
        shrinking = [
            {"year": 2018, "extent_ha": 100.0},
            {"year": 2019, "extent_ha": 95.0},
            {"year": 2020, "extent_ha": 91.0},
            {"year": 2021, "extent_ha": 86.0},
            {"year": 2022, "extent_ha": 80.0},
        ]
        res = compute_shrinkage_trend(shrinking)
        self.assertEqual(res["status"], "computed")
        self.assertEqual(res["shrinkage_flag"], "SHRINKING")
        self.assertLess(res["trend_pct_per_decade"], -20.0)
        self.assertLess(res["mann_kendall_s"], 0)

        stable = [{"year": y, "extent_ha": 50.0 + (y % 2)} for y in range(2018, 2024)]
        self.assertEqual(compute_shrinkage_trend(stable)["shrinkage_flag"], "STABLE")

        too_few = [{"year": 2023, "extent_ha": 50.0}, {"year": 2024, "extent_ha": 48.0}]
        self.assertEqual(compute_shrinkage_trend(too_few)["status"], "insufficient_data")

    def test_buffer_capacity_index(self):
        low = compute_buffer_capacity_index(
            peak_historical_ha=100.0,
            latest_post_monsoon_ha=35.0,
            surrounding_built_up_fraction=0.85,
        )
        self.assertEqual(low["level"], "LOW_BUFFER")
        self.assertLess(low["index"], 0.40)

        healthy = compute_buffer_capacity_index(
            peak_historical_ha=100.0,
            latest_post_monsoon_ha=95.0,
            surrounding_built_up_fraction=0.10,
        )
        self.assertEqual(healthy["level"], "HEALTHY_BUFFER")
        self.assertGreaterEqual(healthy["index"], 0.65)

    def test_service_loads_extracted_bhuvan_lakes_and_handles_gee_overlay(self):
        svc = WaterBodyService()
        fc = svc.get_feature_collection()
        self.assertGreaterEqual(fc["total"], 1)
        ids = [f["id"] for f in fc["features"]]
        self.assertIn("hussain_sagar", ids)

        # Verify nearby risk detects Hussain Sagar
        risk = svc.get_nearby_water_body_risk(17.4239, 78.4738, radius_km=3.0)
        self.assertGreaterEqual(risk["count"], 1)
        self.assertEqual(risk["lakes"][0]["id"], "hussain_sagar")

        # Verify optional GEE timeseries JSON merges cleanly when present
        with tempfile.TemporaryDirectory() as tmp:
            tp = Path(tmp)
            (tp / "hyderabad_lakes.geojson").write_text(
                json.dumps({
                    "type": "FeatureCollection",
                    "source": "test",
                    "features": [{
                        "type": "Feature",
                        "id": "demo_lake",
                        "geometry": {"type": "Polygon", "coordinates": [[[78.4, 17.4], [78.41, 17.4], [78.41, 17.41], [78.4, 17.4]]]},
                        "properties": {"id": "demo_lake", "name": "Demo Lake", "district": "Hyderabad", "centroid_lat": 17.405, "centroid_lon": 78.405, "area_ha": 40.0},
                    }],
                }),
                encoding="utf-8",
            )
            (tp / "timeseries.json").write_text(
                json.dumps({
                    "lakes": {
                        "demo_lake": {
                            "trend": {"shrinkage_flag": "SHRINKING", "trend_pct_per_decade": -18.5},
                            "buffer_capacity": {"level": "LOW_BUFFER", "index": 0.34},
                        }
                    }
                }),
                encoding="utf-8",
            )
            local_svc = WaterBodyService(data_dir=tp)
            local_risk = local_svc.get_nearby_water_body_risk(17.405, 78.405, radius_km=2.0)
            self.assertTrue(local_risk["elevated_lake_risk"])


class TestHistoricalThresholdsAndEndpoints(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)

    def test_gumbel_fit_and_threshold_derivation(self):
        ams = [45.0, 52.0, 61.0, 48.0, 77.0, 88.0, 54.0, 63.0, 112.0, 69.0, 58.0, 81.0, 95.0, 49.0, 72.0]
        g1 = fit_gumbel_mom(ams)
        rl = g1["return_levels_mm"]
        self.assertLess(rl["2yr"], rl["5yr"])
        self.assertLess(rl["5yr"], rl["25yr"])
        self.assertLess(rl["25yr"], rl["100yr"])

        g3 = fit_gumbel_mom([x * 1.6 for x in ams])
        th = derive_alert_thresholds(g1, g3)
        self.assertLess(th["advisory_24h_mm"], th["warning_24h_mm"])
        self.assertLess(th["warning_24h_mm"], th["critical_24h_mm"])
        self.assertLessEqual(th["advisory_24h_mm"], 64.5)
        self.assertLessEqual(th["warning_24h_mm"], 115.6)
        self.assertLessEqual(th["critical_24h_mm"], 204.5)

    def test_annual_maxima_rolling_window(self):
        dates = [f"2020-10-{d:02d}" for d in range(1, 16)]
        vals = [0.0] * 15
        vals[9] = 10.0
        vals[10] = 20.0
        vals[11] = 30.0
        ams3, top3 = extract_annual_maxima(dates, vals, window=3)
        self.assertEqual(ams3[2020], 60.0)
        self.assertEqual(top3[0]["end_date"], "2020-10-12")

    def test_compound_rainfall_severity_escalation(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "rainfall_thresholds.json"
            p.write_text(json.dumps({
                "schema_version": "1.0.0",
                "source_dataset": "ERA5",
                "years_covered": "1981-2025",
                "imd_intensity_reference_mm": {"heavy_min": 64.5, "very_heavy_min": 115.6, "extremely_heavy_min": 204.5},
                "districts": {
                    "hyderabad": {
                        "id": "hyderabad",
                        "name": "Hyderabad",
                        "lat": 17.385,
                        "lon": 78.4867,
                        "return_periods": {"1d": {"return_levels_mm": {"2yr": 52.6, "5yr": 76.1, "25yr": 111.3}}},
                        "calibrated_thresholds": {
                            "advisory_24h_mm": 52.6,
                            "warning_24h_mm": 76.1,
                            "critical_24h_mm": 111.3,
                            "advisory_72h_mm": 88.0,
                            "warning_72h_mm": 128.0,
                            "critical_72h_mm": 190.0,
                        },
                    }
                },
            }), encoding="utf-8")
            svc = ThresholdService(data_path=p)
            # 60 mm normally triggers ADVISORY
            base = svc.classify_rainfall_severity(lat=17.385, lon=78.4867, rain_24h_mm=60.0)
            self.assertEqual(base["severity"], "ADVISORY")
            self.assertFalse(base["escalated_by_terrain"])

            # Same 60 mm + HIGH Bhuvan vulnerability (0.93) escalates to WARNING!
            esc = svc.classify_rainfall_severity(
                lat=17.385, lon=78.4867, rain_24h_mm=60.0, terrain_vulnerability_score=0.93
            )
            self.assertEqual(esc["severity"], "WARNING")
            self.assertTrue(esc["escalated_by_terrain"])

    def test_water_body_and_alert_evaluate_endpoints(self):
        wb = self.client.get("/api/gis/water-bodies")
        self.assertEqual(wb.status_code, 200)
        self.assertGreaterEqual(wb.json()["total"], 1)

        ts = self.client.get("/api/gis/water-bodies/hussain_sagar/timeseries")
        self.assertEqual(ts.status_code, 200)
        self.assertEqual(ts.json()["lake_id"], "hussain_sagar")

        self.assertEqual(self.client.get("/api/gis/water-bodies/no_such_lake/timeseries").status_code, 404)

        sample_vuln = {"score": 0.93, "level": "HIGH", "sources": ["bhuvan_sisdpv2_lulc"]}
        with patch(
            "backend.app.routers.alerts.bhuvan_service.get_flood_vulnerability_async",
            new=AsyncMock(return_value=sample_vuln),
        ):
            ev = self.client.get("/api/alerts/evaluate-rainfall?lat=17.385&lon=78.4867&rain_24h_mm=60")
            self.assertEqual(ev.status_code, 200)
            self.assertIn(ev.json()["classification"]["severity"], ("ADVISORY", "WARNING"))

            ares = self.client.get("/api/alerts/active?lat=17.4239&lon=78.4738")
            self.assertEqual(ares.status_code, 200)
            first_alert = ares.json()["alerts"][0]
            self.assertIn("nearby_water_bodies", first_alert)
            # Signatures must stay valid with M2/M3 metadata attached
            self.assertTrue(alert_signing_service.verify_alert_hmac(first_alert, first_alert["signature_hmac"]))
            self.assertTrue(alert_signing_service.verify_alert_ecdsa(first_alert, first_alert["signature_ecdsa"]))

        tool_wb = ai_service.get_nearby_water_bodies("17.4239,78.4738")
        self.assertIn("Hussain Sagar", tool_wb)


if __name__ == "__main__":
    unittest.main()
