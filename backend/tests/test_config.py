import pytest

from app import app, config
from app.config import is_allowed_socketio_origin

FRONT_URL_ORIGIN = "https://kitchenowl.example.com"
LAN_ORIGIN = "http://192.168.1.10:8099"


def socketioEnviron(host, scheme="http", forwardedProto=None, forwardedHost=None):
    environ = {"HTTP_HOST": host, "wsgi.url_scheme": scheme}
    if forwardedProto:
        environ["HTTP_X_FORWARDED_PROTO"] = forwardedProto
    if forwardedHost:
        environ["HTTP_X_FORWARDED_HOST"] = forwardedHost
    return environ


@pytest.mark.parametrize(
    "origin,environ,allowed",
    [
        # Same origin reached through different URLs (LAN IP, public domain,
        # port) is always allowed, also when FRONT_URL is set.
        (LAN_ORIGIN, socketioEnviron("192.168.1.10:8099"), True),
        (
            LAN_ORIGIN,
            socketioEnviron("192.168.1.10:8099", forwardedProto="http"),
            True,
        ),
        (
            "https://app.example.com",
            socketioEnviron(
                "kitchenowl-backend:5000",
                forwardedProto="https",
                forwardedHost="app.example.com",
            ),
            True,
        ),
        # The FRONT_URL origin is allowed even when it is a different origin
        # than the one the backend is reached on.
        (FRONT_URL_ORIGIN, socketioEnviron("192.168.1.10:8099"), True),
        # Any other cross origin is rejected.
        ("https://evil.example.com", socketioEnviron("192.168.1.10:8099"), False),
        (
            "https://evil.example.com",
            socketioEnviron("kitchenowl-backend:5000", forwardedProto="https"),
            False,
        ),
        (None, socketioEnviron("192.168.1.10:8099"), False),
        (LAN_ORIGIN, {}, False),
    ],
)
def testIsAllowedSocketioOrigin(monkeypatch, origin, environ, allowed):
    monkeypatch.setattr(config, "FRONT_URL", FRONT_URL_ORIGIN)
    assert is_allowed_socketio_origin(origin, environ) == allowed


def testIsAllowedSocketioOriginWithoutFrontUrl(monkeypatch):
    monkeypatch.setattr(config, "FRONT_URL", None)
    assert is_allowed_socketio_origin(LAN_ORIGIN, socketioEnviron("192.168.1.10:8099"))
    assert not is_allowed_socketio_origin(
        "https://evil.example.com", socketioEnviron("192.168.1.10:8099")
    )


def testIsAllowedSocketioOriginFrontUrlTrailingSlash(monkeypatch):
    monkeypatch.setattr(config, "FRONT_URL", FRONT_URL_ORIGIN + "/")
    assert is_allowed_socketio_origin(
        FRONT_URL_ORIGIN, socketioEnviron("192.168.1.10:8099")
    )


@pytest.fixture
def client():
    app.config["TESTING"] = True
    return app.test_client()


def testSocketioPollingSameOriginWithFrontUrl(client, monkeypatch):
    monkeypatch.setattr(config, "FRONT_URL", FRONT_URL_ORIGIN)
    response = client.get(
        "/socket.io/?EIO=4&transport=polling",
        base_url=LAN_ORIGIN,
        headers={"Origin": LAN_ORIGIN},
    )
    assert response.status_code == 200


def testSocketioPollingFrontUrlOrigin(client, monkeypatch):
    monkeypatch.setattr(config, "FRONT_URL", FRONT_URL_ORIGIN)
    response = client.get(
        "/socket.io/?EIO=4&transport=polling",
        base_url="http://kitchenowl-backend:5000",
        headers={"Origin": FRONT_URL_ORIGIN},
    )
    assert response.status_code == 200


def testSocketioPollingForeignOriginRejected(client, monkeypatch):
    monkeypatch.setattr(config, "FRONT_URL", FRONT_URL_ORIGIN)
    response = client.get(
        "/socket.io/?EIO=4&transport=polling",
        base_url=LAN_ORIGIN,
        headers={"Origin": "https://evil.example.com"},
    )
    assert response.status_code == 400


def testSocketioPollingWithoutOrigin(client, monkeypatch):
    monkeypatch.setattr(config, "FRONT_URL", FRONT_URL_ORIGIN)
    response = client.get(
        "/socket.io/?EIO=4&transport=polling",
        base_url=LAN_ORIGIN,
    )
    assert response.status_code == 200


def test_oidc_client_registration_survives_failed_discovery(monkeypatch):
    monkeypatch.setattr(config, "oidc_clients", {})
    monkeypatch.setattr(config, "oidc_issuers", {})
    calls = []

    def failingProviderConfig(self, issuer):
        calls.append(issuer)
        raise OSError("Could not find a suitable TLS CA certificate bundle")

    monkeypatch.setattr(config.Client, "provider_config", failingProviderConfig)

    config.register_oidc_client(
        "custom", "https://idp.example.com", "client-id", "client-secret"
    )

    assert "custom" in config.oidc_clients
    assert calls == ["https://idp.example.com"]
    # Discovery is retried on use and the provider stays unusable while it fails
    assert config.get_oidc_client("custom") is None
    assert calls == ["https://idp.example.com", "https://idp.example.com"]

    def workingProviderConfig(self, issuer):
        calls.append(issuer)
        self.provider_info = {"issuer": issuer}

    monkeypatch.setattr(config.Client, "provider_config", workingProviderConfig)

    client = config.get_oidc_client("custom")
    assert client is config.oidc_clients["custom"]
    assert client.client_id == "client-id"
    # Once loaded, the configuration is not fetched again
    assert config.get_oidc_client("custom") is client
    assert len(calls) == 3


def test_get_oidc_client_unknown_provider():
    assert config.get_oidc_client("does-not-exist") is None
