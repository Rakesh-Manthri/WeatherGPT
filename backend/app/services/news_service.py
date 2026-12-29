"""Weather headlines from public RSS feeds and optional news APIs."""

import asyncio
import html
import json
import logging
import re
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from functools import lru_cache
from urllib.parse import urlsplit
from uuid import NAMESPACE_URL, uuid5

import httpx
from defusedxml import ElementTree
from defusedxml.common import DefusedXmlException

from ..config import settings

log = logging.getLogger(__name__)
CATEGORIES = {
    "ALL": ("All Updates", "newspaper"),
    "ALERTS": ("Disaster Alerts", "warning"),
    "AGRICULTURE": ("Krishi & Sowing", "eco"),
    "CYCLONE": ("Cyclones & Squalls", "cyclone"),
    "MONSOON": ("Monsoon Surge", "water_drop"),
    "CLIMATE": ("Weather & Climate", "thermostat"),
}
SOURCE_TYPES = {"ALL", "GOVERNMENT", "GLOBAL", "SCIENCE"}
TOPICS = [
    ("CYCLONE", r"cyclones?|hurricanes?|typhoons?|tropical (?:depression|storm)s?|squalls?"),
    ("AGRICULTURE", r"agricultur\w*|farmers?|crops?|sowing|harvests?|irrigation|kharif|rabi"),
    ("MONSOON", r"monsoons?"),
    (
        "ALERTS",
        r"flood\w*|heat ?waves?|landslides?|wildfires?|droughts?|lightning|blizzards?|tornado\w*|thunderstorms?|severe weather|heavy rain\w*",
    ),
    (
        "CLIMATE",
        r"weather|climate|temperatures?|rain(?:s|y|fall|storm|storms|ing)?|snow(?:s|fall|storm|storms|ing)?|precipitation|storms?|meteorolog\w*|global warming|winds?|heat island|cloudbursts?",
    ),
]
TOPICS = [(name, re.compile(rf"\b(?:{pattern})\b", re.IGNORECASE)) for name, pattern in TOPICS]
QUERY = "India AND (weather OR monsoon OR cyclone OR rainfall OR heatwave OR drought)"


@dataclass(frozen=True)
class Provider:
    id: str
    name: str
    url: str
    source_type: str
    key: str = field(default="", repr=False)


def providers():
    sources = [
        Provider(
            "BBC",
            "BBC Science & Environment",
            "https://feeds.bbci.co.uk/news/science_and_environment/rss.xml",
            "GLOBAL",
        ),
        Provider(
            "TOI", "Times of India", "https://timesofindia.indiatimes.com/rssfeeds/2647831.cms", "GLOBAL"
        ),
        Provider(
            "GDACS",
            "Global Disaster Alert and Coordination System",
            "https://www.gdacs.org/xml/rss.xml",
            "GOVERNMENT",
        ),
        Provider(
            "SCIENCEDAILY",
            "ScienceDaily Weather",
            "https://www.sciencedaily.com/rss/earth_climate/weather.xml",
            "SCIENCE",
        ),
    ]
    if settings.NEWS_API_KEY.strip():
        sources.append(
            Provider(
                "NEWSAPI",
                "NewsAPI",
                "https://newsapi.org/v2/everything",
                "GLOBAL",
                settings.NEWS_API_KEY.strip(),
            )
        )
    if settings.GNEWS_API_KEY.strip():
        sources.append(
            Provider(
                "GNEWS",
                "GNews",
                "https://gnews.io/api/v4/search",
                "GLOBAL",
                settings.GNEWS_API_KEY.strip(),
            )
        )
    return sources


def _text(value):
    if not isinstance(value, str):
        return ""
    return " ".join(html.unescape(re.sub(r"<[^<>]*>", " ", value[:8192])).split())


def _published(value):
    if not isinstance(value, str) or len(value) > 128:
        return None
    try:
        try:
            stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
        except ValueError:
            stamp = parsedate_to_datetime(value)
        if stamp.tzinfo is None:
            stamp = stamp.replace(tzinfo=timezone.utc)
        return int(stamp.timestamp())
    except (ValueError, TypeError, OverflowError, OSError):
        return None


