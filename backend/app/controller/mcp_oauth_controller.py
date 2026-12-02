from __future__ import annotations

import os
from collections.abc import Mapping
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import cast
from urllib.parse import parse_qsl, urlencode, urlparse, urlsplit, urlunsplit

from flask import Blueprint, Response, abort, jsonify, request
from flask_jwt_extended import (
    current_user,
    jwt_required,  # pyright: ignore[reportUnknownVariableType]
)

from app import config
from app.models import OAuthAuthorizationCode, OAuthClient, User
from app.models.oauth import is_valid_redirect_uri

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


def is_valid_resource(resource: str | None) -> bool:
    if resource is None or resource == "":
        return True
    return resource.rstrip("/") == f"{get_public_base_url()}/mcp"


def _oauth_error(
    error: str, description: str, status: int = 400
) -> tuple[Response, int]:
    return jsonify({"error": error, "error_description": description}), status


def _append_query_params(uri: str, params: dict[str, str]) -> str:
    parts = urlsplit(uri)
    query_items = parse_qsl(parts.query, keep_blank_values=True)
    query_items.extend(params.items())
    return urlunsplit(
        (
            parts.scheme,
            parts.netloc,
            parts.path,
            urlencode(query_items),
            parts.fragment,
        )
    )


@dataclass(frozen=True)
class _ValidatedAuthorizeParams:
    client: OAuthClient
    redirect_uri: str
    code_challenge: str
    scope: str
    state: str | None
    resource: str | None


def _validate_authorize_params(
    params: Mapping[str, object],
) -> tuple[_ValidatedAuthorizeParams | None, tuple[Response, int] | None]:
    response_type = params.get("response_type")
    if response_type != "code":
        return None, _oauth_error(
            "unsupported_response_type", "Only response_type 'code' is supported."
        )

    client_id = params.get("client_id")
    if not isinstance(client_id, str) or not client_id:
        return None, _oauth_error("invalid_client", "client_id is required.")

    client_model = OAuthClient.find_by_client_id(client_id)
    if client_model is None:
        return None, _oauth_error("invalid_client", "Unknown client_id.")

    redirect_uri = params.get("redirect_uri")
    if (
        not isinstance(redirect_uri, str)
        or not redirect_uri
        or not client_model.has_redirect_uri(redirect_uri)
    ):
        return None, _oauth_error(
            "invalid_request", "redirect_uri is missing or not registered for client."
        )

    code_challenge = params.get("code_challenge")
    if not isinstance(code_challenge, str) or not (43 <= len(code_challenge) <= 128):
        return None, _oauth_error(
            "invalid_request",
            "code_challenge must be a string between 43 and 128 characters.",
        )

    code_challenge_method = params.get("code_challenge_method")
    if code_challenge_method != "S256":
        return None, _oauth_error(
            "invalid_request", "code_challenge_method must be 'S256'."
        )

    raw_state = params.get("state")
    if raw_state is not None and not isinstance(raw_state, str):
        return None, _oauth_error("invalid_request", "state must be a string.")

    raw_scope = params.get("scope")
    if raw_scope is None:
        scope = "mcp"
    elif isinstance(raw_scope, str):
        stripped_scope = raw_scope.strip()
        scope = stripped_scope[:256] if stripped_scope else "mcp"
    else:
        return None, _oauth_error("invalid_request", "scope must be a string.")

    raw_resource = params.get("resource")
    if raw_resource is not None and not isinstance(raw_resource, str):
        return None, _oauth_error("invalid_target", "resource must be a string.")
    if not is_valid_resource(raw_resource):
        return None, _oauth_error(
            "invalid_target", "resource does not match this MCP server."
        )

    return (
        _ValidatedAuthorizeParams(
            client=client_model,
            redirect_uri=redirect_uri,
            code_challenge=code_challenge,
            scope=scope,
            state=raw_state,
            resource=raw_resource,
        ),
        None,
    )


