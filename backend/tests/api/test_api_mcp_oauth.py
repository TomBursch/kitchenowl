from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from threading import Event
from unittest.mock import patch

import pytest

from app import app, db
from app.jobs.jobs import halfHourly
from app.models import OAuthAuthorizationCode, OAuthClient, Token, User
from app.models.oauth import (
    OAUTH_CODE_EXPIRES,
    hash_oauth_code,
    is_valid_redirect_uri,
)


@pytest.mark.parametrize(
    "uri,expected",
    [
        ("https://claude.ai/api/mcp/auth_callback", True),
        ("http://localhost:8080/callback", True),
        ("http://127.0.0.1:43210/oauth/cb", True),
        ("http://[::1]:9000/cb", True),
        ("cursor://anysphere.cursor-mcp/oauth/callback", True),
        ("my-app+v1.0://callback", True),
        ("http://evil.example.com/cb", False),
        ("https:///missing-host", False),
        ("javascript:alert(1)", False),
        ("data:text/html,hi", False),
        ("vbscript:msgbox(1)", False),
        ("file:///etc/passwd", False),
        ("https://claude.ai/cb#fragment", False),
        ("https://claude.ai/cb#", False),
        ("https://:8080/cb", False),
        ("https://claude.ai/cb with space", False),
        ("https://claude.ai/cb\n", False),
        ("https://claude.ai/" + "a" * 512, False),
        ("http://[::1/cb", False),
        ("/relative/path", False),
        ("", False),
    ],
)
def test_is_valid_redirect_uri(uri, expected):
    assert is_valid_redirect_uri(uri) is expected


def test_oauth_client_create_and_lookup(user_client):
    client_model = OAuthClient.create_client(
        client_name="Claude Desktop",
        redirect_uris=[
            "http://127.0.0.1:5555/callback",
            "https://claude.ai/api/mcp/auth_callback",
        ],
    )
    assert client_model.client_id
    assert client_model.client_name == "Claude Desktop"
    assert client_model.token_endpoint_auth_method == "none"
    assert client_model.scope == "mcp"
    assert client_model.get_redirect_uris() == [
        "http://127.0.0.1:5555/callback",
        "https://claude.ai/api/mcp/auth_callback",
    ]
    assert client_model.has_redirect_uri("http://127.0.0.1:5555/callback") is True
    assert client_model.has_redirect_uri("http://127.0.0.1:9999/other") is False

    found = OAuthClient.find_by_client_id(client_model.client_id)
    assert found is not None
    assert found.client_id == client_model.client_id
    assert OAuthClient.find_by_client_id("nonexistent") is None


def test_oauth_code_issue_hashes_and_expires(user_client):
    user = User.find_by_username("testuser")
    assert user is not None
    client_model = OAuthClient.create_client(
        client_name="Claude Desktop",
        redirect_uris=["http://127.0.0.1:5555/callback"],
    )
    raw_code, code_model = OAuthAuthorizationCode.issue(
        client=client_model,
        user=user,
        redirect_uri="http://127.0.0.1:5555/callback",
        code_challenge="E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
        resource="https://kitchenowl.example.com/mcp",
    )
    assert OAUTH_CODE_EXPIRES == timedelta(minutes=5)
    assert code_model.code_hash == hash_oauth_code(raw_code)
    assert code_model.code_hash != raw_code
    assert code_model.code_challenge_method == "S256"
    assert code_model.scope == "mcp"
    assert code_model.resource == "https://kitchenowl.example.com/mcp"
    assert code_model.used_at is None
    assert code_model.issued_refresh_token_id is None
    assert OAuthAuthorizationCode.find_by_raw_code(raw_code) is not None

    # Issue a second code that remains valid to verify delete_expired is selective
    valid_raw_code, _ = OAuthAuthorizationCode.issue(
        client=client_model,
        user=user,
        redirect_uri="http://127.0.0.1:5555/callback",
        code_challenge="E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
    )

    code_model.expires_at = datetime.now(UTC) - timedelta(seconds=1)
    code_model.save()
    OAuthAuthorizationCode.delete_expired()
    assert OAuthAuthorizationCode.find_by_raw_code(raw_code) is None
    assert OAuthAuthorizationCode.find_by_raw_code(valid_raw_code) is not None


def test_half_hourly_cleans_expired_oauth_codes(user_client):
    with patch.object(OAuthAuthorizationCode, "delete_expired") as mock_delete:
        halfHourly()
        mock_delete.assert_called_once()


def test_protected_resource_metadata_paths(client, monkeypatch):
    from app import config

    monkeypatch.setattr(config, "FRONT_URL", "https://kitchenowl.example.org/")

    for path in (
        "/.well-known/oauth-protected-resource",
        "/.well-known/oauth-protected-resource/mcp",
    ):
        res = client.get(path)
        assert res.status_code == 200
        body = res.get_json()
        assert body["resource"] == "https://kitchenowl.example.org/mcp"
        assert body["authorization_servers"] == ["https://kitchenowl.example.org"]
        assert body["bearer_methods_supported"] == ["header"]
        assert "mcp" in body["scopes_supported"]


