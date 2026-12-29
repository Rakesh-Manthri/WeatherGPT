"""Public weather news and feed metadata."""

from fastapi import APIRouter, HTTPException, Query

from ..services.news_service import (
    CATEGORIES,
    SOURCE_TYPES,
    NewsUnavailable,
    weather_news_service,
)

router = APIRouter()


@router.get("", include_in_schema=False)
@router.get("/weather")
async def get_weather_news_feed(
    category: str = Query("ALL", max_length=40),
    source: str = Query("ALL", max_length=40),
    limit: int = Query(15, ge=1, le=50),
):
    """Return publisher reports in descending date order, with feed freshness."""
    category, source = category.strip().upper(), source.strip().upper()
    if category not in CATEGORIES or source not in SOURCE_TYPES:
        raise HTTPException(422, "Unsupported news category or source type")
    try:
        return await weather_news_service.get_weather_news(category, source, limit)
    except NewsUnavailable as exc:
        raise HTTPException(
            503,
            "Weather news is temporarily unavailable",
            headers={"Retry-After": str(weather_news_service.RETRY_SECONDS)},
        ) from exc


@router.get("/categories")
async def get_news_categories():
    return {
        "categories": [
            {"id": key, "label": label, "icon": icon} for key, (label, icon) in CATEGORIES.items()
        ]
    }


@router.get("/sources")
async def get_news_sources():
    """List configured sources and the result of their most recent refresh."""
    sources = weather_news_service.get_news_sources()
    return {"total": len(sources), "sources": sources}
