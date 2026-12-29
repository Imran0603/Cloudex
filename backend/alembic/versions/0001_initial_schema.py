"""Initial 26-table schema with PostgreSQL Row-Level Security and immutable audit logs.

Revision ID: 0001_initial_schema
Revises: None
Create Date: 2026-11-18
"""

from alembic import op
from app.database import Base
import app.models  # noqa: F401

revision = "0001_initial_schema"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    Base.metadata.create_all(bind=bind)

    if bind.dialect.name == "postgresql":
        # Enable PostgreSQL Row-Level Security on tenant and operational tables.
        for table_name in (
            "clients",
            "engagements",
            "scopes",
            "jobs",
            "findings",
            "artifacts",
            "notifications",
            "audit_logs",
            "devices",
        ):
            op.execute(f"ALTER TABLE {table_name} ENABLE ROW LEVEL SECURITY;")

        # Enforce append-only immutability on audit_logs at the database trigger layer.
        op.execute(
            """
            CREATE OR REPLACE FUNCTION forbid_audit_log_mutation()
            RETURNS trigger AS $$
            BEGIN
                RAISE EXCEPTION 'audit_logs table is append-only; UPDATE and DELETE are prohibited';
            END;
            $$ LANGUAGE plpgsql;

            DROP TRIGGER IF EXISTS trg_audit_logs_immutable ON audit_logs;
            CREATE TRIGGER trg_audit_logs_immutable
            BEFORE UPDATE OR DELETE ON audit_logs
            FOR EACH ROW EXECUTE FUNCTION forbid_audit_log_mutation();
            """
        )


def downgrade() -> None:
    bind = op.get_bind()
    Base.metadata.drop_all(bind=bind)
