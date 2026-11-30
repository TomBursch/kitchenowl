"""Add reusable household item icons."""

from alembic import op
import sqlalchemy as sa

revision = "d4a1b39f268e"
down_revision = "9be931bd22d6"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "item_icon",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column(
            "household_id", sa.Integer(), sa.ForeignKey("household.id"), nullable=False
        ),
        sa.Column("name", sa.String(128), nullable=False),
        sa.Column(
            "filename",
            sa.String(),
            sa.ForeignKey("file.filename"),
            nullable=False,
            unique=True,
        ),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("household_id", "name"),
    )
    with op.batch_alter_table("item") as batch_op:
        batch_op.add_column(sa.Column("custom_icon_id", sa.Integer(), nullable=True))
        batch_op.create_foreign_key(
            "fk_item_custom_icon_id_item_icon", "item_icon", ["custom_icon_id"], ["id"]
        )


def downgrade():
    with op.batch_alter_table("item") as batch_op:
        batch_op.drop_constraint("fk_item_custom_icon_id_item_icon", type_="foreignkey")
        batch_op.drop_column("custom_icon_id")
    op.drop_table("item_icon")
