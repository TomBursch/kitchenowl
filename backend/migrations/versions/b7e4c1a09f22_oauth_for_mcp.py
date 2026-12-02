"""oauth clients and authorization codes for MCP

Revision ID: b7e4c1a09f22
Revises: 9be931bd22d6
Create Date: 2026-12-02 11:40:00.000000

"""
from alembic import op
import sqlalchemy as sa


revision = "b7e4c1a09f22"
down_revision = "9be931bd22d6"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "oauth_client",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("client_id", sa.String(length=64), nullable=False),
        sa.Column("client_secret_hash", sa.String(length=128), nullable=True),
        sa.Column("client_name", sa.String(length=128), nullable=False),
        sa.Column("redirect_uris", sa.Text(), nullable=False),
        sa.Column("token_endpoint_auth_method", sa.String(length=32), nullable=False),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), nullable=False),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_oauth_client")),
        sa.UniqueConstraint("client_id", name=op.f("uq_oauth_client_client_id")),
    )
    op.create_index(op.f("ix_oauth_client_client_id"), "oauth_client", ["client_id"], unique=False)
    op.create_table(
        "oauth_authorization_code",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("code_hash", sa.String(length=64), nullable=False),
        sa.Column("client_id", sa.String(length=64), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("redirect_uri", sa.String(length=512), nullable=False),
        sa.Column("code_challenge", sa.String(length=128), nullable=False),
        sa.Column("scope", sa.String(length=64), nullable=False),
        sa.Column("resource", sa.String(length=512), nullable=True),
        sa.Column("expires_at", sa.DateTime(), nullable=False),
        sa.Column("used_at", sa.DateTime(), nullable=True),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), nullable=False),
        sa.ForeignKeyConstraint(
            ["user_id"],
            ["user.id"],
            name=op.f("fk_oauth_authorization_code_user_id_user"),
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_oauth_authorization_code")),
        sa.UniqueConstraint("code_hash", name=op.f("uq_oauth_authorization_code_code_hash")),
    )
    op.create_index(
        op.f("ix_oauth_authorization_code_client_id"),
        "oauth_authorization_code",
        ["client_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_oauth_authorization_code_code_hash"),
        "oauth_authorization_code",
        ["code_hash"],
        unique=False,
    )
    op.create_index(
        op.f("ix_oauth_authorization_code_user_id"),
        "oauth_authorization_code",
        ["user_id"],
        unique=False,
    )


def downgrade():
    op.drop_index(op.f("ix_oauth_authorization_code_user_id"), table_name="oauth_authorization_code")
    op.drop_index(op.f("ix_oauth_authorization_code_code_hash"), table_name="oauth_authorization_code")
    op.drop_index(op.f("ix_oauth_authorization_code_client_id"), table_name="oauth_authorization_code")
    op.drop_table("oauth_authorization_code")
    op.drop_index(op.f("ix_oauth_client_client_id"), table_name="oauth_client")
    op.drop_table("oauth_client")