def test_authorization_server_metadata_respects_forwarded_headers(client, monkeypatch):
    from app import config

    monkeypatch.setattr(config, "FRONT_URL", None)

    res = client.get(
        "/.well-known/oauth-authorization-server",
        headers={
            "X-Forwarded-Proto": "https, http",
            "X-Forwarded-Host": "ko.example.net, internal:8080",
        },
    )
    assert res.status_code == 200
    body = res.get_json()
    assert body["issuer"] == "https://ko.example.net"
    assert body["authorization_endpoint"] == "https://ko.example.net/oauth/authorize"
    assert body["token_endpoint"] == "https://ko.example.net/mcp/oauth/token"
    assert body["registration_endpoint"] == "https://ko.example.net/mcp/oauth/register"
    assert body["revocation_endpoint"] == "https://ko.example.net/mcp/oauth/revoke"
    assert body["code_challenge_methods_supported"] == ["S256"]
    assert "authorization_code" in body["grant_types_supported"]
    assert "refresh_token" in body["grant_types_supported"]


def test_authorization_server_metadata_forwarded_proto_independently(
    client, monkeypatch
):
    from app import config

    monkeypatch.setattr(config, "FRONT_URL", None)

    # X-Forwarded-Proto without X-Forwarded-Host should still use https with Host
    res = client.get(
        "/.well-known/oauth-authorization-server",
        headers={
            "Host": "ko.example.org",
            "X-Forwarded-Proto": "https",
        },
    )
    assert res.status_code == 200
    body = res.get_json()
    assert body["issuer"] == "https://ko.example.org"
    assert body["token_endpoint"] == "https://ko.example.org/mcp/oauth/token"

    # Invalid X-Forwarded-Proto (e.g. javascript) is ignored and falls back to request.scheme
    res_invalid = client.get(
        "/.well-known/oauth-authorization-server",
        headers={
            "Host": "ko.example.org",
            "X-Forwarded-Proto": "javascript",
        },
    )
    assert res_invalid.status_code == 200
    assert res_invalid.get_json()["issuer"] == "http://ko.example.org"


def test_mcp_401_includes_www_authenticate_resource_metadata(client, monkeypatch):
    from app import config

    monkeypatch.setattr(config, "FRONT_URL", "https://kitchenowl.example.org")

    res = client.post("/mcp", json={"jsonrpc": "2.0", "id": 1, "method": "ping"})
    assert res.status_code == 401
    www_auth = res.headers.get("WWW-Authenticate", "")
    assert (
        'Bearer resource_metadata="https://kitchenowl.example.org/.well-known/oauth-protected-resource/mcp"'
        in www_auth
    )


def test_mcp_and_oauth_routes_blocked_when_mcp_disabled(client, monkeypatch):
    monkeypatch.setenv("KITCHENOWL_MCP_ENABLED", "false")
    for method, path in (
        ("get", "/.well-known/oauth-protected-resource"),
        ("get", "/.well-known/oauth-protected-resource/mcp"),
        ("get", "/.well-known/oauth-authorization-server"),
        ("post", "/mcp"),
    ):
        assert getattr(client, method)(path).status_code == 404
    health = client.get("/api/health/8M4F88S8ooi4sMbLBfkkV7ctWwgibW6V").get_json()
    assert "mcp_enabled" not in health


def test_health_exposes_mcp_enabled_when_enabled(client, monkeypatch):
    monkeypatch.setenv("KITCHENOWL_MCP_ENABLED", "true")
    health = client.get("/api/health/8M4F88S8ooi4sMbLBfkkV7ctWwgibW6V").get_json()
    assert health.get("mcp_enabled") is True


def test_warn_if_mcp_oauth_not_https(monkeypatch, caplog):
    import logging

    from app import config
    from app.controller.mcp_oauth_controller import warn_if_mcp_oauth_not_https

    monkeypatch.setenv("KITCHENOWL_MCP_ENABLED", "true")
    monkeypatch.setattr(config, "FRONT_URL", "http://kitchenowl.example.org")
    with caplog.at_level(logging.WARNING):
        warn_if_mcp_oauth_not_https()
    assert any("HTTPS" in r.message for r in caplog.records)

    caplog.clear()
    monkeypatch.setattr(config, "FRONT_URL", "https://kitchenowl.example.org")
    with caplog.at_level(logging.WARNING):
        warn_if_mcp_oauth_not_https()
    assert not caplog.records

    caplog.clear()
    monkeypatch.setattr(config, "FRONT_URL", "http://localhost:8080")
    with caplog.at_level(logging.WARNING):
        warn_if_mcp_oauth_not_https()
    assert not caplog.records

    caplog.clear()
    monkeypatch.setattr(config, "FRONT_URL", "http://[::1]:8080")
    with caplog.at_level(logging.WARNING):
        warn_if_mcp_oauth_not_https()
    assert not caplog.records


