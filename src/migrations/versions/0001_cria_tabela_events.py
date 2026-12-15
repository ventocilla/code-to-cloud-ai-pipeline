"""cria tabela events

Revision ID: 0001
Revises:
"""
import sqlalchemy as sa
from alembic import op

revision = "0001"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "events",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("title", sa.String()),
        sa.Column("description", sa.Text()),
        sa.Column("date", sa.DateTime()),
        sa.Column("location", sa.String()),
        sa.Column("edit_token", sa.String()),
    )
    op.create_index("ix_events_id", "events", ["id"])
    op.create_index("ix_events_title", "events", ["title"])
    op.create_index("ix_events_edit_token", "events", ["edit_token"], unique=True)


def downgrade() -> None:
    op.drop_table("events")
