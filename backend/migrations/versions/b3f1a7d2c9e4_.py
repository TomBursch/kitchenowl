"""add shoppinglist ordering

Revision ID: b3f1a7d2c9e4
Revises: 9be931bd22d6
Create Date: 2026-12-18 12:00:00.000000

"""
from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision = 'b3f1a7d2c9e4'
down_revision = '9be931bd22d6'
branch_labels = None
depends_on = None


def upgrade():
    # Existing lists all get 0, so they keep their current (id) order
    with op.batch_alter_table('shoppinglist', schema=None) as batch_op:
        batch_op.add_column(sa.Column('ordering', sa.Integer(), nullable=False, server_default='0'))


def downgrade():
    with op.batch_alter_table('shoppinglist', schema=None) as batch_op:
        batch_op.drop_column('ordering')