def test_dynamic_client_registration_success_and_validation(client):
    res = client.post(
        "/mcp/oauth/register",
        json={
            "client_name": "Claude Desktop",
            "redirect_uris": [
                "http://127.0.0.1:54321/callback",
                "https://claude.ai/api/mcp/auth_callback",
            ],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none",
        },
    )
    assert res.status_code == 201
    body = res.get_json()
    assert body["client_id"]
    assert body["client_name"] == "Claude Desktop"
    assert body["redirect_uris"] == [
        "http://127.0.0.1:54321/callback",
        "https://claude.ai/api/mcp/auth_callback",
    ]
    assert body["grant_types"] == ["authorization_code", "refresh_token"]
    assert body["response_types"] == ["code"]
    assert body["token_endpoint_auth_method"] == "none"
    assert body["scope"] == "mcp"
    assert isinstance(body["client_id_issued_at"], int)

    # Blank client_name defaults to "MCP Client"
    res_default = client.post(
        "/mcp/oauth/register",
        json={
            "client_name": "   ",
            "redirect_uris": ["http://localhost:8080/cb"],
        },
    )
    assert res_default.status_code == 201
    assert res_default.get_json()["client_name"] == "MCP Client"

    # Invalid redirect_uris: non-loopback HTTP, malformed IPv6, empty list
    for bad_payload in (
        {"redirect_uris": ["http://evil.example.com/cb"]},
        {"redirect_uris": ["http://[::1/cb"]},
        {"redirect_uris": []},
        {
            "redirect_uris": ["http://127.0.0.1:54321/callback"],
            "token_endpoint_auth_method": "client_secret_basic",
        },
    ):
        bad_res = client.post("/mcp/oauth/register", json=bad_payload)
        assert bad_res.status_code == 400
        bad_body = bad_res.get_json()
        assert bad_body["error"] == "invalid_client_metadata"


def test_authorize_api_validates_and_approves_or_denies(user_client, monkeypatch):
    from urllib.parse import parse_qs, urlsplit

    from app import config

    monkeypatch.setattr(config, "FRONT_URL", "https://kitchenowl.example.org")

    redirect_uri = "http://127.0.0.1:54321/callback?existing=1"
    reg = user_client.post(
        "/mcp/oauth/register",
        json={
            "client_name": "Claude Desktop",
            "redirect_uris": [redirect_uri],
        },
    )
    assert reg.status_code == 201
    client_id = reg.get_json()["client_id"]
    code_challenge = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
    valid_params = {
        "response_type": "code",
        "client_id": client_id,
        "redirect_uri": redirect_uri,
        "code_challenge": code_challenge,
        "code_challenge_method": "S256",
        "state": "xyz-state-123",
        "scope": "mcp",
        "resource": "https://kitchenowl.example.org/mcp",
    }

    # Unauthenticated GET / POST must return 401
    auth_header = user_client.environ_base.pop("HTTP_AUTHORIZATION")
    try:
        assert (
            user_client.get(
                "/api/mcp/oauth/authorize", query_string=valid_params
            ).status_code
            == 401
        )
        assert (
            user_client.post(
                "/api/mcp/oauth/authorize", json={**valid_params, "approve": True}
            ).status_code
            == 401
        )
    finally:
        user_client.environ_base["HTTP_AUTHORIZATION"] = auth_header

    # Rejects code_challenge_method="plain", mismatched redirect_uri, mismatched resource
    for overrides in (
        {"code_challenge_method": "plain"},
        {"redirect_uri": "http://127.0.0.1:9999/other"},
        {"resource": "https://other.example.org/mcp"},
    ):
        bad_get = user_client.get(
            "/api/mcp/oauth/authorize", query_string={**valid_params, **overrides}
        )
        assert bad_get.status_code == 400
        assert "error" in bad_get.get_json()

        bad_post = user_client.post(
            "/api/mcp/oauth/authorize",
            json={**valid_params, **overrides, "approve": True},
        )
        assert bad_post.status_code == 400
        assert "error" in bad_post.get_json()

    # Valid GET returns 200 with client metadata
    get_res = user_client.get("/api/mcp/oauth/authorize", query_string=valid_params)
    assert get_res.status_code == 200
    get_body = get_res.get_json()
    assert get_body["client_id"] == client_id
    assert get_body["client_name"] == "Claude Desktop"
    assert get_body["redirect_uri"] == redirect_uri
    assert get_body["scope"] == "mcp"
    assert get_body["state"] == "xyz-state-123"
    assert get_body["resource"] == "https://kitchenowl.example.org/mcp"

    # POST with approve=False returns access_denied and preserves existing query params + state
    deny_res = user_client.post(
        "/api/mcp/oauth/authorize", json={**valid_params, "approve": False}
    )
    assert deny_res.status_code == 200
    deny_url = deny_res.get_json()["redirect_uri"]
    deny_parts = urlsplit(deny_url)
    deny_qs = parse_qs(deny_parts.query)
    assert deny_qs["existing"] == ["1"]
    assert deny_qs["error"] == ["access_denied"]
    assert deny_qs["state"] == ["xyz-state-123"]
    assert "code" not in deny_qs

    # POST with approve=True issues code and preserves existing query params + state
    approve_res = user_client.post(
        "/api/mcp/oauth/authorize", json={**valid_params, "approve": True}
    )
    assert approve_res.status_code == 200
    approve_url = approve_res.get_json()["redirect_uri"]
    approve_parts = urlsplit(approve_url)
    approve_qs = parse_qs(approve_parts.query)
    assert approve_qs["existing"] == ["1"]
    assert approve_qs["state"] == ["xyz-state-123"]
    assert "code" in approve_qs
    raw_code = approve_qs["code"][0]
    assert OAuthAuthorizationCode.find_by_raw_code(raw_code) is not None


def test_register_and_authorize_blocked_when_mcp_disabled(client, monkeypatch):
    monkeypatch.setenv("KITCHENOWL_MCP_ENABLED", "false")
    assert (
        client.post(
            "/mcp/oauth/register",
            json={"redirect_uris": ["http://localhost:8080/cb"]},
        ).status_code
        == 404
    )
    assert client.get("/api/mcp/oauth/authorize").status_code == 404


