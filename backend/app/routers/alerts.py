"""
WeatherGPT — Phase 4: Disaster Alerts & Geofenced Microclimate Endpoints
"""

import math
from typing import Any, Dict, List, Optional
from fastapi import APIRouter, Query, HTTPException
from pydantic import BaseModel
from ..services.alert_signing import alert_signing_service
from ..services.bhuvan_service import bhuvan_service
from ..services.water_body_service import water_body_service
from ..services.threshold_service import threshold_service

router = APIRouter()


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Calculate the great-circle distance between two points in km."""
    r = 6371.0
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    delta_phi = math.radians(lat2 - lat1)
    delta_lambda = math.radians(lon2 - lon1)
    a = (
        math.sin(delta_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(delta_lambda / 2.0) ** 2
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a))
    return r * c


# Active Seed Disaster Cells (Real Indian Microclimate Risk Zones)
SEED_RISK_CELLS = [
    {
        "alert_id": "WGPT-ALERT-CYC-2026-001",
        "severity": "CRITICAL",
        "hazard_type": "CYCLONE",
        "title": "Severe Cyclonic Storm Alert — Bay of Bengal Sector",
        "description": "Deep depression intensifying into a severe cyclonic storm with sustained winds of 90-110 km/h.",
        "lat": 17.6868,
        "lon": 83.2185,
        "radius_km": 120.0,
        "ttl_seconds": 14400,
        "safety_instructions": [
            "Coastal fishermen must stay ashore immediately.",
            "Board windows and prepare emergency rations.",
            "Follow SDRF / NDRF evacuation directives.",
        ],
    },
    {
        "alert_id": "WGPT-ALERT-FLD-2026-002",
        "severity": "WARNING",
        "hazard_type": "FLASH_FLOOD",
        "title": "Krishna Delta Flash Flood Advisory",
        "description": "Continuous heavy inflow causing sudden riverbank inundation in low-lying deltaic plains.",
        "lat": 16.5062,
        "lon": 80.6480,
        "radius_km": 45.0,
        "ttl_seconds": 10800,
        "safety_instructions": [
            "Move cattle and livestock to elevated ground.",
            "Avoid driving through submerged causeways.",
        ],
    },
    {
        "alert_id": "WGPT-ALERT-SQUALL-2026-003",
        "severity": "ADVISORY",
        "hazard_type": "SQUALL",
        "title": "Pre-Monsoon Squall & Lightning Warning — Deccan Ridge",
        "description": "Convective thunderstorm cells with sudden wind gusts up to 55 km/h and localized hail.",
        "lat": 17.3850,
        "lon": 78.4867,
        "radius_km": 35.0,
        "ttl_seconds": 7200,
        "safety_instructions": [
            "Do not take shelter under solitary trees or metal poles.",
            "Disconnect sensitive electronic farm equipment.",
        ],
    },
]


class VerifyAlertRequest(BaseModel):
    alert: Dict[str, Any]
    signature_hmac: Optional[str] = None
    signature_ecdsa: Optional[str] = None


@router.get("/public-key")
async def get_alert_authority_public_key():
    """Return the ECDSA P-256 Public Key for on-device alert signature verification."""
    return {
        "authority": "WeatherGPT Disaster Warning System",
        "curve": "NIST P-256 (secp256r1)",
        "hash_algorithm": "SHA-256",
        "public_key_pem": alert_signing_service.public_key_pem,
    }


@router.get("/risk-cells")
async def get_geofenced_risk_cells():
    """Return active microclimate hazard cells for background geofence tracking on mobile."""
    cells = []
    for seed in SEED_RISK_CELLS:
        signed = alert_signing_service.create_signed_alert(
            alert_id=seed["alert_id"],
            severity=seed["severity"],
            title=seed["title"],
            description=seed["description"],
            hazard_type=seed["hazard_type"],
            lat=seed["lat"],
            lon=seed["lon"],
            radius_km=seed["radius_km"],
            ttl_seconds=seed["ttl_seconds"],
            safety_instructions=seed["safety_instructions"],
        )
        cells.append(signed)
    return {"risk_cells": cells, "total_active": len(cells)}


@router.get("/active")
async def get_active_alerts(
    lat: Optional[float] = Query(None, ge=-90.0, le=90.0, description="User latitude"),
    lon: Optional[float] = Query(None, ge=-180.0, le=180.0, description="User longitude"),
    max_distance_km: float = Query(250.0, description="Search radius in km"),
    include_terrain: bool = Query(True, description="Include Bhuvan LULC/slope vulnerability signal"),
):
    """
    Returns signed alerts. If user coordinates are supplied, calculates proximity
    and filters alerts within range, flagging 'is_within_geofence' and attaching
    non-signed 'terrain_vulnerability' metadata from Bhuvan Phase A (LULC + slope).
    """
    terrain_vulnerability = None
    nearby_water_bodies = None
    threshold_baseline = None
    if lat is not None and lon is not None and include_terrain:
        try:
            terrain_vulnerability = await bhuvan_service.get_flood_vulnerability_async(lat, lon)
        except Exception:
            terrain_vulnerability = None
        try:
            nearby_water_bodies = water_body_service.get_nearby_water_body_risk(lat, lon, radius_km=3.0)
        except Exception:
            nearby_water_bodies = None
        try:
            threshold_baseline = threshold_service.get_baseline(lat, lon)
        except Exception:
            threshold_baseline = None

    alerts = []
    for seed in SEED_RISK_CELLS:
        signed = alert_signing_service.create_signed_alert(
            alert_id=seed["alert_id"],
            severity=seed["severity"],
            title=seed["title"],
            description=seed["description"],
            hazard_type=seed["hazard_type"],
            lat=seed["lat"],
            lon=seed["lon"],
            radius_km=seed["radius_km"],
            ttl_seconds=seed["ttl_seconds"],
            safety_instructions=seed["safety_instructions"],
        )

        if lat is not None and lon is not None:
            dist = haversine_km(lat, lon, seed["lat"], seed["lon"])
            signed["user_distance_km"] = round(dist, 1)
            signed["is_within_geofence"] = dist <= seed["radius_km"]
            if terrain_vulnerability is not None:
                signed["terrain_vulnerability"] = terrain_vulnerability
            if nearby_water_bodies is not None:
                signed["nearby_water_bodies"] = nearby_water_bodies
            if threshold_baseline is not None and threshold_baseline.get("status") == "calibrated":
                signed["threshold_calibration"] = {
                    "matched_district": threshold_baseline.get("matched_district"),
                    "years_covered": threshold_baseline.get("years_covered"),
                    "calibrated_thresholds": threshold_baseline.get("calibrated_thresholds"),
                }

            if dist <= max_distance_km:
                alerts.append(signed)
        else:
            signed["user_distance_km"] = None
            signed["is_within_geofence"] = None
            alerts.append(signed)

    # Sort alerts by severity (CRITICAL first, then WARNING, ADVISORY)
    severity_order = {"CRITICAL": 0, "WARNING": 1, "ADVISORY": 2}
    alerts.sort(key=lambda a: severity_order.get(a["severity"], 99))
    response: Dict[str, Any] = {"alerts": alerts, "count": len(alerts)}
    if terrain_vulnerability is not None:
        response["terrain_vulnerability"] = terrain_vulnerability
    if nearby_water_bodies is not None:
        response["nearby_water_bodies"] = nearby_water_bodies
    if threshold_baseline is not None and threshold_baseline.get("status") == "calibrated":
        response["threshold_calibration"] = {
            "matched_district": threshold_baseline.get("matched_district"),
            "years_covered": threshold_baseline.get("years_covered"),
            "calibrated_thresholds": threshold_baseline.get("calibrated_thresholds"),
            "source_dataset": threshold_baseline.get("source_dataset"),
        }
    return response


@router.get("/evaluate-rainfall")
async def evaluate_rainfall_alert_level(
    lat: float = Query(..., ge=-90.0, le=90.0),
    lon: float = Query(..., ge=-180.0, le=180.0),
    rain_24h_mm: float = Query(0.0, ge=0.0, le=1500.0),
    rain_72h_mm: float = Query(0.0, ge=0.0, le=3000.0),
):
    """
    Calibrates alert severity for observed/forecast 24h and 72h rainfall using
    ERA5/IMD return periods combined with Bhuvan terrain vulnerability and nearby
    water-body buffer risk.
    """
    vuln = await bhuvan_service.get_flood_vulnerability_async(lat, lon)
    nearby = water_body_service.get_nearby_water_body_risk(lat, lon, radius_km=3.0)
    classification = threshold_service.classify_rainfall_severity(
        lat=lat,
        lon=lon,
        rain_24h_mm=rain_24h_mm,
        rain_72h_mm=rain_72h_mm,
        terrain_vulnerability_score=vuln.get("score"),
        nearby_lake_risk=bool(nearby.get("elevated_lake_risk")),
    )
    return {
        "location": {"lat": lat, "lon": lon},
        "classification": classification,
        "terrain_vulnerability": vuln,
        "nearby_water_bodies": nearby,
    }


@router.post("/verify")
async def verify_alert_signature(req: VerifyAlertRequest):
    """
    Verifies cryptographic signatures of an alert to confirm authenticity and detect tampering.
    """
    alert = dict(req.alert)
    hmac_sig = req.signature_hmac or alert.get("signature_hmac")
    ecdsa_sig = req.signature_ecdsa or alert.get("signature_ecdsa")

    if not hmac_sig and not ecdsa_sig:
        raise HTTPException(status_code=400, detail="Missing signature to verify.")

    hmac_valid = False
    ecdsa_valid = False

    if hmac_sig:
        hmac_valid = alert_signing_service.verify_alert_hmac(alert, hmac_sig)

    if ecdsa_sig:
        ecdsa_valid = alert_signing_service.verify_alert_ecdsa(alert, ecdsa_sig)

    is_verified = (hmac_sig is None or hmac_valid) and (ecdsa_sig is None or ecdsa_valid)

    return {
        "verified": is_verified,
        "hmac_valid": hmac_valid,
        "ecdsa_valid": ecdsa_valid,
        "alert_id": alert.get("alert_id"),
        "severity": alert.get("severity"),
    }
