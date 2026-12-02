from flask import request

from app.config import FRONT_URL


def _header_value(name: str, fallback: str) -> str:
    raw = request.headers.get(name, fallback)
    value = raw.split(",")[0].strip()
    if not value or any(char in value for char in "/\\@ \t\r\n"):
        return fallback
    return value


def public_base_url() -> str:
    """Origin clients should use for this KitchenOwl instance.

    Prefer FRONT_URL so discovery documents stay stable behind a reverse proxy.
    """
    if FRONT_URL:
        return FRONT_URL.strip().rstrip("/")

    proto = _header_value("X-Forwarded-Proto", request.scheme)
    host = _header_value("X-Forwarded-Host", request.host)
    if proto not in ("http", "https"):
        proto = request.scheme
    return f"{proto}://{host}"
