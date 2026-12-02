from __future__ import annotations

import base64
import hashlib
import html
import json
import os
import secrets
from datetime import datetime, timedelta, timezone
from typing import Any
from urllib.parse import parse_qsl, urlencode, urlparse, urlunparse

from flask import Blueprint, Response, redirect, request
from flask_jwt_extended import decode_token
from itsdangerous import BadSignature, SignatureExpired, URLSafeTimedSerializer
from app import db
from app.config import (
    DISABLE_USERNAME_PASSWORD_LOGIN,
    JWT_ACCESS_TOKEN_EXPIRES,
    app,
    bcrypt,
)
from app.models import OAuthAuthorizationCode, OAuthClient, Token, User
from app.util.public_url import public_base_url

oauth = Blueprint("oauth", __name__)

OAUTH_SCOPE = "mcp"
CODE_TTL = timedelta(minutes=5)
SESSION_TTL_SECONDS = 600
OAUTH_COOKIE = "kitchenowl_oauth"
OAUTH_NONCE_COOKIE = "kitchenowl_oauth_nonce"
_PKCE_VERIFIER_CHARS = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
_DEFAULT_REDIRECT_PREFIXES = (
    "https://oauth-redirect.googleusercontent.com/r/",
    "https://oauth-redirect.googleusercontent.com/a/",
    "https://oauth-redirect-sandbox.googleusercontent.com/r/",
    "https://oauth-redirect-sandbox.googleusercontent.com/a/",
    "https://oauth-redirect-test.googleusercontent.com/r/",
    "https://oauth-redirect-test.googleusercontent.com/a/",
    "https://vertexaisearch.cloud.google.com/oauth-redirect",
    "http://127.0.0.1",
    "http://localhost",
)
_AUTH_METHODS = ("none", "client_secret_basic", "client_secret_post")


def _serializer(salt: str) -> URLSafeTimedSerializer:
    return URLSafeTimedSerializer(app.config["SECRET_KEY"], salt=salt)


def _mcp_resource() -> str:
    return f"{public_base_url()}/mcp"


def _as_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value


def _oauth_json(payload: dict[str, Any], status: int = 200) -> Response:
    body = json.dumps(payload)
    response = Response(body, status=status, mimetype="application/json")
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
    return response


def _oauth_error(error: str, description: str, status: int = 400) -> Response:
    return _oauth_json({"error": error, "error_description": description}, status)


