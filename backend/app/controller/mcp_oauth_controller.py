from __future__ import annotations

import base64
import hashlib
import hmac
import os
from collections.abc import Mapping
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import cast
from urllib.parse import parse_qsl, urlencode, urlparse, urlsplit, urlunsplit

from flask import Blueprint, Response, abort, jsonify, request
from flask_jwt_extended import (
    current_user,
    decode_token,  # pyright: ignore[reportUnknownVariableType]
    jwt_required,  # pyright: ignore[reportUnknownVariableType]
)
from flask_jwt_extended.exceptions import JWTExtendedException
from jwt import PyJWTError

from app import config, db
from app.errors import UnauthorizedRequest
from app.models import OAuthAuthorizationCode, OAuthClient, Token, User
from app.models.oauth import is_valid_redirect_uri

mcp_oauth_well_known = Blueprint("mcp_oauth_well_known", __name__)
mcp_oauth = Blueprint("mcp_oauth", __name__)
mcp_oauth_api = Blueprint("mcp_oauth_api", __name__)


def is_mcp_enabled() -> bool:
    return os.getenv("KITCHENOWL_MCP_ENABLED", "False").lower() == "true"


def get_public_base_url() -> str:
    if config.FRONT_URL:
        return config.FRONT_URL.rstrip("/")

    forwarded_proto = request.headers.get("X-Forwarded-Proto")
    raw_proto = (
        forwarded_proto.split(",", 1)[0].strip().lower() if forwarded_proto else ""
    )
    proto = raw_proto if raw_proto in {"http", "https"} else request.scheme

    forwarded_host = request.headers.get("X-Forwarded-Host")
    raw_host = forwarded_host.split(",", 1)[0].strip() if forwarded_host else ""
    host = raw_host or request.host

    if host:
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
        if parsed.scheme == "http" and parsed.hostname in (
            "localhost",
            "127.0.0.1",
            "::1",
        ):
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
@mcp_oauth_well_known.route(
    "/.well-known/oauth-authorization-server/mcp", methods=["GET"]
)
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
        # The cleanup job may have deleted the client since it was validated
        authorized = (
            db.session.query(OAuthClient)
            .filter(OAuthClient.client_id == validated.client.client_id)
            .update({"authorized_at": datetime.now(UTC)}, synchronize_session=False)
        )
        db.session.commit()
        if authorized != 1:
            return _oauth_error("invalid_client", "Unknown client_id.")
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


def verify_pkce_s256(code_verifier: str, code_challenge: str) -> bool:
    if not (43 <= len(code_verifier) <= 128):
        return False
    try:
        verifier_bytes = code_verifier.encode("ascii")
    except UnicodeEncodeError:
        return False
    computed = (
        base64.urlsafe_b64encode(hashlib.sha256(verifier_bytes).digest())
        .rstrip(b"=")
        .decode("ascii")
    )
    return hmac.compare_digest(computed, code_challenge)


def _extract_form_or_json() -> Mapping[str, object]:
    if request.form:
        return request.form
    raw_body: object = request.get_json(silent=True)
    if isinstance(raw_body, dict):
        return cast(dict[str, object], raw_body)
    return {}


def _token_response(
    payload: dict[str, object], status: int = 200
) -> tuple[Response, int]:
    response = jsonify(payload)
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
    return response, status


def _token_error(
    error: str, description: str, status: int = 400
) -> tuple[Response, int]:
    return _token_response(
        {"error": error, "error_description": description}, status=status
    )


def _handle_authorization_code_grant(
    params: Mapping[str, object],
) -> tuple[Response, int]:
    code = params.get("code")
    client_id = params.get("client_id")
    redirect_uri = params.get("redirect_uri")
    code_verifier = params.get("code_verifier")
    if (
        not isinstance(code, str)
        or not code
        or not isinstance(client_id, str)
        or not client_id
        or not isinstance(redirect_uri, str)
        or not redirect_uri
        or not isinstance(code_verifier, str)
        or not code_verifier
    ):
        return _token_error(
            "invalid_request",
            "code, client_id, redirect_uri, and code_verifier are required.",
        )

    resource = params.get("resource")
    if resource is not None and not isinstance(resource, str):
        return _token_error("invalid_target", "resource must be a string.")

    code_model = OAuthAuthorizationCode.find_by_raw_code(code)
    if code_model is None:
        return _token_error("invalid_grant", "Invalid authorization code.")

    if code_model.used_at is not None:
        if code_model.issued_refresh_token_id is not None:
            issued_refresh = Token.find_by_id(code_model.issued_refresh_token_id)
            if issued_refresh is not None:
                issued_refresh.delete_token_familiy()
        return _token_error(
            "invalid_grant", "Authorization code has already been used."
        )

    expires_at = code_model.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=UTC)
    if expires_at <= datetime.now(UTC):
        return _token_error("invalid_grant", "Authorization code has expired.")

    if code_model.client_id != client_id or code_model.redirect_uri != redirect_uri:
        return _token_error(
            "invalid_grant", "client_id or redirect_uri does not match."
        )

    if not is_valid_resource(resource):
        return _token_error(
            "invalid_target", "resource does not match this MCP server."
        )
    if (
        code_model.resource
        and resource
        and resource.rstrip("/") != code_model.resource.rstrip("/")
    ):
        return _token_error(
            "invalid_target", "resource does not match authorization code."
        )

    if not verify_pkce_s256(code_verifier, code_model.code_challenge):
        return _token_error("invalid_grant", "Invalid code_verifier.")

    user = User.find_by_id(code_model.user_id)
    client = OAuthClient.find_by_client_id(code_model.client_id)
    if user is None or client is None:
        return _token_error("invalid_grant", "Invalid authorization grant.")

    now = datetime.now(UTC)
    claimed = (
        db.session.query(OAuthAuthorizationCode)
        .filter(
            OAuthAuthorizationCode.code_hash == code_model.code_hash,
            OAuthAuthorizationCode.used_at.is_(None),
        )
        .update({"used_at": now}, synchronize_session=False)
    )
    db.session.commit()
    if claimed != 1:
        refetched = OAuthAuthorizationCode.find_by_raw_code(code)
        if refetched is not None and refetched.issued_refresh_token_id is not None:
            issued_refresh = Token.find_by_id(refetched.issued_refresh_token_id)
            if issued_refresh is not None:
                issued_refresh.delete_token_familiy()
        return _token_error(
            "invalid_grant", "Authorization code has already been used."
        )

    oauth_claims: dict[str, object] = {
        "scope": code_model.scope,
        "mcp_oauth": True,
        "client_id": client.client_id,
    }
    refresh_token, refresh_model = Token.create_refresh_token(
        user, device=f"MCP: {client.client_name}", additional_claims=oauth_claims
    )
    access_token, _ = Token.create_access_token(
        user, refresh_model, additional_claims=oauth_claims
    )
    code_model.used_at = now
    code_model.issued_refresh_token_id = refresh_model.id
    code_model.save()

    return _token_response(
        {
            "access_token": access_token,
            "token_type": "Bearer",
            "expires_in": int(config.JWT_ACCESS_TOKEN_EXPIRES.total_seconds()),
            "refresh_token": refresh_token,
            "scope": code_model.scope,
        },
        status=200,
    )


