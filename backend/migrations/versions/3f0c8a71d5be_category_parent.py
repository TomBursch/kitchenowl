"""add category parent

Revision ID: 3f0c8a71d5be
Revises: 9be931bd22d6
Create Date: 2026-12-31 11:00:00.000000

"""
from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision = '3f0c8a71d5be'
down_revision = '9be931bd22d6'
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table('category', schema=None) as batch_op:
        batch_op.add_column(sa.Column('parent_id', sa.Integer(), nullable=True))
        batch_op.create_index(batch_op.f('ix_category_parent_id'), ['parent_id'], unique=False)
        batch_op.create_foreign_key(batch_op.f('fk_category_parent_id_category'), 'category', ['parent_id'], ['id'])

    # Categories used to start with the same ordering, give each its own position
    category = sa.table(
        'category',
        sa.column('id', sa.Integer),
        sa.column('name', sa.String),
        sa.column('ordering', sa.Integer),
        sa.column('household_id', sa.Integer),
    )
    connection = op.get_bind()
    positions = {}
    for row in connection.execute(
        sa.select(category.c.id, category.c.household_id, category.c.ordering)
        .order_by(category.c.household_id, category.c.ordering, category.c.name)
    ).all():
        position = positions.get(row.household_id, 0)
        positions[row.household_id] = position + 1
        if row.ordering != position:
            connection.execute(
                category.update().where(category.c.id == row.id).values(ordering=position)
            )


def downgrade():
    with op.batch_alter_table('category', schema=None) as batch_op:
        batch_op.drop_constraint(batch_op.f('fk_category_parent_id_category'), type_='foreignkey')
        batch_op.drop_index(batch_op.f('ix_category_parent_id'))
        batch_op.drop_column('parent_id')
