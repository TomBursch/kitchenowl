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