def _entries(provider, body):
    if provider.key:
        payload = json.loads(body)
        if (
            not isinstance(payload, dict)
            or payload.get("errors")
            or payload.get("status") == "error"
            or not isinstance(payload.get("articles"), list)
        ):
            raise ValueError("Bad news API response")
        for row in payload["articles"][:100]:
            if isinstance(row, dict):
                source = row.get("source")
                yield (
                    row.get("title"),
                    row.get("description"),
                    row.get("url"),
                    row.get("publishedAt"),
                    source.get("name") if isinstance(source, dict) else None,
                )
        return

    root = ElementTree.fromstring(body, forbid_dtd=True)
    # Treat namespaced RSS and Atom tags consistently.
    for element in root.iter():
        element.tag = element.tag.rsplit("}", 1)[-1]
    if root.tag not in ("rss", "RDF", "feed"):
        raise ValueError("Unexpected feed")
    for row in (root.findall(".//item") or root.findall("entry"))[:100]:
        link = row.find("link")
        url = (link.get("href") or link.text) if link is not None else None
        yield (
            row.findtext("title"),
            row.findtext("description") or row.findtext("summary"),
            url,
            row.findtext("pubDate")
            or row.findtext("published")
            or row.findtext("updated")
            or row.findtext("date"),
            provider.name,
        )


def parse_articles(provider, body):
    articles = []
    rows = valid = 0
    for title, summary, url, date, publisher in _entries(provider, body):
        rows += 1
        title, summary = _text(title), _text(summary)
        published = _published(date)
        if (
            not title
            or title == "[Removed]"
            or not published
            or published < 0
            or published > time.time() + 300
        ):
            continue
        if not isinstance(url, str) or len(url) > 4096:
            continue
        url = url.strip()
        try:
            parts = urlsplit(url)
            if parts.scheme != "https" or not parts.hostname or parts.username is not None:
                continue
            if parts.port not in (None, 443) or re.search(r"[\s\\]", url):
                continue
        except ValueError:
            continue
        valid += 1
        text = f"{title} {summary}"
        category = next((name for name, pattern in TOPICS if pattern.search(text)), None)
        if not category:
            continue
        source = _text(publisher)[:120] or provider.name
        articles.append(
            {
                "id": f"NEWS-LIVE-{uuid5(NAMESPACE_URL, url)}",
                "title": title[:280],
                "summary": summary[:400] + ("…" if len(summary) > 400 else ""),
                "source": source,
                "source_url": url,
                "category": category,
                "published_at": published,
                "severity": "INFO",
                "region": None,
                "verified": False,
                "citations": [source],
                "source_type": provider.source_type,
            }
        )
    if rows and not valid:
        raise ValueError("No valid publisher entries")
    return articles


@dataclass
class Snapshot:
    articles: list[dict]
    fetched_at: int


class NewsUnavailable(Exception):
    """No responding source or usable cached results for the requested feed."""


