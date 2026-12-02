from flask import request

from app.config import FRONT_URL


def public_base_url() -> str:
    """Origin clients should use for this KitchenOwl instance.

    Prefer FRONT_URL so discovery documents stay stable behind a reverse proxy.
    """
    if FRONT_URL:
        return FRONT_URL.rstrip("/")

    forwarded_proto = request.headers.get("X-Forwarded-Proto", request.scheme)
    forwarded_host = request.headers.get("X-Forwarded-Host", request.host)
    proto = forwarded_proto.split(",")[0].strip() or request.scheme
    host = forwarded_host.split(",")[0].strip() or request.host
    return f"{proto}://{host}"