def _handle_refresh_token_grant(
    params: Mapping[str, object],
) -> tuple[Response, int]:
    raw_refresh = params.get("refresh_token")
    if not isinstance(raw_refresh, str) or not raw_refresh:
        return _token_error("invalid_grant", "refresh_token is required.")

    resource = params.get("resource")
    if resource is not None and not isinstance(resource, str):
        return _token_error("invalid_target", "resource must be a string.")
    if not is_valid_resource(resource):
        return _token_error(
            "invalid_target", "resource does not match this MCP server."
        )

    try:
        decoded = cast(dict[str, object], decode_token(raw_refresh))
    except (PyJWTError, JWTExtendedException, ValueError, TypeError):
        return _token_error("invalid_grant", "Invalid or expired refresh token.")

    if decoded.get("type") != "refresh" or decoded.get("mcp_oauth") is not True:
        return _token_error("invalid_grant", "Token is not an OAuth refresh token.")

    client_id = params.get("client_id")
    if not isinstance(client_id, str) or not client_id:
        return _token_error("invalid_request", "client_id is required.")
    if decoded.get("client_id") != client_id:
        return _token_error(
            "invalid_grant", "Refresh token was not issued to this client."
        )

    scope_raw = decoded.get("scope")
    scope = scope_raw if isinstance(scope_raw, str) and scope_raw else "mcp"
    oauth_claims: dict[str, object] = {
        "scope": scope,
        "mcp_oauth": True,
        "client_id": client_id,
    }

    jti = decoded.get("jti")
    sub = decoded.get("sub")
    if not isinstance(jti, str) or not isinstance(sub, (int, str)):
        return _token_error("invalid_grant", "Invalid refresh token claims.")
    try:
        user_id = int(sub)
    except ValueError:
        return _token_error("invalid_grant", "Invalid refresh token subject.")

    refresh_model = Token.find_by_jti(jti)
    user = User.find_by_id(user_id)
    if refresh_model is None or user is None or refresh_model.user_id != user.id:
        return _token_error("invalid_grant", "Refresh token not found or revoked.")

    try:
        new_refresh_token, new_refresh_model = Token.create_refresh_token(
            user, oldRefreshToken=refresh_model, additional_claims=oauth_claims
        )
        access_token, _ = Token.create_access_token(
            user, new_refresh_model, additional_claims=oauth_claims
        )
    except UnauthorizedRequest:
        return _token_error("invalid_grant", "Refresh token is no longer valid.")

    return _token_response(
        {
            "access_token": access_token,
            "token_type": "Bearer",
            "expires_in": int(config.JWT_ACCESS_TOKEN_EXPIRES.total_seconds()),
            "refresh_token": new_refresh_token,
            "scope": scope,
        },
        status=200,
    )


@mcp_oauth.route("/token", methods=["POST"])
def token_endpoint() -> tuple[Response, int]:
    params = _extract_form_or_json()
    grant_type = params.get("grant_type")
    if grant_type == "authorization_code":
        return _handle_authorization_code_grant(params)
    if grant_type == "refresh_token":
        return _handle_refresh_token_grant(params)
    return _token_error("unsupported_grant_type", "Unsupported grant_type.")


@mcp_oauth.route("/revoke", methods=["POST"])
def revoke_token() -> tuple[str, int]:
    params = _extract_form_or_json()
    raw_token = params.get("token")
    if isinstance(raw_token, str) and raw_token:
        decoded: dict[str, object] | None
        try:
            decoded = cast(
                dict[str, object], decode_token(raw_token, allow_expired=True)
            )
        except (PyJWTError, JWTExtendedException, ValueError, TypeError):
            decoded = None
        if decoded is not None:
            jti = decoded.get("jti")
            if isinstance(jti, str):
                token_model = Token.find_by_jti(jti)
                if token_model is not None:
                    if token_model.type == "access":
                        refresh_parent = cast(Token | None, token_model.refresh_token)
                        if refresh_parent is not None:
                            refresh_parent.delete_token_familiy()
                        else:
                            token_model.delete()
                    elif token_model.type in (
                        "refresh",
                        "invalidated_refresh",
                        "revoked_refresh",
                    ):
                        token_model.delete_token_familiy()
                    else:
                        token_model.delete()
    return "", 200