def test_full_oauth_pkce_flow_refresh_and_revoke(
    user_client_with_household, monkeypatch
):
    import base64
    import hashlib
    from urllib.parse import parse_qs, urlsplit

    from app import config

    monkeypatch.setattr(config, "FRONT_URL", "https://kitchenowl.example.org")

    code_verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
    code_challenge = (
        base64.urlsafe_b64encode(
            hashlib.sha256(code_verifier.encode("ascii")).digest()
        )
        .rstrip(b"=")
        .decode("ascii")
    )
    redirect_uri = "http://127.0.0.1:54321/callback"

    # 1. Dynamic Client Registration
    reg = user_client_with_household.post(
        "/mcp/oauth/register",
        json={
            "client_name": "Claude Desktop",
            "redirect_uris": [redirect_uri],
        },
    )
    assert reg.status_code == 201
    client_id = reg.get_json()["client_id"]

    # 2. Authorize & Approve
    approve_res = user_client_with_household.post(
        "/api/mcp/oauth/authorize",
        json={
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_challenge": code_challenge,
            "code_challenge_method": "S256",
            "state": "state-abc",
            "scope": "mcp",
            "resource": "https://kitchenowl.example.org/mcp",
            "approve": True,
        },
    )
    assert approve_res.status_code == 200
    redirect_target = approve_res.get_json()["redirect_uri"]
    code = parse_qs(urlsplit(redirect_target).query)["code"][0]

    # 3. Wrong PKCE verifier fails
    bad_pkce = user_client_with_household.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_verifier": "wrong-verifier-that-is-at-least-43-characters-long",
            "resource": "https://kitchenowl.example.org/mcp",
        },
    )
    assert bad_pkce.status_code == 400
    assert bad_pkce.get_json()["error"] == "invalid_grant"
    assert bad_pkce.headers.get("Cache-Control") == "no-store"
    assert bad_pkce.headers.get("Pragma") == "no-cache"

    # 4. Valid PKCE exchange returns Bearer tokens
    token_res = user_client_with_household.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_verifier": code_verifier,
            "resource": "https://kitchenowl.example.org/mcp",
        },
    )
    assert token_res.status_code == 200
    assert token_res.headers.get("Cache-Control") == "no-store"
    assert token_res.headers.get("Pragma") == "no-cache"
    token_body = token_res.get_json()
    assert token_body["token_type"] == "Bearer"
    assert token_body["expires_in"] == 900
    assert token_body["scope"] == "mcp"
    access_token = token_body["access_token"]
    refresh_token = token_body["refresh_token"]
    assert access_token
    assert refresh_token

    # 5. OAuth access token calls /mcp list_households
    rpc_payload = {
        "jsonrpc": "2.0",
        "id": 1,
        "method": "tools/call",
        "params": {"name": "list_households", "arguments": {}},
    }
    mcp_res = user_client_with_household.post(
        "/mcp",
        json=rpc_payload,
        headers={"Authorization": f"Bearer {access_token}"},
    )
    assert mcp_res.status_code == 200
    mcp_body = mcp_res.get_json()
    assert "result" in mcp_body
    assert mcp_body["result"].get("isError") is not True

    # 6. Refresh token rotation succeeds and returns new tokens
    refresh_res = user_client_with_household.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "refresh_token",
            "refresh_token": refresh_token,
            "client_id": client_id,
            "resource": "https://kitchenowl.example.org/mcp",
        },
    )
    assert refresh_res.status_code == 200
    assert refresh_res.headers.get("Cache-Control") == "no-store"
    assert refresh_res.headers.get("Pragma") == "no-cache"
    refresh_body = refresh_res.get_json()
    assert refresh_body["token_type"] == "Bearer"
    assert refresh_body["expires_in"] == 900
    assert refresh_body["scope"] == "mcp"
    rotated_access = refresh_body["access_token"]
    rotated_refresh = refresh_body["refresh_token"]
    assert rotated_access != access_token
    assert rotated_refresh != refresh_token

    # Rotated access token works on /mcp
    mcp_res_2 = user_client_with_household.post(
        "/mcp",
        json=rpc_payload,
        headers={"Authorization": f"Bearer {rotated_access}"},
    )
    assert mcp_res_2.status_code == 200

    # 7. Replaying authorization code returns 400 invalid_grant AND revokes the token family
    replay_res = user_client_with_household.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_verifier": code_verifier,
            "resource": "https://kitchenowl.example.org/mcp",
        },
    )
    assert replay_res.status_code == 400
    assert replay_res.get_json()["error"] == "invalid_grant"
    assert replay_res.headers.get("Cache-Control") == "no-store"

    # Rotated access token is now revoked and returns 401
    mcp_res_revoked = user_client_with_household.post(
        "/mcp",
        json=rpc_payload,
        headers={"Authorization": f"Bearer {rotated_access}"},
    )
    assert mcp_res_revoked.status_code == 401