class WeatherNewsService:
    CACHE_TTL_SECONDS = 600
    STALE_SECONDS = 6 * 3600
    RETRY_SECONDS = 60
    MAX_BYTES = 2 * 1024 * 1024

    def __init__(self, *, transport=None):
        self._transport = transport
        self._sources = providers()
        self._cache: dict[str, Snapshot] = {}
        self._retry_at: dict[str, float] = {}
        self._refresh_lock = asyncio.Lock()

    def clear_cache(self):
        self._cache.clear()
        self._retry_at.clear()

    @staticmethod
    @lru_cache(maxsize=1024)
    def _tokenize(text):
        stop = {"with", "this", "over", "from", "that", "were", "been", "have", "past", "into"}
        return frozenset(re.findall(r"\b\w{4,}\b", text.lower())) - stop

    @classmethod
    def calculate_similarity(cls, title1, title2):
        left, right = cls._tokenize(title1), cls._tokenize(title2)
        return len(left & right) / len(left | right) if left and right else 0.0

    @classmethod
    def deduplicate_news(cls, items, threshold=0.8):
        result = []
        # Newest first. Prefer official sources when publication times coincide.
        for item in sorted(items, key=lambda x: (-x["published_at"], x["source_type"] != "GOVERNMENT")):
            for prev in result:
                if (
                    item["id"] == prev["id"]
                    or item["title"].casefold() == prev["title"].casefold()
                    or (
                        item["category"] == prev["category"]
                        and cls.calculate_similarity(item["title"], prev["title"]) >= threshold
                    )
                ):
                    prev["citations"] = list(dict.fromkeys(prev["citations"] + item["citations"]))
                    break
            else:
                result.append({**item, "citations": list(item["citations"])})
        return result

    async def _fetch(self, client, provider):
        headers, params = {}, {}
        if provider.key:
            # Credentials stay server-side and out of request URLs and logs.
            headers["X-Api-Key"] = provider.key
            params = {"q": QUERY, "sortBy": "publishedAt"}
            if provider.id == "NEWSAPI":
                params.update(language="en", pageSize=50)
            else:
                params.update(lang="en", max=10)
        async with client.stream(
            "GET", provider.url, headers=headers, params=params, follow_redirects=not provider.key
        ) as response:
            response.raise_for_status()
            body = bytearray()
            async for chunk in response.aiter_bytes():
                if len(body) + len(chunk) > self.MAX_BYTES:
                    raise ValueError("News response too large")
                body.extend(chunk)
        return parse_articles(provider, bytes(body))

    async def _refresh(self, client, provider):
        try:
            articles = await asyncio.wait_for(self._fetch(client, provider), timeout=4.5)
        except (
            httpx.HTTPError,
            asyncio.TimeoutError,
            ValueError,
            LookupError,
            RecursionError,
            ElementTree.ParseError,
            DefusedXmlException,
        ) as error:
            log.warning("News feed %s unavailable (%s)", provider.id, type(error).__name__)
            self._retry_at[provider.id] = time.time() + self.RETRY_SECONDS
        else:
            self._cache[provider.id] = Snapshot(articles, int(time.time()))
            self._retry_at.pop(provider.id, None)

    def get_news_sources(self):
        return [
            {
                "id": p.id,
                "name": p.name,
                "type": p.source_type,
                "status": "UNAVAILABLE"
                if p.id in self._retry_at
                else "ACTIVE"
                if p.id in self._cache
                else "UNTESTED",
                "refresh_interval": "10 minutes",
            }
            for p in self._sources
        ]

    async def get_weather_news(self, category="ALL", source_type="ALL", limit=15, bypass_cache=False):
        category = (category or "ALL").strip().upper()
        source_type = (source_type or "ALL").strip().upper()
        if category not in CATEGORIES or source_type not in SOURCE_TYPES or not 1 <= limit <= 50:
            raise ValueError("Invalid news filter")
        sources = [p for p in self._sources if source_type in ("ALL", p.source_type)]
        # Fetch once per upstream, regardless of how many categories the user opens.
        async with self._refresh_lock:
            now = time.time()
            due = [
                p
                for p in sources
                if bypass_cache
                or (
                    self._retry_at.get(p.id, 0) <= now
                    and (
                        p.id not in self._cache
                        or now - self._cache[p.id].fetched_at >= self.CACHE_TTL_SECONDS
                    )
                )
            ]
            if due:
                async with httpx.AsyncClient(
                    transport=self._transport, timeout=3.5, headers={"User-Agent": "WeatherGPT/1.0"}
                ) as client:
                    await asyncio.gather(*(self._refresh(client, p) for p in due))

        now = time.time()
        available = [
            self._cache[p.id]
            for p in sources
            if p.id in self._cache and now - self._cache[p.id].fetched_at < self.STALE_SECONDS
        ]
        if not available:
            raise NewsUnavailable
        stale = any(now - entry.fetched_at >= self.CACHE_TTL_SECONDS for entry in available)
        status = "stale" if stale else "partial" if len(available) < len(sources) else "live"
        matches = [
            item
            for entry in available
            for item in entry.articles
            if category in ("ALL", item["category"])
        ]
        articles = self.deduplicate_news(matches)[:limit]
        return {
            "category": category,
            "source": source_type,
            "status": status,
            "fetched_at": min(entry.fetched_at for entry in available),
            "total": len(articles),
            "articles": articles,
        }


weather_news_service = WeatherNewsService()
