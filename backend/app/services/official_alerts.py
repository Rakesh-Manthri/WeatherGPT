"""Publisher lookups for chat and the public active-alert route."""

from datetime import datetime, timezone
from collections import OrderedDict
from html.parser import HTMLParser
import re
from threading import Lock
from xml.etree import ElementTree

import httpx


SACHET = "https://sachet.ndma.gov.in"
FEED = SACHET + "/cap_public_website/rss/rss_india.xml"
CAP_LINK = re.compile(re.escape(SACHET) + r"/cap_public_website/FetchXMLFile\?identifier=\d+$")
NWS = "https://api.weather.gov"
_cap_cache = OrderedDict()
_cache_lock = Lock()


def _read_cap(client, url):
    # NDMA requires conditional requests when a CAP document has an ETag.
    with _cache_lock:
        cached = _cap_cache.get(url)
    response = client.get(url, headers={"If-None-Match": cached[0]} if cached else {})
    if cached and response.status_code == 304:
        return ElementTree.fromstring(cached[1])
    response.raise_for_status()
    root = ElementTree.fromstring(response.content)
    if root.tag != "{urn:oasis:names:tc:emergency:cap:1.2}alert":
        raise ValueError("Invalid CAP bulletin")
    if tag := response.headers.get("ETag"):
        with _cache_lock:
            _cap_cache[url] = tag, response.content
            _cap_cache.move_to_end(url)
            if len(_cap_cache) > 128:
                _cap_cache.popitem(last=False)
    return root


