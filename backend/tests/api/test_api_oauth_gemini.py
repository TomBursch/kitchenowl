import base64
import hashlib
import re
import secrets
from urllib.parse import parse_qs, urlparse


def _pkce() -> tuple[str, str]:
    verifier = secrets.token_urlsafe(32)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode("ascii")).digest())
    return verifier, challenge.rstrip(b"=").decode("ascii")


def _txn(html: str) -> str:
    match = re.search(r'name="txn" value="([^"]+)"', html)
    assert match is not None
    return match.group(1)


def test_mcp_unauthorized_advertises_oauth(client):
    response = client.post("/mcp", json={"jsonrpc": "2.0", "id": 1, "method": "initialize"})
    assert response.status_code == 401
    header = response.headers["WWW-Authenticate"]
    assert 'resource_metadata="http://localhost/.well-known/oauth-protected-resource/mcp"' in header


def test_oauth_discovery_documents(client):
    resource = client.get("/.well-known/oauth-protected-resource/mcp")
    assert resource.status_code == 200
    assert resource.get_json()["resource"] == "http://localhost/mcp"
    assert resource.get_json()["authorization_servers"] == ["http://localhost"]

    metadata = client.get("/.well-known/oauth-authorization-server")
    body = metadata.get_json()
    assert body["authorization_endpoint"] == "http://localhost/oauth/authorize"
    assert body["registration_endpoint"] == "http://localhost/oauth/register"
    assert "S256" in body["code_challenge_methods_supported"]
    assert "code" in body["response_types_supported"]


def test_dynamic_registration_rejects_lookalike_localhost(client):
    for redirect_uri in (
        "http://localhost.evil.example/callback",
        "http://127.0.0.1.evil.example/callback",
    ):
        response = client.post(
            "/oauth/register",
            json={"client_name": "Lookalike", "redirect_uris": [redirect_uri]},
        )
        assert response.status_code == 400
        assert response.get_json()["error"] == "invalid_redirect_uri"


def test_dynamic_registration_rejects_unlisted_redirect(client):
    response = client.post(
        "/oauth/register",
        json={
            "client_name": "Elsewhere",
            "redirect_uris": ["https://evil.example/callback"],
        },
    )
    assert response.status_code == 400
    assert response.get_json()["error"] == "invalid_redirect_uri"


