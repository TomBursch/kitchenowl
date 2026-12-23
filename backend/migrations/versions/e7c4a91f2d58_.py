"""add shoppinglist is_default

Revision ID: e7c4a91f2d58
Revises: b3f1a7d2c9e4
Create Date: 2026-12-18 18:00:00.000000

"""
from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision = 'e7c4a91f2d58'
down_revision = 'b3f1a7d2c9e4'
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table('shoppinglist', schema=None) as batch_op:
        batch_op.add_column(sa.Column('is_default', sa.Boolean(), nullable=False, server_default=sa.false()))

    # The lowest id list of every household was the implicit default so far
    shoppinglist = sa.table(
        'shoppinglist',
        sa.column('id', sa.Integer),
        sa.column('household_id', sa.Integer),
        sa.column('is_default', sa.Boolean),
    )
    lowest_ids = sa.select(sa.func.min(shoppinglist.c.id)).group_by(shoppinglist.c.household_id)
    op.execute(
        shoppinglist.update()
        .where(shoppinglist.c.id.in_(lowest_ids))
        .values(is_default=True)
    )


def downgrade():
    with op.batch_alter_table('shoppinglist', schema=None) as batch_op:
        batch_op.drop_column('is_default')
