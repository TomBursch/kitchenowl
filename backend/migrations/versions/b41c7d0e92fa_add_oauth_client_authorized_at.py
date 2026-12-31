"""add oauth_client authorized_at

Revision ID: b41c7d0e92fa
Revises: 7316e01e5128
Create Date: 2026-12-31 12:00:00.000000

"""
from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision = 'b41c7d0e92fa'
down_revision = '7316e01e5128'
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table('oauth_client', schema=None) as batch_op:
        batch_op.add_column(sa.Column('authorized_at', sa.DateTime(), nullable=True))

    # It is unknown which existing clients were approved, so keep all of them
    op.execute('UPDATE oauth_client SET authorized_at = created_at')


def downgrade():
    with op.batch_alter_table('oauth_client', schema=None) as batch_op:
        batch_op.drop_column('authorized_at')