class _BulletinLinks(HTMLParser):
    """Sachet can serve the human-readable transformation of its RSS feed."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.links = []
        self.url = None
        self.title = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self.url = dict(attrs).get("href")
            self.title = []

    def handle_data(self, data):
        if self.url:
            self.title.append(data)

    def handle_endtag(self, tag):
        if tag == "a" and self.url:
            self.links.append(("".join(self.title).strip(), self.url))
            self.url = None


def _india_bulletins(client, places, checked):
    result = {"source": "NDMA Sachet", "source_url": SACHET, "status": "partial", "alerts": []}
    response = client.get(FEED)
    response.raise_for_status()
    if "<html" in response.text[:500].lower():
        parser = _BulletinLinks()
        parser.feed(response.text)
        links = parser.links
    else:
        root = ElementTree.fromstring(response.content)
        if root.find("channel") is None:
            raise ValueError("Unrecognized bulletin feed")
        links = [(item.findtext("title", ""), item.findtext("link", "")) for item in root.findall("channel/item")]
    records = [(title, url) for title, url in links if CAP_LINK.fullmatch(url)]
    if not records:
        raise ValueError("No recognizable bulletin records")
    # The index names districts in headlines but does not certify current point coverage.
    names = re.compile(r"(?<!\w)(?:" + "|".join(map(re.escape, places)) + r")(?!\w)", re.IGNORECASE)
    matches = dict.fromkeys(url for title, url in records if names.search(title))
    superseded = set()
    for url in list(matches)[:5]:
        cap = _read_cap(client, url)
        if cap.findtext("{*}status") != "Actual" or cap.findtext("{*}scope") != "Public":
            continue
        kind = cap.findtext("{*}msgType")
        if kind in {"Update", "Cancel"}:
            for ref in cap.findtext("{*}references", "").split():
                parts = ref.split(",")
                if len(parts) == 3:
                    superseded.add(parts[1])
        if kind not in {"Alert", "Update"}:
            continue
        for info in cap.findall("{*}info"):
            title = info.findtext("{*}headline", "")
            if not names.search(title):
                continue
            issued = cap.findtext("{*}sent")
            effective = info.findtext("{*}effective") or issued
            expires = info.findtext("{*}expires")
            if not effective or not expires or not issued:
                continue
            if not (datetime.fromisoformat(effective.replace("Z", "+00:00")) <= checked
                    < datetime.fromisoformat(expires.replace("Z", "+00:00"))):
                continue
            result["alerts"].append({"alert_id": cap.findtext("{*}identifier"), "title": title, "issuer": cap.findtext("{*}sender"),
                                     "issued_at": issued, "expires_at": expires, "severity": info.findtext("{*}severity"),
                                     "source_url": url, "match": "named locality in bulletin"})
            break
    result["alerts"] = [a for a in result["alerts"] if a["alert_id"] not in superseded]
    result["message"] = (f"Checked recent NDMA bulletins naming {', '.join(places)}. "
                         "This locality search has partial coverage. Confirm current point warnings with NDMA Sachet.")
    return result


def lookup_alerts(lat, lon, place=""):
    if not (-90 <= lat <= 90 and -180 <= lon <= 180):
        return {"status": "unavailable", "message": "Valid coordinates are required.", "alerts": []}
    india_region = 6 <= lat <= 38 and 67 <= lon <= 98
    source = "NDMA Sachet" if india_region else "US National Weather Service"
    url = SACHET if india_region else "https://www.weather.gov/alerts"
    checked = datetime.now(timezone.utc)
    result = {"source": source, "source_url": url, "checked_at": checked.isoformat(), "alerts": []}
    try:
        with httpx.Client(timeout=6, headers={"User-Agent": "WeatherGPT weather assistant/1.0"}) as client:
            if india_region:
                geo = client.get("https://nominatim.openstreetmap.org/reverse", params={
                    "lat": lat, "lon": lon, "format": "jsonv2", "zoom": 10, "accept-language": "en"})
                geo.raise_for_status()
                address = geo.json()["address"]
                if address.get("country_code") != "in":
                    return {**result, "status": "unsupported", "message": "NDMA coverage is limited to India."}
                places = list(dict.fromkeys(name for name in (
                    place, address.get("city"), address.get("town"), address.get("village"),
                    address.get("county"), address.get("state_district")) if name))
                if not places:
                    raise ValueError("Locality unavailable")
                return {**result, **_india_bulletins(client, places, checked)}
            point = f"{lat:.4f},{lon:.4f}"
            coverage = client.get(f"{NWS}/points/{point}")
            if coverage.status_code == 404:
                return {**result, "status": "unsupported", "message": "No supported point-alert feed for this location."}
            coverage.raise_for_status()
            if not coverage.json().get("properties", {}).get("gridId"):
                raise ValueError("Point coverage unconfirmed")
            response = client.get(f"{NWS}/alerts/active", params={"point": point, "status": "actual"})
            response.raise_for_status()
            collection = response.json()
            if collection.get("type") != "FeatureCollection" or not isinstance(collection.get("features"), list):
                raise ValueError("Incomplete NWS response")
            alerts = []
            for feature in collection["features"]:
                item = feature["properties"]
                if item["messageType"] == "Cancel" or item["status"] != "Actual":
                    continue
                expiry = datetime.fromisoformat(item["expires"].replace("Z", "+00:00"))
                effective = datetime.fromisoformat((item.get("effective") or item["sent"]).replace("Z", "+00:00"))
                if not effective <= checked < expiry:
                    continue
                alerts.append({"alert_id": item["id"], "title": item.get("headline") or item["event"],
                               "severity": item.get("severity"), "issued_at": item["sent"], "expires_at": item["expires"],
                               "source_url": feature["id"]})
            more = bool(collection.get("pagination", {}).get("next"))
            return {**result, "status": "partial" if more else "checked", "alerts": alerts,
                    "message": f"NWS lists {len(alerts)} current warning/watch/advisory record(s) at {point}."
                               + (" Additional records may exist." if more else "")}
    except (httpx.HTTPError, KeyError, ValueError, TypeError, AttributeError, ElementTree.ParseError):
        return {**result, "status": "unavailable", "message": f"{source} could not confirm active alerts for this location."}