def _page(title: str, body: str, status: int = 200) -> Response:
    document = f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="referrer" content="no-referrer">
  <title>{html.escape(title)}</title>
  <style>
    body {{ margin: 0; font-family: Georgia, "Iowan Old Style", serif; background: #f6f1e8; color: #241c14; }}
    main {{ max-width: 28rem; margin: 0 auto; padding: 2.5rem 1.25rem; }}
    h1 {{ font-size: 1.7rem; line-height: 1.2; margin: 0 0 0.75rem; }}
    p, li {{ line-height: 1.45; }}
    form {{ display: grid; gap: 0.75rem; margin-top: 1.25rem; }}
    label {{ display: grid; gap: 0.3rem; font-size: 0.95rem; }}
    input {{ font: inherit; padding: 0.7rem 0.8rem; border: 1px solid #c8b8a2; border-radius: 0.4rem; background: #fff; }}
    button, .secondary {{ font: inherit; padding: 0.75rem 1rem; border-radius: 0.4rem; }}
    button {{ border: 0; background: #2f6f4e; color: #fff; cursor: pointer; }}
    .secondary {{ display: inline-block; text-align: center; text-decoration: none; background: transparent; color: #241c14; border: 1px solid #c8b8a2; }}
    .error {{ background: #f8e4dc; padding: 0.7rem 0.8rem; border-radius: 0.4rem; }}
    .actions {{ display: grid; grid-template-columns: 1fr 1fr; gap: 0.75rem; }}
  </style>
</head>
<body>
  <main>
    <h1>{html.escape(title)}</h1>
    {body}
  </main>
</body>
</html>"""
    response = Response(document, status=status, mimetype="text/html")
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'"
    return response


def _redirect_prefixes() -> tuple[str, ...]:
    extra = os.getenv("KITCHENOWL_OAUTH_REDIRECT_ALLOWLIST", "")
    extras = tuple(part.strip() for part in extra.split(",") if part.strip())
    return _DEFAULT_REDIRECT_PREFIXES + extras


def _valid_redirect_uri(uri: str) -> bool:
    parsed = urlparse(uri)
    if parsed.fragment or parsed.username or parsed.password or not parsed.scheme or not parsed.hostname:
        return False
    if parsed.scheme not in ("https", "http"):
        return False
    hostname = parsed.hostname.lower()
    if parsed.scheme == "http" and hostname not in ("localhost", "127.0.0.1"):
        return False
    # Prefix checks must not accept localhost.evil.example or 127.0.0.1.evil.example.
    return any(_redirect_prefix_matches(uri, prefix) for prefix in _redirect_prefixes())


def _redirect_prefix_matches(uri: str, prefix: str) -> bool:
    if not uri.startswith(prefix):
        return False
    if prefix.endswith("/"):
        return True
    remainder = uri[len(prefix):]
    return remainder == "" or remainder.startswith("/") or remainder.startswith("?")


def _params() -> dict[str, str]:
    if request.is_json:
        payload = request.get_json(silent=True) or {}
        if isinstance(payload, dict):
            return {str(key): str(value) for key, value in payload.items() if value is not None}
    return {key: value for key, value in request.form.items()}


def _sign_txn(payload: dict[str, str]) -> str:
    return str(_serializer("kitchenowl-oauth-txn").dumps(payload))


def _load_txn(token: str) -> dict[str, str] | None:
    try:
        loaded = _serializer("kitchenowl-oauth-txn").loads(token, max_age=SESSION_TTL_SECONDS)
    except (BadSignature, SignatureExpired):
        return None
    if not isinstance(loaded, dict):
        return None
    return {str(key): str(value) for key, value in loaded.items()}


def _session_user_id() -> int | None:
    raw = request.cookies.get(OAUTH_COOKIE)
    if not raw:
        return None
    try:
        loaded = _serializer("kitchenowl-oauth-session").loads(raw, max_age=SESSION_TTL_SECONDS)
    except (BadSignature, SignatureExpired):
        return None
    if not isinstance(loaded, dict) or not isinstance(loaded.get("uid"), int):
        return None
    return int(loaded["uid"])


def _cookie_secure() -> bool:
    # Prefer the configured public origin. The web container can forward its
    # own HTTP scheme when TLS is terminated further upstream.
    if public_base_url().lower().startswith("https://"):
        return True
    forwarded = request.headers.get("X-Forwarded-Proto", "").split(",")[0].strip().lower()
    return request.is_secure or forwarded == "https"


def _set_oauth_cookie(response: Response, name: str, value: str) -> None:
    response.set_cookie(
        name,
        value,
        max_age=SESSION_TTL_SECONDS,
        httponly=True,
        samesite="Lax",
        secure=_cookie_secure(),
        path="/oauth",
    )


def _set_session_cookie(response: Response, user_id: int) -> None:
    token = _serializer("kitchenowl-oauth-session").dumps({"uid": user_id})
    _set_oauth_cookie(response, OAUTH_COOKIE, str(token))


def _browser_nonce() -> str | None:
    nonce = request.cookies.get(OAUTH_NONCE_COOKIE, "")
    if not nonce or len(nonce) > 128:
        return None
    return nonce


def _txn_matches_browser(txn_payload: dict[str, str]) -> bool:
    nonce = _browser_nonce()
    expected = txn_payload.get("nonce", "")
    if not nonce or not expected:
        return False
    return secrets.compare_digest(nonce, expected)


def _resource_matches(resource: str | None) -> bool:
    if not resource:
        return True
    return resource.rstrip("/") == _mcp_resource().rstrip("/")


def _authorization_metadata() -> dict[str, Any]:
    base = public_base_url()
    return {
        "issuer": base,
        "authorization_endpoint": f"{base}/oauth/authorize",
        "token_endpoint": f"{base}/oauth/token",
        "registration_endpoint": f"{base}/oauth/register",
        "revocation_endpoint": f"{base}/oauth/revoke",
        "response_types_supported": ["code"],
        "grant_types_supported": ["authorization_code", "refresh_token"],
        "code_challenge_methods_supported": ["S256"],
        "token_endpoint_auth_methods_supported": list(_AUTH_METHODS),
        "scopes_supported": [OAUTH_SCOPE],
    }


@oauth.route("/.well-known/oauth-authorization-server", methods=["GET"])
@oauth.route("/.well-known/oauth-authorization-server/mcp", methods=["GET"])
@oauth.route("/.well-known/openid-configuration", methods=["GET"])
def authorization_server_metadata():
    response = _oauth_json(_authorization_metadata())
    response.headers["Access-Control-Allow-Origin"] = "*"
    return response


@oauth.route("/.well-known/oauth-protected-resource", methods=["GET"])
@oauth.route("/.well-known/oauth-protected-resource/mcp", methods=["GET"])
def protected_resource_metadata():
    base = public_base_url()
    response = _oauth_json(
        {
            "resource": _mcp_resource(),
            "authorization_servers": [base],
            "scopes_supported": [OAUTH_SCOPE],
            "bearer_methods_supported": ["header"],
            "resource_name": "KitchenOwl",
        }
    )
    response.headers["Access-Control-Allow-Origin"] = "*"
    return response


@oauth.route("/oauth/register", methods=["POST"])
def register_client():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        payload = request.form.to_dict()

    redirect_uris = payload.get("redirect_uris") or []
    if isinstance(redirect_uris, str):
        redirect_uris = [redirect_uris]
    if not isinstance(redirect_uris, list) or not redirect_uris or len(redirect_uris) > 10:
        return _oauth_error("invalid_client_metadata", "redirect_uris must contain 1 to 10 URLs")
    uris = [str(uri) for uri in redirect_uris]
    if any(not _valid_redirect_uri(uri) or len(uri) > 512 for uri in uris):
        return _oauth_error(
            "invalid_redirect_uri",
            "Redirect URI is not allowed. Gemini redirect URLs are accepted by default.",
        )

    requested_method = str(payload.get("token_endpoint_auth_method") or "none")
    if requested_method not in _AUTH_METHODS:
        return _oauth_error("invalid_client_metadata", "Unsupported token endpoint authentication method")

    grant_types = payload.get("grant_types") or ["authorization_code", "refresh_token"]
    if not isinstance(grant_types, list) or any(
        grant not in ("authorization_code", "refresh_token") for grant in grant_types
    ):
        return _oauth_error("invalid_client_metadata", "Only authorization_code and refresh_token grants are supported")

    client_name = str(payload.get("client_name") or "MCP client").strip()[:128] or "MCP client"
    client = OAuthClient()
    client.client_id = secrets.token_urlsafe(24)
    client.client_name = client_name
    client.redirect_uris = json.dumps(uris)
    client.token_endpoint_auth_method = requested_method
    secret = None
    if requested_method != "none":
        secret = secrets.token_urlsafe(32)
        client.client_secret_hash = bcrypt.generate_password_hash(secret).decode("utf-8")
    client.save()

    issued_at = int(datetime.now(timezone.utc).timestamp())
    body: dict[str, Any] = {
        "client_id": client.client_id,
        "client_id_issued_at": issued_at,
        "client_name": client.client_name,
        "redirect_uris": uris,
        "grant_types": ["authorization_code", "refresh_token"],
        "response_types": ["code"],
        "token_endpoint_auth_method": requested_method,
        "scope": OAUTH_SCOPE,
    }
    if secret is not None:
        body["client_secret"] = secret
        body["client_secret_expires_at"] = 0
    return _oauth_json(body, 201)


def _validated_authorize_args(args: dict[str, str]) -> tuple[OAuthClient, dict[str, str]] | Response:
    client = OAuthClient.find_by_client_id(args.get("client_id", ""))
    if client is None:
        return _page("Unknown app", "<p>This connection request is not from a registered app.</p>", 400)
    redirect_uri = args.get("redirect_uri", "")
    if redirect_uri not in client.redirect_uri_list():
        return _page("Redirect not allowed", "<p>This app is not allowed to return to that address.</p>", 400)
    if args.get("response_type") != "code":
        return _page("Unsupported response", "<p>Only the authorization code response is supported.</p>", 400)
    if args.get("code_challenge_method", "S256") != "S256" or not args.get("code_challenge"):
        return _page("PKCE required", "<p>This server requires a S256 code challenge.</p>", 400)
    if not args.get("state") or len(args.get("state", "")) > 512:
        return _page("Missing state", "<p>The sign-in request did not include a state value.</p>", 400)
    if not _resource_matches(args.get("resource")):
        return _page("Wrong resource", "<p>This sign-in request is not for this KitchenOwl server.</p>", 400)
    scope = args.get("scope") or OAUTH_SCOPE
    if scope != OAUTH_SCOPE:
        return _page("Unsupported permission", "<p>The only supported permission is access to your KitchenOwl data.</p>", 400)
    txn = {
        "client_id": client.client_id,
        "redirect_uri": redirect_uri,
        "code_challenge": args["code_challenge"],
        "state": args["state"],
        "scope": scope,
        "resource": args.get("resource") or _mcp_resource(),
    }
    return client, txn


def _login_body(txn: str, error: str | None = None) -> str:
    error_html = f'<p class="error">{html.escape(error)}</p>' if error else ""
    return f"""
    <p>Sign in with your KitchenOwl account so Gemini can read and update your shopping list. You will be asked to approve access on the next step.</p>
    {error_html}
    <form method="post" action="/oauth/login">
      <input type="hidden" name="txn" value="{html.escape(txn)}">
      <label>Username or email<input name="username" autocomplete="username" required></label>
      <label>Password<input name="password" type="password" autocomplete="current-password" required></label>
      <button type="submit">Continue</button>
    </form>
    """


def _consent_body(client: OAuthClient, txn: str) -> str:
    host = urlparse(client.redirect_uri_list()[0]).netloc if client.redirect_uri_list() else "the requesting app"
    return f"""
    <p><strong>{html.escape(client.client_name)}</strong> wants to use your KitchenOwl account. After you allow it, you can talk to Gemini about your shopping list.</p>
    <ul>
      <li>Read and change shopping lists, items, recipes, tags, the meal plan, and expenses</li>
      <li>Only in households you already belong to</li>
      <li>Return to {html.escape(host)}</li>
    </ul>
    <form method="post" action="/oauth/consent">
      <input type="hidden" name="txn" value="{html.escape(txn)}">
      <div class="actions">
        <button type="submit" name="decision" value="approve">Allow</button>
        <button type="submit" name="decision" value="deny" class="secondary">Deny</button>
      </div>
    </form>
    """


@oauth.route("/oauth/authorize", methods=["GET"])
def authorize():
    if DISABLE_USERNAME_PASSWORD_LOGIN:
        return _page(
            "Password login disabled",
            "<p>Gemini connects with a KitchenOwl username and password. This server has password login disabled.</p>",
            403,
        )
    validated = _validated_authorize_args({key: request.args.get(key, "") for key in request.args})
    if isinstance(validated, Response):
        return validated
    client, txn_payload = validated
    nonce = _browser_nonce() or secrets.token_urlsafe(32)
    txn_payload["nonce"] = nonce
    txn = _sign_txn(txn_payload)
    user_id = _session_user_id()
    user = User.find_by_id(user_id) if user_id is not None else None
    if user is None:
        response = _page("Connect KitchenOwl", _login_body(txn))
    else:
        response = _page(f"Allow {client.client_name}", _consent_body(client, txn))
    _set_oauth_cookie(response, OAUTH_NONCE_COOKIE, nonce)
    return response


@oauth.route("/oauth/login", methods=["POST"])
def oauth_login():
    txn_payload = _load_txn(request.form.get("txn", ""))
    if txn_payload is None or not _txn_matches_browser(txn_payload):
        return _page("Sign-in expired", "<p>Start the connection again from the Gemini app.</p>", 400)
    username = request.form.get("username", "").lower().replace(" ", "")
    user = User.find_by_email(username) if "@" in username else User.find_by_username(username)
    if user is None or not user.check_password(request.form.get("password", "")):
        return _page(
            "Connect KitchenOwl",
            _login_body(request.form.get("txn", ""), "Username or password is incorrect."),
            401,
        )
    client = OAuthClient.find_by_client_id(txn_payload["client_id"])
    if client is None:
        return _page("Unknown app", "<p>This connection request is not from a registered app.</p>", 400)
    response = _page(f"Allow {client.client_name}", _consent_body(client, request.form.get("txn", "")))
    _set_session_cookie(response, user.id)
    return response


def _redirect_with(redirect_uri: str, params: dict[str, str]) -> Response:
    parts = urlparse(redirect_uri)
    query = dict(parse_qsl(parts.query, keep_blank_values=True))
    query.update(params)
    target = urlunparse(parts._replace(query=urlencode(query)))
    response = redirect(target, code=302)
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response


@oauth.route("/oauth/consent", methods=["POST"])
def oauth_consent():
    txn_payload = _load_txn(request.form.get("txn", ""))
    if txn_payload is None or not _txn_matches_browser(txn_payload):
        return _page("Sign-in expired", "<p>Start the connection again from the Gemini app.</p>", 400)
    client = OAuthClient.find_by_client_id(txn_payload["client_id"])
    if client is None or txn_payload["redirect_uri"] not in client.redirect_uri_list():
        return _page("Unknown app", "<p>This connection request is not from a registered app.</p>", 400)

    decision = request.form.get("decision", "")
    if decision != "approve":
        return _redirect_with(
            txn_payload["redirect_uri"],
            {"error": "access_denied", "state": txn_payload["state"]},
        )

    user_id = _session_user_id()
    user = User.find_by_id(user_id) if user_id is not None else None
    if user is None:
        return _page("Connect KitchenOwl", _login_body(request.form.get("txn", "")), 401)

    raw_code = secrets.token_urlsafe(32)
    code = OAuthAuthorizationCode()
    code.code_hash = hashlib.sha256(raw_code.encode("ascii")).hexdigest()
    code.client_id = client.client_id
    code.user_id = user.id
    code.redirect_uri = txn_payload["redirect_uri"]
    code.code_challenge = txn_payload["code_challenge"]
    code.scope = OAUTH_SCOPE
    code.resource = txn_payload.get("resource") or _mcp_resource()
    code.expires_at = datetime.now(timezone.utc) + CODE_TTL
    code.save()
    return _redirect_with(
        txn_payload["redirect_uri"],
        {"code": raw_code, "state": txn_payload["state"]},
    )


def _pkce_s256(verifier: str) -> str:
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    return base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")


def _authenticate_client(
    client: OAuthClient,
    params: dict[str, str],
    require_client_id: bool = True,
) -> Response | None:
    if client.token_endpoint_auth_method == "none":
        presented = params.get("client_id")
        if presented != client.client_id and (require_client_id or presented):
            return _oauth_error("invalid_client", "client_id does not match", 401)
        return None

    presented_secret = None
    authorization = request.authorization
    if authorization is not None and authorization.type == "basic":
        if authorization.username != client.client_id:
            return _oauth_error("invalid_client", "client authentication failed", 401)
        presented_secret = authorization.password
    else:
        presented_secret = params.get("client_secret")
    if (
        not presented_secret
        or not client.client_secret_hash
        or not bcrypt.check_password_hash(client.client_secret_hash, presented_secret)
    ):
        return _oauth_error("invalid_client", "client authentication failed", 401)
    return None


def _issue_tokens(
    user: User,
    client: OAuthClient,
    resource: str | None,
    raw_refresh: str | None = None,
    refresh_model: Token | None = None,
) -> Response:
    claims = {"oauth_client_id": client.client_id, "scope": OAUTH_SCOPE}
    if raw_refresh is not None and refresh_model is not None:
        # Gemini persistent linking requires the same refresh token back.
        refresh_token = raw_refresh
    else:
        refresh_token, refresh_model = Token.create_refresh_token(
            user,
            device=client.client_name[:32] or "Gemini",
            additional_claims=claims,
        )
    assert refresh_model is not None
    access_token, _ = Token.create_access_token(user, refresh_model, additional_claims=claims)
    body: dict[str, Any] = {
        "access_token": access_token,
        "token_type": "Bearer",
        "expires_in": int(JWT_ACCESS_TOKEN_EXPIRES.total_seconds()),
        "refresh_token": refresh_token,
        "scope": OAUTH_SCOPE,
    }
    if resource:
        body["resource"] = resource
    return _oauth_json(body)


@oauth.route("/oauth/token", methods=["POST"])
def token():
    params = _params()
    grant = params.get("grant_type", "")
    now = datetime.now(timezone.utc)
    OAuthAuthorizationCode.query.filter(OAuthAuthorizationCode.expires_at < now).delete()
    db.session.commit()

    if grant == "authorization_code":
        raw_code = params.get("code", "")
        code_hash = hashlib.sha256(raw_code.encode("utf-8")).hexdigest() if raw_code else ""
        code = OAuthAuthorizationCode.find_by_code_hash(code_hash)
        client = OAuthClient.find_by_client_id(code.client_id) if code else None
        if code is None or client is None or code.used_at is not None:
            return _oauth_error("invalid_grant", "Authorization code is invalid")
        if _as_utc(code.expires_at) < now:
            return _oauth_error("invalid_grant", "Authorization code has expired")
        if params.get("redirect_uri") != code.redirect_uri:
            return _oauth_error("invalid_grant", "redirect_uri does not match")
        auth_error = _authenticate_client(client, params)
        if auth_error is not None:
            return auth_error
        verifier = params.get("code_verifier", "")
        if (
            not verifier
            or len(verifier) < 43
            or len(verifier) > 128
            or any(char not in _PKCE_VERIFIER_CHARS for char in verifier)
        ):
            return _oauth_error("invalid_grant", "code_verifier is invalid")
        if not secrets.compare_digest(_pkce_s256(verifier), code.code_challenge):
            return _oauth_error("invalid_grant", "PKCE verification failed")
        requested_resource = params.get("resource")
        if requested_resource and not _resource_matches(requested_resource):
            return _oauth_error("invalid_target", "resource is not this KitchenOwl server")
        if (
            requested_resource
            and code.resource
            and requested_resource.rstrip("/") != code.resource.rstrip("/")
        ):
            return _oauth_error("invalid_grant", "resource does not match the authorization request")

        updated = OAuthAuthorizationCode.query.filter(
            OAuthAuthorizationCode.id == code.id,
            OAuthAuthorizationCode.used_at.is_(None),
        ).update({"used_at": now})
        db.session.commit()
        if updated != 1:
            return _oauth_error("invalid_grant", "Authorization code has already been used")

        user = User.find_by_id(code.user_id)
        if user is None:
            return _oauth_error("invalid_grant", "User no longer exists")
        return _issue_tokens(user, client, code.resource)

    if grant == "refresh_token":
        raw_refresh = params.get("refresh_token", "")
        if not raw_refresh:
            return _oauth_error("invalid_grant", "refresh_token is required")
        try:
            decoded = decode_token(raw_refresh)
        except Exception:
            return _oauth_error("invalid_grant", "refresh_token is invalid")
        if not isinstance(decoded, dict) or decoded.get("type") != "refresh":
            return _oauth_error("invalid_grant", "refresh_token is invalid")
        oauth_client_id = decoded.get("oauth_client_id")
        if not isinstance(oauth_client_id, str):
            return _oauth_error("invalid_grant", "refresh_token was not issued for an MCP client")
        client = OAuthClient.find_by_client_id(oauth_client_id)
        if client is None:
            return _oauth_error("invalid_grant", "OAuth client no longer exists")
        auth_error = _authenticate_client(client, params)
        if auth_error is not None:
            return auth_error
        jti = decoded.get("jti")
        token_model = Token.find_by_jti(jti) if isinstance(jti, str) else None
        if token_model is None or token_model.type != "refresh":
            return _oauth_error("invalid_grant", "refresh_token is no longer valid")
        return _issue_tokens(
            token_model.user,
            client,
            _mcp_resource(),
            raw_refresh=raw_refresh,
            refresh_model=token_model,
        )

    return _oauth_error("unsupported_grant_type", "Unsupported grant_type")


@oauth.route("/oauth/revoke", methods=["POST"])
def revoke_token():
    params = _params()
    raw = params.get("token", "")
    if not raw:
        return _oauth_json({})
    try:
        decoded = decode_token(raw, allow_expired=True)
    except Exception:
        return _oauth_json({})
    if not isinstance(decoded, dict):
        return _oauth_json({})
    oauth_client_id = decoded.get("oauth_client_id")
    if not isinstance(oauth_client_id, str):
        return _oauth_json({})
    client = OAuthClient.find_by_client_id(oauth_client_id)
    if client is None:
        return _oauth_json({})
    auth_error = _authenticate_client(client, params, require_client_id=False)
    if auth_error is not None:
        return auth_error
    jti = decoded.get("jti")
    token_model = Token.find_by_jti(jti) if isinstance(jti, str) else None
    if token_model is None:
        return _oauth_json({})
    if token_model.type == "access":
        token_model.delete()
    else:
        token_model.delete_token_familiy()
    return _oauth_json({})
