from __future__ import annotations

import hashlib
import json
import re
import secrets
from datetime import UTC, datetime, timedelta
from typing import TYPE_CHECKING, Self, cast
from urllib.parse import urlparse

from sqlalchemy.orm import Mapped

from app import db

Model = db.Model
if TYPE_CHECKING:
    from app.helpers.db_model_base import DbModelBase
    from app.models import User

    Model = DbModelBase

OAUTH_CODE_EXPIRES = timedelta(minutes=5)
# Clients store their client_id and may not register again once it is gone, so an
# abandoned login must stay retryable for a while.
OAUTH_UNAUTHORIZED_CLIENT_EXPIRES = timedelta(days=30)

_DISALLOWED_REDIRECT_SCHEMES = frozenset({"javascript", "data", "vbscript", "file"})
_LOOPBACK_HOSTS = frozenset({"localhost", "127.0.0.1", "::1"})
_CUSTOM_SCHEME_RE = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*$")


def hash_oauth_code(raw_code: str) -> str:
    return hashlib.sha256(raw_code.encode("utf-8")).hexdigest()


def is_valid_redirect_uri(uri: str) -> bool:
    if not uri or len(uri) > 512:
        return False
    if "#" in uri or any(c.isspace() or ord(c) < 32 for c in uri):
        return False
    try:
        parsed = urlparse(uri)
        hostname = parsed.hostname
    except ValueError:
        return False
    if not parsed.scheme or parsed.fragment:
        return False
    scheme = parsed.scheme.lower()
    if scheme in _DISALLOWED_REDIRECT_SCHEMES:
        return False
    if scheme == "https":
        return bool(hostname)
    if scheme == "http":
        return hostname in _LOOPBACK_HOSTS
    return bool(_CUSTOM_SCHEME_RE.match(scheme))


def _is_same_loopback_uri(registered: str, requested: str) -> bool:
    """Compares loopback redirect URIs ignoring the port (RFC 8252, section 7.3)."""
    if not is_valid_redirect_uri(registered) or not is_valid_redirect_uri(requested):
        return False
    a, b = urlparse(registered), urlparse(requested)
    try:
        _ = b.port  # raises ValueError if the port is malformed
    except ValueError:
        return False
    return (
        a.scheme.lower() == b.scheme.lower() == "http"
        and "@" not in a.netloc + b.netloc
        and a.hostname == b.hostname
        and (a.path, a.params, a.query) == (b.path, b.params, b.query)
    )


class OAuthClient(Model):
    __tablename__ = "oauth_client"

    client_id: Mapped[str] = db.Column(db.String(64), primary_key=True)
    client_name: Mapped[str] = db.Column(db.String(128), nullable=False)
    redirect_uris: Mapped[str] = db.Column(db.Text, nullable=False)
    grant_types: Mapped[str] = db.Column(db.Text, nullable=False)
    response_types: Mapped[str] = db.Column(db.Text, nullable=False)
    token_endpoint_auth_method: Mapped[str] = db.Column(
        db.String(32), nullable=False, default="none"
    )
    scope: Mapped[str] = db.Column(db.String(256), nullable=False, default="mcp")
    # Set once a user approves the client. Registration is unauthenticated, so
    # clients that never get this far are removed by delete_unauthorized.
    authorized_at: Mapped[datetime | None] = db.Column(db.DateTime, nullable=True)

    def get_redirect_uris(self) -> list[str]:
        raw: object = json.loads(self.redirect_uris)
        if not isinstance(raw, list):
            return []
        return [u for u in cast(list[object], raw) if isinstance(u, str)]

    def has_redirect_uri(self, uri: str) -> bool:
        return any(
            uri == registered or _is_same_loopback_uri(registered, uri)
            for registered in self.get_redirect_uris()
        )

    @classmethod
    def find_by_client_id(cls, client_id: str) -> Self | None:
        return cls.query.filter(cls.client_id == client_id).first()

    @classmethod
    def create_client(
        cls,
        client_name: str,
        redirect_uris: list[str],
        scope: str = "mcp",
        token_endpoint_auth_method: str = "none",
    ) -> Self:
        model = cls()
        model.client_id = secrets.token_urlsafe(24)
        model.client_name = client_name
        model.redirect_uris = json.dumps(redirect_uris)
        model.grant_types = json.dumps(["authorization_code", "refresh_token"])
        model.response_types = json.dumps(["code"])
        model.token_endpoint_auth_method = token_endpoint_auth_method
        model.scope = scope
        model.save()
        return model

    @classmethod
    def delete_unauthorized(cls) -> None:
        filter_before = datetime.now(UTC) - OAUTH_UNAUTHORIZED_CLIENT_EXPIRES
        db.session.query(cls).filter(
            cls.authorized_at.is_(None), cls.created_at <= filter_before
        ).delete(synchronize_session=False)
        db.session.commit()


class OAuthAuthorizationCode(Model):
    __tablename__ = "oauth_authorization_code"

    code_hash: Mapped[str] = db.Column(db.String(64), primary_key=True)
    client_id: Mapped[str] = db.Column(
        db.String(64),
        db.ForeignKey("oauth_client.client_id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    user_id: Mapped[int] = db.Column(
        db.Integer,
        db.ForeignKey("user.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    redirect_uri: Mapped[str] = db.Column(db.String(512), nullable=False)
    code_challenge: Mapped[str] = db.Column(db.String(128), nullable=False)
    code_challenge_method: Mapped[str] = db.Column(
        db.String(16), nullable=False, default="S256"
    )
    scope: Mapped[str] = db.Column(db.String(256), nullable=False, default="mcp")
    resource: Mapped[str | None] = db.Column(db.String(512), nullable=True)
    expires_at: Mapped[datetime] = db.Column(db.DateTime, nullable=False)
    used_at: Mapped[datetime | None] = db.Column(db.DateTime, nullable=True)
    issued_refresh_token_id: Mapped[int | None] = db.Column(
        db.Integer,
        db.ForeignKey("token.id", ondelete="SET NULL"),
        nullable=True,
    )

    client: Mapped[OAuthClient] = cast(
        "Mapped[OAuthClient]",
        db.relationship("OAuthClient"),
    )
    user: Mapped[User] = cast(
        "Mapped[User]",
        db.relationship("User"),
    )

    @classmethod
    def issue(
        cls,
        client: OAuthClient,
        user: User,
        redirect_uri: str,
        code_challenge: str,
        scope: str = "mcp",
        resource: str | None = None,
    ) -> tuple[str, Self]:
        raw_code = secrets.token_urlsafe(32)
        model = cls()
        model.code_hash = hash_oauth_code(raw_code)
        model.client_id = client.client_id
        model.user_id = user.id
        model.redirect_uri = redirect_uri
        model.code_challenge = code_challenge
        model.code_challenge_method = "S256"
        model.scope = scope
        model.resource = resource
        model.expires_at = datetime.now(UTC) + OAUTH_CODE_EXPIRES
        model.save()
        return raw_code, model

    @classmethod
    def find_by_raw_code(cls, raw_code: str) -> Self | None:
        return cls.query.filter(cls.code_hash == hash_oauth_code(raw_code)).first()

    @classmethod
    def delete_expired(cls) -> None:
        db.session.query(cls).filter(cls.expires_at <= datetime.now(UTC)).delete()
        db.session.commit()