@mcp_oauth.route("/register", methods=["POST"])
def register_client() -> tuple[Response, int]:
    raw_body: object = request.get_json(silent=True)
    if not isinstance(raw_body, dict):
        return _oauth_error(
            "invalid_client_metadata", "Request body must be a JSON object."
        )
    body = cast(dict[str, object], raw_body)

    raw_redirect_uris = body.get("redirect_uris")
    if not isinstance(raw_redirect_uris, list) or not raw_redirect_uris:
        return _oauth_error(
            "invalid_client_metadata",
            "redirect_uris must be a non-empty list of valid URIs.",
        )
    redirect_uris: list[str] = []
    for item in cast(list[object], raw_redirect_uris):
        if not isinstance(item, str) or not is_valid_redirect_uri(item):
            return _oauth_error(
                "invalid_client_metadata",
                "All redirect_uris must be valid HTTPS, loopback HTTP, or custom-scheme URIs.",
            )
        redirect_uris.append(item)

    raw_auth_method = body.get("token_endpoint_auth_method")
    if raw_auth_method is not None and raw_auth_method != "none":
        return _oauth_error(
            "invalid_client_metadata",
            "Only token_endpoint_auth_method 'none' is supported.",
        )

    raw_grant_types = body.get("grant_types")
    if raw_grant_types is not None:
        if not isinstance(raw_grant_types, list) or not raw_grant_types:
            return _oauth_error(
                "invalid_client_metadata",
                "grant_types must be a non-empty list of strings.",
            )
        supported_grants = {"authorization_code", "refresh_token"}
        for gt in cast(list[object], raw_grant_types):
            if not isinstance(gt, str) or gt not in supported_grants:
                return _oauth_error(
                    "invalid_client_metadata", "Unsupported grant_type."
                )

    raw_response_types = body.get("response_types")
    if raw_response_types is not None:
        if not isinstance(raw_response_types, list) or not raw_response_types:
            return _oauth_error(
                "invalid_client_metadata",
                "response_types must be a non-empty list of strings.",
            )
        for rt in cast(list[object], raw_response_types):
            if rt != "code":
                return _oauth_error(
                    "invalid_client_metadata", "Only response_type 'code' is supported."
                )

    raw_client_name = body.get("client_name")
    if raw_client_name is None:
        client_name = "MCP Client"
    elif isinstance(raw_client_name, str):
        stripped = raw_client_name.strip()
        client_name = stripped[:128] if stripped else "MCP Client"
    else:
        return _oauth_error("invalid_client_metadata", "client_name must be a string.")

    raw_scope = body.get("scope")
    if raw_scope is None:
        scope = "mcp"
    elif isinstance(raw_scope, str):
        stripped_scope = raw_scope.strip()
        scope = stripped_scope[:256] if stripped_scope else "mcp"
    else:
        return _oauth_error("invalid_client_metadata", "scope must be a string.")

    client_model = OAuthClient.create_client(
        client_name=client_name,
        redirect_uris=redirect_uris,
        scope=scope,
        token_endpoint_auth_method="none",
    )
    return (
        jsonify(
            {
                "client_id": client_model.client_id,
                "client_name": client_model.client_name,
                "redirect_uris": client_model.get_redirect_uris(),
                "grant_types": ["authorization_code", "refresh_token"],
                "response_types": ["code"],
                "token_endpoint_auth_method": client_model.token_endpoint_auth_method,
                "scope": client_model.scope,
                "client_id_issued_at": int(datetime.now(UTC).timestamp()),
            }
        ),
        201,
    )


@mcp_oauth_api.route("/authorize", methods=["GET"])
@jwt_required()
def get_authorize() -> tuple[Response, int]:
    validated, err = _validate_authorize_params(request.args)
    if err is not None or validated is None:
        return (
            err
            if err is not None
            else _oauth_error("invalid_request", "Invalid request.")
        )
    return (
        jsonify(
            {
                "client_id": validated.client.client_id,
                "client_name": validated.client.client_name,
                "redirect_uri": validated.redirect_uri,
                "scope": validated.scope,
                "state": validated.state,
                "resource": validated.resource,
            }
        ),
        200,
    )


@mcp_oauth_api.route("/authorize", methods=["POST"])
@jwt_required()
def post_authorize() -> tuple[Response, int]:
    raw_body: object = request.get_json(silent=True)
    if not isinstance(raw_body, dict):
        return _oauth_error("invalid_request", "Request body must be a JSON object.")
    body = cast(dict[str, object], raw_body)

    validated, err = _validate_authorize_params(body)
    if err is not None or validated is None:
        return (
            err
            if err is not None
            else _oauth_error("invalid_request", "Invalid request.")
        )

    approve = body.get("approve")
    if not isinstance(approve, bool):
        return _oauth_error("invalid_request", "approve must be a boolean.")

    query_params: dict[str, str] = {}
    if approve:
        user = cast(User, current_user)
        raw_code, _ = OAuthAuthorizationCode.issue(
            client=validated.client,
            user=user,
            redirect_uri=validated.redirect_uri,
            code_challenge=validated.code_challenge,
            scope=validated.scope,
            resource=validated.resource or None,
        )
        query_params["code"] = raw_code
    else:
        query_params["error"] = "access_denied"

    if validated.state is not None and validated.state != "":
        query_params["state"] = validated.state

    return (
        jsonify(
            {
                "redirect_uri": _append_query_params(
                    validated.redirect_uri, query_params
                )
            }
        ),
        200,
    )
