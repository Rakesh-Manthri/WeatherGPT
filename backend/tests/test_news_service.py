"""Exercise the HTTP and parsing paths without network access or production keys."""

import asyncio
import unittest
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient

from backend.app.main import app
from backend.app.services import news_service as news


def rss(title="Heavy rain in Hyderabad", url="https://example.org/rain"):
    return f"""<rss><channel><item>
    <title>{title}</title><link>{url}</link>
    <description><![CDATA[<b>Rain</b> &amp; wind]]></description>
    <pubDate>Thu, 02 Jan 2025 10:30:00 +0530</pubDate>
    </item></channel></rss>"""


class TestWeatherNewsEngine(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.feeds = {
            "bbc": rss("Monsoon advances across India"),
            "timesofindia": rss("Monsoon advances across India", "https://example.org/duplicate"),
            "gdacs": rss("Flood warning issued", "https://example.org/flood"),
            "sciencedaily": rss("Drought affects rice crops", "https://example.org/crops"),
        }

        def handler(request):
            self.calls.append(request)
            for name, body in self.feeds.items():
                if name in request.url.host:
                    return httpx.Response(200, text=body)
            raise httpx.ReadTimeout("offline")

        with (
            patch.object(news.settings, "NEWS_API_KEY", ""),
            patch.object(news.settings, "GNEWS_API_KEY", ""),
        ):
            self.service = news.WeatherNewsService(transport=httpx.MockTransport(handler))
        self.client = TestClient(app)
        mock = patch("backend.app.routers.news.weather_news_service", self.service)
        mock.start()
        self.addCleanup(mock.stop)

    def fetch(self, **filters):
        return self.client.get("/api/news/weather", params=filters)

    def test_deduplication_preserves_citations_and_filtered_results(self):
        response = self.fetch()
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertEqual(data["status"], "live")
        self.assertEqual(data["total"], 3)
        item = next(i for i in data["articles"] if i["category"] == "MONSOON")
        self.assertEqual(item["citations"], ["BBC Science & Environment", "Times of India"])
        self.assertEqual(item["summary"], "Rain & wind")
        self.assertEqual(item["published_at"], 1735794000)
        self.assertFalse(item["verified"])
        self.assertEqual(item["id"], self.fetch(category=" monsoon ").json()["articles"][0]["id"])
        self.assertEqual(self.fetch(limit=1).json()["total"], 1)
        self.assertEqual(len(self.calls), 4)

    def test_filter_before_merge(self):
        self.feeds["bbc"] = self.feeds["gdacs"]
        self.assertEqual(self.fetch().json()["articles"][0]["source_type"], "GOVERNMENT")
        result = self.fetch(source="global", category="alerts").json()
        self.assertEqual(result["source"], "GLOBAL")
        self.assertEqual(result["articles"][0]["citations"], ["BBC Science & Environment"])
        self.assertEqual(self.fetch(category="AGRICULTURE", source="science").json()["total"], 1)
        self.assertEqual(self.fetch(category="CYCLONE").json()["total"], 0)

    def test_filters_and_paths(self):
        for params in [{"category": "bogus"}, {"source": "bad"}, {"limit": 0}, {"limit": 51}]:
            self.assertEqual(self.fetch(**params).status_code, 422)
        self.assertFalse(self.calls)
        self.assertEqual(self.client.get("/api/news").json()["total"], 3)
        categories = self.client.get("/api/news/categories").json()["categories"]
        self.assertEqual(set(news.CATEGORIES), {c["id"] for c in categories})
        sources = self.client.get("/api/news/sources").json()["sources"]
        self.assertEqual({s["type"] for s in sources}, news.SOURCE_TYPES - {"ALL"})
        self.assertTrue(all(s["status"] == "ACTIVE" for s in sources))

    def test_partial_failure_recovers_and_rejects_bad_feeds(self):
        self.feeds.update(
            bbc="<html>oops</html>",
            timesofindia=rss(url="javascript:alert(1)"),
            gdacs='<!DOCTYPE rss [<!ENTITY x "bad">]><rss>&x;</rss>',
        )
        data = self.fetch().json()
        self.assertEqual(data["status"], "partial")
        self.assertEqual(data["total"], 1)
        self.assertEqual(self.fetch(source="global").status_code, 503)
        self.assertEqual(len(self.calls), 4)
        self.service.clear_cache()
        self.feeds["timesofindia"] = rss()
        self.assertEqual(self.fetch(source="global").json()["total"], 1)

    def test_malformed_encoding_and_no_results_are_different(self):
        self.feeds["bbc"] = '<?xml version="1.0" encoding="unknown-encoding"?>' + rss()
        self.feeds["timesofindia"] = (
            rss("Regional sports roundup").replace("Rain", "Runs").replace("wind", "wickets")
        )
        result = self.fetch(source="GLOBAL")
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.json()["status"], "partial")
        self.assertEqual(result.json()["articles"], [])
        statuses = {row["id"]: row["status"] for row in self.service.get_news_sources()}
        self.assertEqual(statuses["BBC"], "UNAVAILABLE")
        self.assertEqual(statuses["TOI"], "ACTIVE")
        self.assertEqual(statuses["GDACS"], "UNTESTED")

    def test_expired_cache_and_outage(self):
        with patch.object(news.time, "time", return_value=1800000000) as clock:
            result = self.fetch().json()
            self.feeds.clear()
            clock.return_value += 601
            stale = self.fetch().json()
            self.assertEqual(stale["status"], "stale")
            self.assertEqual(stale["fetched_at"], result["fetched_at"])
            self.assertEqual(stale["articles"], result["articles"])
            clock.return_value += self.service.STALE_SECONDS
            response = self.fetch()
            self.assertEqual(response.status_code, 503)
            self.assertEqual(response.headers["Retry-After"], "60")

    def test_atom_date_order_and_topic_filter(self):
        self.feeds["bbc"] = """<feed xmlns="http://www.w3.org/2005/Atom">
        <entry><title>Cyclone in the Bay of Bengal</title><link href="https://example.org/bob"/>
        <updated>2025-01-03T20:00:00Z</updated></entry>
        <entry><title>Sports fixtures</title><link href="https://example.org/sport"/>
        <updated>2025-01-04T20:00:00Z</updated></entry></feed>"""
        data = self.fetch().json()
        self.assertEqual(data["articles"][0]["category"], "CYCLONE")
        self.assertEqual(data["total"], 4)
        self.assertEqual(self.fetch(limit=1).json()["articles"][0]["id"], data["articles"][0]["id"])

    def test_optional_api_providers(self):
        def handler(request):
            self.assertEqual(request.headers["X-Api-Key"], "test-key")
            self.assertNotIn("test-key", str(request.url))
            self.calls.append(request)
            return httpx.Response(
                200,
                json={
                    "articles": [
                        {
                            "title": "Monsoon forecast",
                            "url": "https://example.org/article",
                            "source": {"name": "Wire"},
                            "publishedAt": "2025-01-01T01:00:00Z",
                        }
                    ]
                },
            )

        with (
            patch.object(news.settings, "NEWS_API_KEY", "test-key"),
            patch.object(news.settings, "GNEWS_API_KEY", "test-key"),
        ):
            service = news.WeatherNewsService(transport=httpx.MockTransport(handler))
        service._sources = [p for p in service._sources if p.key]
        result = asyncio.run(service.get_weather_news())
        self.assertEqual(len(self.calls), 2)
        self.assertEqual(result["articles"][0]["source"], "Wire")
        self.assertNotIn("test-key", str(service.get_news_sources()))

    def test_concurrent_requests_and_oversized_response(self):
        self.feeds["bbc"] = "x" * (self.service.MAX_BYTES + 1)

        async def parallel():
            return await asyncio.gather(*(self.service.get_weather_news(limit=i) for i in range(1, 6)))

        result = asyncio.run(parallel())
        self.assertEqual(len(self.calls), 4)
        self.assertEqual(result[0]["status"], "partial")

    def test_jaccard_similarity_calculation(self):
        first = "IMD Issues Cyclone Alert for Coastal Andhra"
        second = "Depression in Bay: Cyclone Alert for Coastal Andhra Coast"
        self.assertGreater(news.WeatherNewsService.calculate_similarity(first, second), 0.40)
        self.assertLess(
            news.WeatherNewsService.calculate_similarity(first, "Sowing Advisory for Kharif"), 0.15
        )
