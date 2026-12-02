from __future__ import annotations

import json
from datetime import datetime
from typing import Self, TYPE_CHECKING

from sqlalchemy.orm import Mapped

from app import db

Model = db.Model
if TYPE_CHECKING:
    from app.helpers.db_model_base import DbModelBase

    Model = DbModelBase


class OAuthClient(Model):
    __tablename__ = "oauth_client"

    id: Mapped[int] = db.Column(db.Integer, primary_key=True)
    client_id: Mapped[str] = db.Column(db.String(64), nullable=False, unique=True, index=True)
    client_secret_hash: Mapped[str | None] = db.Column(db.String(128), nullable=True)
    client_name: Mapped[str] = db.Column(db.String(128), nullable=False)
    redirect_uris: Mapped[str] = db.Column(db.Text, nullable=False)
    token_endpoint_auth_method: Mapped[str] = db.Column(db.String(32), nullable=False)

    @classmethod
    def find_by_client_id(cls, client_id: str) -> Self | None:
        return cls.query.filter(cls.client_id == client_id).first()

    def redirect_uri_list(self) -> list[str]:
        parsed = json.loads(self.redirect_uris)
        if not isinstance(parsed, list):
            return []
        return [str(uri) for uri in parsed]


class OAuthAuthorizationCode(Model):
    __tablename__ = "oauth_authorization_code"

    id: Mapped[int] = db.Column(db.Integer, primary_key=True)
    code_hash: Mapped[str] = db.Column(db.String(64), nullable=False, unique=True, index=True)
    client_id: Mapped[str] = db.Column(db.String(64), nullable=False, index=True)
    user_id: Mapped[int] = db.Column(
        db.Integer,
        db.ForeignKey("user.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    redirect_uri: Mapped[str] = db.Column(db.String(512), nullable=False)
    code_challenge: Mapped[str] = db.Column(db.String(128), nullable=False)
    scope: Mapped[str] = db.Column(db.String(64), nullable=False)
    resource: Mapped[str | None] = db.Column(db.String(512), nullable=True)
    expires_at: Mapped[datetime] = db.Column(db.DateTime, nullable=False)
    used_at: Mapped[datetime | None] = db.Column(db.DateTime, nullable=True)

    @classmethod
    def find_by_code_hash(cls, code_hash: str) -> Self | None:
        return cls.query.filter(cls.code_hash == code_hash).first()