def test_refresh_token_errors_return_oauth_invalid_grant(user_client):
    from flask_jwt_extended import create_refresh_token

    from app.models import Token

    user = User.find_by_username("testuser")
    assert user is not None

    # Access token passed as refresh_token -> 400 invalid_grant
    _, refresh_model = Token.create_refresh_token(user, device="MCP: Test")
    access_token, _ = Token.create_access_token(user, refresh_model)
    res_access = user_client.post(
        "/mcp/oauth/token",
        data={"grant_type": "refresh_token", "refresh_token": access_token},
    )
    assert res_access.status_code == 400
    assert res_access.get_json()["error"] == "invalid_grant"
    assert res_access.headers.get("Cache-Control") == "no-store"

    # Unknown / garbage refresh_token -> 400 invalid_grant
    res_unknown = user_client.post(
        "/mcp/oauth/token",
        data={"grant_type": "refresh_token", "refresh_token": "not-a-valid-jwt"},
    )
    assert res_unknown.status_code == 400
    assert res_unknown.get_json()["error"] == "invalid_grant"

    # Expired refresh_token -> 400 invalid_grant
    expired_refresh = create_refresh_token(
        identity=user, expires_delta=timedelta(seconds=-1)
    )
    res_expired = user_client.post(
        "/mcp/oauth/token",
        data={"grant_type": "refresh_token", "refresh_token": expired_refresh},
    )
    assert res_expired.status_code == 400
    assert res_expired.get_json()["error"] == "invalid_grant"

    # Unsupported grant_type -> 400 unsupported_grant_type
    res_unsupported = user_client.post(
        "/mcp/oauth/token",
        data={"grant_type": "client_credentials"},
    )
    assert res_unsupported.status_code == 400
    assert res_unsupported.get_json()["error"] == "unsupported_grant_type"


def test_revoke_endpoint_invalidates_token_and_is_idempotent(
    user_client_with_household,
):
    from app.models import Token

    user = User.find_by_username("testuser")
    assert user is not None
    llt_raw, _ = Token.create_longlived_token(user, "Test MCP LLT")

    rpc_payload = {
        "jsonrpc": "2.0",
        "id": 1,
        "method": "tools/call",
        "params": {"name": "list_households", "arguments": {}},
    }

    # LLT works on /mcp
    res_ok = user_client_with_household.post(
        "/mcp",
        json=rpc_payload,
        headers={"Authorization": f"Bearer {llt_raw}"},
    )
    assert res_ok.status_code == 200

    # Revoking LLT returns 200
    res_revoke = user_client_with_household.post(
        "/mcp/oauth/revoke",
        data={"token": llt_raw},
    )
    assert res_revoke.status_code == 200

    # Subsequent /mcp call returns 401
    res_after = user_client_with_household.post(
        "/mcp",
        json=rpc_payload,
        headers={"Authorization": f"Bearer {llt_raw}"},
    )
    assert res_after.status_code == 401

    # Revoking unknown string returns 200 (RFC 7009 idempotency)
    res_unknown = user_client_with_household.post(
        "/mcp/oauth/revoke",
        data={"token": "completely-unknown-token"},
    )
    assert res_unknown.status_code == 200


def test_token_and_revoke_blocked_when_mcp_disabled(client, monkeypatch):
    monkeypatch.setenv("KITCHENOWL_MCP_ENABLED", "false")
    assert (
        client.post(
            "/mcp/oauth/token", data={"grant_type": "authorization_code"}
        ).status_code
        == 404
    )
    assert (
        client.post("/mcp/oauth/revoke", data={"token": "abc"}).status_code == 404
    )


def test_token_atomic_claim_race_revokes_token_family(
    user_client_with_household, monkeypatch
):
    import base64
    import hashlib

    from app.controller import mcp_oauth_controller
    from app.models import Token

    user = User.find_by_username("testuser")
    assert user is not None
    client_model = OAuthClient.create_client(
        client_name="Race Client",
        redirect_uris=["http://127.0.0.1:54321/callback"],
    )
    code_verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
    code_challenge = (
        base64.urlsafe_b64encode(
            hashlib.sha256(code_verifier.encode("ascii")).digest()
        )
        .rstrip(b"=")
        .decode("ascii")
    )
    raw_code, code_model = OAuthAuthorizationCode.issue(
        client=client_model,
        user=user,
        redirect_uri="http://127.0.0.1:54321/callback",
        code_challenge=code_challenge,
    )

    # Simulate another worker winning the race right before atomic claim
    _, winning_refresh = Token.create_refresh_token(user, device="MCP: Race Client")
    winning_access, _ = Token.create_access_token(user, winning_refresh)

    real_verify = mcp_oauth_controller.verify_pkce_s256

    def verify_and_simulate_race(verifier: str, challenge: str) -> bool:
        ok = real_verify(verifier, challenge)
        if ok:
            code_model.used_at = datetime.now(UTC)
            code_model.issued_refresh_token_id = winning_refresh.id
            code_model.save()
        return ok

    monkeypatch.setattr(
        mcp_oauth_controller, "verify_pkce_s256", verify_and_simulate_race
    )

    res = user_client_with_household.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": raw_code,
            "client_id": client_model.client_id,
            "redirect_uri": "http://127.0.0.1:54321/callback",
            "code_verifier": code_verifier,
        },
    )
    assert res.status_code == 400
    assert res.get_json()["error"] == "invalid_grant"

    # The winning token family must be revoked when the race is detected
    mcp_res = user_client_with_household.post(
        "/mcp",
        json={"jsonrpc": "2.0", "id": 1, "method": "ping"},
        headers={"Authorization": f"Bearer {winning_access}"},
    )
    assert mcp_res.status_code == 401