def test_gemini_can_authorize_and_update_the_shopping_list(
    user_client_with_household, username, password
):
    onboarded_client = user_client_with_household
    registered = onboarded_client.post(
        "/oauth/register",
        json={
            "client_name": "Gemini",
            "redirect_uris": ["http://127.0.0.1/callback"],
            "token_endpoint_auth_method": "none",
        },
    )
    assert registered.status_code == 201
    client_id = registered.get_json()["client_id"]
    verifier, challenge = _pkce()
    state = "gemini-state"

    authorize = onboarded_client.get(
        "/oauth/authorize",
        query_string={
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": "http://127.0.0.1/callback",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "state": state,
            "scope": "mcp",
            "resource": "http://localhost/mcp",
        },
    )
    assert authorize.status_code == 200
    login = onboarded_client.post(
        "/oauth/login",
        data={
            "txn": _txn(authorize.get_data(as_text=True)),
            "username": username,
            "password": password,
        },
    )
    assert login.status_code == 200
    consent = onboarded_client.post(
        "/oauth/consent",
        data={"txn": _txn(login.get_data(as_text=True)), "decision": "approve"},
    )
    assert consent.status_code == 302
    location = urlparse(consent.headers["Location"])
    query = parse_qs(location.query)
    assert query["state"] == [state]
    assert location.hostname == "127.0.0.1"

    token = onboarded_client.post(
        "/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": query["code"][0],
            "redirect_uri": "http://127.0.0.1/callback",
            "client_id": client_id,
            "code_verifier": verifier,
            "resource": "http://localhost/mcp",
        },
    )
    assert token.status_code == 200, token.get_data(as_text=True)
    access_token = token.get_json()["access_token"]
    refresh_token = token.get_json()["refresh_token"]

    onboarded_client.environ_base["HTTP_AUTHORIZATION"] = f"Bearer {access_token}"
    listed = onboarded_client.post(
        "/mcp",
        json={"jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": {}},
    )
    tools = {tool["name"]: tool for tool in listed.get_json()["result"]["tools"]}
    assert tools["update_shopping_list"]["annotations"]["readOnlyHint"] is False
    assert tools["update_shopping_list"]["annotations"]["destructiveHint"] is True
    assert tools["update_recipe"]["annotations"]["destructiveHint"] is True
    assert tools["add_recipe_item"]["annotations"]["destructiveHint"] is True
    assert tools["read_shopping_list"]["annotations"]["readOnlyHint"] is True
    assert "groceries" in tools["update_shopping_list"]["description"]

    updated = onboarded_client.post(
        "/mcp",
        json={
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/call",
            "params": {
                "name": "update_shopping_list",
                "arguments": {"add": ["milk", "eggs"]},
            },
        },
    )
    assert updated.status_code == 200, updated.get_data(as_text=True)
    payload = updated.get_json()["result"]["structuredContent"]
    names = {item["name"].lower() for item in payload["items"]}
    assert names == {"milk", "eggs"}

    denied = onboarded_client.get("/api/user")
    assert denied.status_code == 401
    previous_authorization = onboarded_client.environ_base["HTTP_AUTHORIZATION"]
    onboarded_client.environ_base["HTTP_AUTHORIZATION"] = f"Bearer {refresh_token}"
    native_refresh = onboarded_client.get("/api/auth/refresh")
    assert native_refresh.status_code == 401
    onboarded_client.environ_base["HTTP_AUTHORIZATION"] = previous_authorization

    refreshed = onboarded_client.post(
        "/oauth/token",
        data={
            "grant_type": "refresh_token",
            "refresh_token": refresh_token,
            "client_id": client_id,
        },
    )
    assert refreshed.status_code == 200
    assert refreshed.get_json()["access_token"] != access_token
    assert refreshed.get_json()["refresh_token"] == refresh_token

    revoked = onboarded_client.post(
        "/oauth/revoke",
        data={"token": refresh_token, "client_id": client_id},
    )
    assert revoked.status_code == 200
    reused = onboarded_client.post(
        "/oauth/token",
        data={
            "grant_type": "refresh_token",
            "refresh_token": refresh_token,
            "client_id": client_id,
        },
    )
    assert reused.status_code == 400


def test_authorization_code_rejects_bad_pkce(onboarded_client, admin_username, admin_password):
    registered = onboarded_client.post(
        "/oauth/register",
        json={
            "client_name": "Gemini",
            "redirect_uris": ["https://oauth-redirect.googleusercontent.com/r/kitchenowl"],
        },
    )
    client_id = registered.get_json()["client_id"]
    _, challenge = _pkce()
    authorize = onboarded_client.get(
        "/oauth/authorize",
        query_string={
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": "https://oauth-redirect.googleusercontent.com/r/kitchenowl",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "state": "state",
        },
    )
    login = onboarded_client.post(
        "/oauth/login",
        data={
            "txn": _txn(authorize.get_data(as_text=True)),
            "username": admin_username,
            "password": admin_password,
        },
    )
    consent = onboarded_client.post(
        "/oauth/consent",
        data={"txn": _txn(login.get_data(as_text=True)), "decision": "approve"},
    )
    code = parse_qs(urlparse(consent.headers["Location"]).query)["code"][0]
    rejected = onboarded_client.post(
        "/oauth/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": "https://oauth-redirect.googleusercontent.com/r/kitchenowl",
            "client_id": client_id,
            "code_verifier": "a" * 43,
        },
    )
    assert rejected.status_code == 400
    assert rejected.get_json()["error"] == "invalid_grant"
