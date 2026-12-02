from datetime import UTC, datetime, timedelta
from unittest.mock import patch

import pytest

from app.jobs.jobs import halfHourly
from app.models import OAuthAuthorizationCode, OAuthClient, User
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