def test_authorization_server_metadata_mcp_subpath(client, monkeypatch):
    from app import config

    monkeypatch.setattr(config, "FRONT_URL", "https://kitchenowl.example.org")
    res = client.get("/.well-known/oauth-authorization-server/mcp")
    assert res.status_code == 200
    body = res.get_json()
    assert body["issuer"] == "https://kitchenowl.example.org"
    assert body["token_endpoint"] == "https://kitchenowl.example.org/mcp/oauth/token"

    monkeypatch.setenv("KITCHENOWL_MCP_ENABLED", "false")
    assert client.get("/.well-known/oauth-authorization-server/mcp").status_code == 404


def test_oauth_tokens_are_restricted_to_mcp_routes(
    user_client_with_household, username, password, monkeypatch
):
    import base64
    import hashlib
    from urllib.parse import parse_qs, urlparse

    from app import config

    monkeypatch.setattr(config, "FRONT_URL", "https://kitchenowl.example.org")

    verifier = "scope-restriction-pkce-verifier-0123456789abcdef"
    challenge = (
        base64.urlsafe_b64encode(hashlib.sha256(verifier.encode("ascii")).digest())
        .rstrip(b"=")
        .decode("ascii")
    )

    reg = user_client_with_household.post(
        "/mcp/oauth/register",
        json={
            "client_name": "Scope Test Client",
            "redirect_uris": ["http://127.0.0.1:9876/cb"],
        },
    ).get_json()

    approve = user_client_with_household.post(
        "/api/mcp/oauth/authorize",
        json={
            "response_type": "code",
            "client_id": reg["client_id"],
            "redirect_uri": "http://127.0.0.1:9876/cb",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "approve": True,
        },
    ).get_json()
    code = parse_qs(urlparse(approve["redirect_uri"]).query)["code"][0]

    tokens = user_client_with_household.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "client_id": reg["client_id"],
            "redirect_uri": "http://127.0.0.1:9876/cb",
            "code_verifier": verifier,
        },
    ).get_json()

    # OAuth access token works on /mcp
    ok_mcp = user_client_with_household.post(
        "/mcp",
        headers={"Authorization": f"Bearer {tokens['access_token']}"},
        json={"jsonrpc": "2.0", "id": 1, "method": "ping"},
    )
    assert ok_mcp.status_code == 200

    # OAuth access token is blocked on native REST / auth routes
    for method, path, body in (
        ("post", "/api/auth/llt", {"name": "Escalated Token"}),
        ("get", "/api/user", None),
        ("get", "/api/household", None),
        ("get", "/api/mcp/oauth/authorize", None),
    ):
        res = getattr(user_client_with_household, method)(
            path,
            headers={"Authorization": f"Bearer {tokens['access_token']}"},
            json=body,
        )
        assert res.status_code == 401

    # OAuth refresh token is blocked on native /api/auth/refresh
    native_ref = user_client_with_household.get(
        "/api/auth/refresh",
        headers={"Authorization": f"Bearer {tokens['refresh_token']}"},
    )
    assert native_ref.status_code == 401

    # OAuth refresh via /mcp/oauth/token succeeds and preserves restriction
    rotated = user_client_with_household.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "refresh_token",
            "refresh_token": tokens["refresh_token"],
            "client_id": reg["client_id"],
        },
    ).get_json()
    assert (
        user_client_with_household.post(
            "/api/auth/llt",
            headers={"Authorization": f"Bearer {rotated['access_token']}"},
            json={"name": "Still Blocked"},
        ).status_code
        == 401
    )
    assert (
        user_client_with_household.post(
            "/mcp",
            headers={"Authorization": f"Bearer {rotated['access_token']}"},
            json={"jsonrpc": "2.0", "id": 2, "method": "ping"},
        ).status_code
        == 200
    )

    # Regular web/app refresh token cannot be used at /mcp/oauth/token
    login = user_client_with_household.post(
        "/api/auth", json={"username": username, "password": password}
    ).get_json()
    bad_ref = user_client_with_household.post(
        "/mcp/oauth/token",
        data={"grant_type": "refresh_token", "refresh_token": login["refresh_token"]},
    )
    assert bad_ref.status_code == 400
    assert bad_ref.get_json()["error"] == "invalid_grant"


VERIFIER = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
CHALLENGE = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"


def _connect(client, registered_uri, redirect_uri=None):
    redirect_uri = redirect_uri or registered_uri
    client_id = client.post(
        "/mcp/oauth/register",
        json={"client_name": "Test", "redirect_uris": [registered_uri]},
    ).get_json()["client_id"]
    approved = client.post(
        "/api/mcp/oauth/authorize",
        json={
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_challenge": CHALLENGE,
            "code_challenge_method": "S256",
            "approve": True,
        },
    )
    assert approved.status_code == 200
    code = approved.get_json()["redirect_uri"].split("code=")[1]
    tokens = client.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_verifier": VERIFIER,
        },
    )
    assert tokens.status_code == 200
    return client_id, tokens.get_json()


def _refresh(client, refresh_token, client_id=None):
    data = {"grant_type": "refresh_token", "refresh_token": refresh_token}
    if client_id is not None:
        data["client_id"] = client_id
    return client.post("/mcp/oauth/token", data=data)


