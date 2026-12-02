from __future__ import annotations

import os
from urllib.parse import urlparse

from flask import Blueprint, Response, abort, jsonify, request

from app import config

mcp_oauth_well_known = Blueprint("mcp_oauth_well_known", __name__)
mcp_oauth = Blueprint("mcp_oauth", __name__)
mcp_oauth_api = Blueprint("mcp_oauth_api", __name__)


def is_mcp_enabled() -> bool:
    return os.getenv("KITCHENOWL_MCP_ENABLED", "False").lower() == "true"


def get_public_base_url() -> str:
    if config.FRONT_URL:
        return config.FRONT_URL.rstrip("/")

    forwarded_host = request.headers.get("X-Forwarded-Host")
    if forwarded_host:
        host = forwarded_host.split(",", 1)[0].strip()
        if host:
            forwarded_proto = request.headers.get("X-Forwarded-Proto")
            proto = (
                forwarded_proto.split(",", 1)[0].strip()
                if forwarded_proto
                else request.scheme
            ) or request.scheme
            return f"{proto}://{host}".rstrip("/")

    return request.url_root.rstrip("/")


def warn_if_mcp_oauth_not_https() -> None:
    if not is_mcp_enabled():
        return

    front_url = config.FRONT_URL
    if front_url:
        parsed = urlparse(front_url)
        if parsed.scheme == "https":
            return
        if parsed.scheme == "http" and parsed.hostname in ("localhost", "127.0.0.1"):
            return

    config.app.logger.warning(
        "MCP OAuth 2.1 requires HTTPS in production, but FRONT_URL is unset or not HTTPS (%s).",
        front_url,
    )


def _require_mcp_enabled() -> None:
    if not is_mcp_enabled():
        abort(404)


mcp_oauth_well_known.before_request(_require_mcp_enabled)
mcp_oauth.before_request(_require_mcp_enabled)
mcp_oauth_api.before_request(_require_mcp_enabled)


@mcp_oauth_well_known.route("/.well-known/oauth-protected-resource", methods=["GET"])
@mcp_oauth_well_known.route(
    "/.well-known/oauth-protected-resource/mcp", methods=["GET"]
)
def oauth_protected_resource_metadata() -> Response:
    base = get_public_base_url()
    return jsonify(
        {
            "resource": f"{base}/mcp",
            "authorization_servers": [base],
            "bearer_methods_supported": ["header"],
            "scopes_supported": ["mcp"],
        }
    )


@mcp_oauth_well_known.route("/.well-known/oauth-authorization-server", methods=["GET"])
def oauth_authorization_server_metadata() -> Response:
    base = get_public_base_url()
    return jsonify(
        {
            "issuer": base,
            "authorization_endpoint": f"{base}/oauth/authorize",
            "token_endpoint": f"{base}/mcp/oauth/token",
            "registration_endpoint": f"{base}/mcp/oauth/register",
            "revocation_endpoint": f"{base}/mcp/oauth/revoke",
            "response_types_supported": ["code"],
            "grant_types_supported": ["authorization_code", "refresh_token"],
            "code_challenge_methods_supported": ["S256"],
            "token_endpoint_auth_methods_supported": ["none"],
            "scopes_supported": ["mcp"],
        }
    )