@pytest.mark.parametrize(
    "registered,requested,expected",
    [
        ("http://localhost:3118/callback", "http://localhost:45999/callback", True),
        ("http://127.0.0.1/callback", "http://127.0.0.1:45999/callback", True),
        ("http://[::1]:3118/callback", "http://[::1]:45999/callback", True),
        ("http://localhost:3118/callback", "http://127.0.0.1:3118/callback", False),
        ("http://localhost:3118/callback", "http://localhost:3118/other", False),
        ("http://localhost:3118/callback", "http://localhost:3118/callback?a=b", False),
        ("http://localhost:3118/callback", "http://localhost:99999/callback", False),
        ("http://localhost:3118/callback", "http://x@localhost:3118/callback", False),
        ("http://localhost:3118/callback", "http://localhost:1@evil.com/callback", False),
        ("http://localhost:3118/callback", "https://localhost:3118/callback", False),
        ("https://claude.ai/callback", "https://claude.ai:8443/callback", False),
    ],
)
def test_redirect_uri_ignores_port_only_for_loopback(
    client, registered, requested, expected
):
    oauth_client = OAuthClient.create_client("Test", [registered])
    assert oauth_client.has_redirect_uri(registered)
    assert oauth_client.has_redirect_uri(requested) is expected


def test_loopback_flow_with_different_port(user_client):
    _connect(
        user_client, "http://localhost:3118/callback", "http://localhost:45999/callback"
    )


def test_refresh_token_is_bound_to_client(user_client):
    client_id, tokens = _connect(user_client, "https://claude.ai/callback")
    other_id, _ = _connect(user_client, "https://other.example/callback")

    missing = _refresh(user_client, tokens["refresh_token"])
    assert missing.status_code == 400
    assert missing.get_json()["error"] == "invalid_request"

    wrong = _refresh(user_client, tokens["refresh_token"], other_id)
    assert wrong.status_code == 400
    assert wrong.get_json()["error"] == "invalid_grant"

    # The failed attempts do not affect the rightful client, also after rotation
    rotated = _refresh(user_client, tokens["refresh_token"], client_id)
    assert rotated.status_code == 200
    rotated_token = rotated.get_json()["refresh_token"]
    assert _refresh(user_client, rotated_token, other_id).status_code == 400
    assert _refresh(user_client, rotated_token, client_id).status_code == 200


def test_refresh_token_retry_allowed_but_reuse_revokes_family(user_client):
    client_id, tokens = _connect(user_client, "https://claude.ai/callback")
    first = tokens["refresh_token"]

    # The response got lost: retrying is fine while the new token is unused
    assert _refresh(user_client, first, client_id).status_code == 200
    second = _refresh(user_client, first, client_id).get_json()["refresh_token"]

    # Once the new token was used, even just to refresh, the old one is dead
    third = _refresh(user_client, second, client_id).get_json()["refresh_token"]
    reuse = _refresh(user_client, first, client_id)
    assert reuse.status_code == 400
    assert reuse.get_json()["error"] == "invalid_grant"
    assert _refresh(user_client, third, client_id).status_code == 400


def test_invalid_token_returns_401_on_mcp_only(client):
    headers = {"Authorization": "Bearer not-a-valid-jwt"}
    res = client.post("/mcp", json={}, headers=headers)
    assert res.status_code == 401
    assert "resource_metadata=" in res.headers["WWW-Authenticate"]
    assert client.get("/api/user", headers=headers).status_code == 422


def test_half_hourly_deletes_only_stale_unauthorized_clients(user_client):
    authorized_id, _ = _connect(user_client, "https://claude.ai/callback")
    stale = OAuthClient.create_client("Stale", ["https://a.example/cb"])
    # Clients keep their client_id, so a login abandoned days ago must still work
    recent = OAuthClient.create_client("Recent", ["https://b.example/cb"])
    stale_id, recent_id = stale.client_id, recent.client_id

    authorized = OAuthClient.find_by_client_id(authorized_id)
    assert authorized is not None
    for oauth_client, age in ((authorized, 31), (stale, 31), (recent, 29)):
        oauth_client.created_at = datetime.now(UTC) - timedelta(days=age)
        oauth_client.save()

    halfHourly()

    assert OAuthClient.find_by_client_id(stale_id) is None
    assert OAuthClient.find_by_client_id(recent_id) is not None
    assert OAuthClient.find_by_client_id(authorized_id) is not None


def test_delete_unauthorized_with_client_loaded_in_session(client):
    stale = OAuthClient.create_client("Stale", ["https://a.example/cb"])
    client_id = stale.client_id
    stale.created_at = datetime.now(UTC) - timedelta(days=31)
    stale.save()
    db.session.refresh(stale)

    OAuthClient.delete_unauthorized()

    assert OAuthClient.find_by_client_id(client_id) is None


def _authorize(client, client_id, redirect_uri, approve):
    return client.post(
        "/api/mcp/oauth/authorize",
        json={
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_challenge": CHALLENGE,
            "code_challenge_method": "S256",
            "approve": approve,
        },
    )


def test_approving_client_deleted_after_validation(user_client, monkeypatch):
    from app.controller import mcp_oauth_controller

    redirect_uri = "https://claude.ai/callback"
    client_id = OAuthClient.create_client("Test", [redirect_uri]).client_id
    real_validate = mcp_oauth_controller._validate_authorize_params

    def validate_then_delete(params):
        result = real_validate(params)
        with db.engine.begin() as connection:
            connection.execute(
                db.delete(OAuthClient).where(OAuthClient.client_id == client_id)
            )
        return result

    monkeypatch.setattr(
        mcp_oauth_controller, "_validate_authorize_params", validate_then_delete
    )

    res = _authorize(user_client, client_id, redirect_uri, approve=True)
    assert res.status_code == 400
    assert res.get_json()["error"] == "invalid_client"
    assert OAuthAuthorizationCode.query.count() == 0


def test_only_approval_marks_client_as_authorized(user_client):
    redirect_uri = "https://claude.ai/callback"
    client_id = OAuthClient.create_client("Test", [redirect_uri]).client_id

    assert _authorize(user_client, client_id, redirect_uri, False).status_code == 200
    assert OAuthClient.find_by_client_id(client_id).authorized_at is None

    assert _authorize(user_client, client_id, redirect_uri, True).status_code == 200
    assert OAuthClient.find_by_client_id(client_id).authorized_at is not None


def test_refresh_token_reuse_detected_after_access_token_purge(user_client):
    client_id, tokens = _connect(user_client, "https://claude.ai/callback")
    first = tokens["refresh_token"]
    rotated = _refresh(user_client, first, client_id).get_json()

    ping = user_client.post(
        "/mcp",
        json={"jsonrpc": "2.0", "id": 1, "method": "ping"},
        headers={"Authorization": f"Bearer {rotated['access_token']}"},
    )
    assert ping.status_code == 200

    for access_token in Token.query.filter(Token.type == "access").all():
        access_token.created_at = datetime.now(UTC) - timedelta(days=1)
        access_token.save()
    Token.delete_expired_access()
    assert Token.query.filter(Token.type == "access").count() == 0

    assert _refresh(user_client, first, client_id).status_code == 400
    assert (
        _refresh(user_client, rotated["refresh_token"], client_id).status_code == 400
    )


@pytest.mark.parametrize("is_oauth", [True, False])
def test_concurrent_refreshes_leave_one_valid_refresh_token(
    user_client, username, password, monkeypatch, is_oauth
):
    if is_oauth:
        client_id, tokens = _connect(user_client, "https://claude.ai/callback")
    else:
        tokens = user_client.post(
            "/api/auth", json={"username": username, "password": password}
        ).get_json()
    db.session.rollback()

    first_checked, second_done = Event(), Event()
    real_check = Token.has_created_refresh_token

    def check_then_wait(self):
        result = real_check(self)
        if not first_checked.is_set():
            first_checked.set()
            # Times out if the second request has to wait for the first one
            second_done.wait(1)
        return result

    monkeypatch.setattr(Token, "has_created_refresh_token", check_then_wait)

    def refresh():
        if is_oauth:
            return _refresh(app.test_client(), tokens["refresh_token"], client_id)
        return app.test_client().get(
            "/api/auth/refresh",
            headers={"Authorization": f"Bearer {tokens['refresh_token']}"},
        )

    with ThreadPoolExecutor(2) as pool:
        first = pool.submit(refresh)
        assert first_checked.wait(5)
        second = pool.submit(refresh)
        second.add_done_callback(lambda _: second_done.set())

    assert first.result().status_code == 200
    assert second.result().status_code == 200
    assert (
        Token.query.filter(
            Token.type == "refresh", Token.refresh_token_id.is_not(None)
        ).count()
        == 1
    )


@pytest.mark.parametrize(
    "change",
    [
        db.update(Token).where(Token.type == "refresh").values(type="revoked_refresh"),
        db.delete(Token),
    ],
    ids=["revoked", "deleted"],
)
def test_refresh_token_invalidated_during_refresh(user_client, monkeypatch, change):
    client_id, tokens = _connect(user_client, "https://claude.ai/callback")
    real_create = Token.create_refresh_token

    def invalidate_then_create(*args, **kwargs):
        with db.engine.begin() as connection:
            connection.execute(change)
        return real_create(*args, **kwargs)

    monkeypatch.setattr(
        Token, "create_refresh_token", staticmethod(invalidate_then_create)
    )

    res = _refresh(user_client, tokens["refresh_token"], client_id)
    assert res.status_code == 400
    assert res.get_json()["error"] == "invalid_grant"
    assert Token.query.filter(Token.type == "refresh").count() == 0


def test_refresh_token_without_client_id_claim_is_rejected(user_client):
    client_id, _ = _connect(user_client, "https://claude.ai/callback")
    user = User.find_by_username("testuser")
    legacy_token, _ = Token.create_refresh_token(
        user,
        device="MCP: Legacy",
        additional_claims={"scope": "mcp", "mcp_oauth": True},
    )

    res = _refresh(user_client, legacy_token, client_id)
    assert res.status_code == 400
    assert res.get_json()["error"] == "invalid_grant"


def test_token_exchange_requires_authorized_loopback_port(user_client):
    registered = "http://localhost:3118/callback"
    client_id = OAuthClient.create_client("Test", [registered]).client_id
    approved = _authorize(
        user_client, client_id, "http://localhost:45999/callback", approve=True
    )
    code = approved.get_json()["redirect_uri"].split("code=")[1]

    res = user_client.post(
        "/mcp/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "client_id": client_id,
            "redirect_uri": registered,
            "code_verifier": VERIFIER,
        },
    )
    assert res.status_code == 400
    assert res.get_json()["error"] == "invalid_grant"


def test_mcp_returns_401_for_refresh_token_and_malformed_header(user_client):
    _, tokens = _connect(user_client, "https://claude.ai/callback")
    for authorization in (f"Bearer {tokens['refresh_token']}", "Bearer", "Bearer a b"):
        res = user_client.post(
            "/mcp", json={}, headers={"Authorization": authorization}
        )
        assert res.status_code == 401
        assert "resource_metadata=" in res.headers["WWW-Authenticate"]
