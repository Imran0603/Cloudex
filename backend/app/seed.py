"""Idempotent database bootstrap for BYTEX Core Server."""

from datetime import datetime, timedelta, timezone
import json
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import settings
from app.models import (
    AiModel,
    Client,
    Engagement,
    Role,
    Runner,
    Scope,
    SystemSetting,
    Team,
    TeamMember,
    Tool,
    ToolAdapterRecord,
    ToolVersion,
    User,
    UserRole,
)
from app.security import encrypt_secret, hash_password, record_audit_event
from toolhub.compatibility.host_probe import detect_host_environment
from toolhub.registry.catalog import ADAPTER_MAP, load_all_manifests

ROLE_DEFINITIONS = [
    ("OWNER", "Complete administrative control over BYTEX.", ["*"]),
    ("TEAM_ADMIN", "Manage assigned projects and permitted team operations.", ["projects:manage", "jobs:run", "findings:write"]),
    ("RESEARCHER", "Run approved assessments and use assigned tools.", ["jobs:run", "findings:write", "tools:read"]),
    ("AUDITOR", "Read-only access to assigned records.", ["findings:read", "reports:read", "audit:read"]),
]


def seed_initial_state(db: Session) -> None:
    role_map: dict[str, Role] = {}
    for name, desc, perms in ROLE_DEFINITIONS:
        existing = db.scalar(select(Role).where(Role.name == name))
        if existing is None:
            existing = Role(name=name, description=desc, permissions_json=json.dumps(perms))
            db.add(existing)
            db.flush()
        role_map[name] = existing

    owner = db.scalar(select(User).where(User.is_owner.is_(True)))
    if owner is None:
        owner = User(
            email=settings.owner_email,
            full_name="BYTEX Primary Owner",
            password_hash=hash_password(settings.owner_password),
            is_owner=True,
            is_active=True,
            mfa_enabled=True,
            mfa_secret_encrypted=encrypt_secret(settings.owner_mfa_secret),
        )
        db.add(owner)
        db.flush()
        db.add(UserRole(user_id=owner.id, role_id=role_map["OWNER"].id, assigned_by=owner.id))
        record_audit_event(
            db,
            action="OWNER_BOOTSTRAP",
            resource_type="user",
            resource_id=str(owner.id),
            actor_user_id=owner.id,
            actor_email=owner.email,
            details={"message": "Initialized primary Owner account."},
        )

    team = db.scalar(select(Team).where(Team.name == "BYTEX Core Research Unit"))
    if team is None:
        team = Team(
            name="BYTEX Core Research Unit",
            description="Primary private security research team controlled by Owner.",
            owner_id=owner.id,
        )
        db.add(team)
        db.flush()
        db.add(
            TeamMember(
                team_id=team.id,
                user_id=owner.id,
                role_name="OWNER",
                invitation_status="ACTIVE",
                invited_by=owner.id,
            )
        )

    emergency_setting = db.scalar(
        select(SystemSetting).where(SystemSetting.setting_key == "emergency_stop_active")
    )
    if emergency_setting is None:
        db.add(
            SystemSetting(
                setting_key="emergency_stop_active",
                setting_value="false",
                updated_by=owner.id,
            )
        )

    host_env = detect_host_environment()
    runner_name = f"local-{host_env['os_name'].lower()}-{host_env['architecture']}"
    runner = db.scalar(select(Runner).where(Runner.runner_name == runner_name))
    if runner is None:
        runner = Runner(
            runner_name=runner_name,
            runner_type=host_env["architecture"].upper(),
            architecture=host_env["architecture"],
            isolation_mode="process-workspace-sandbox" if not host_env["docker_installed"] else "docker-container",
            status="ONLINE",
            cpu_cores=4,
            memory_mb=16384,
        )
        db.add(runner)
        db.flush()

    for manifest in load_all_manifests():
        tool_row = db.scalar(select(Tool).where(Tool.tool_id == manifest["tool_id"]))
        if tool_row is None:
            tool_row = Tool(
                tool_id=manifest["tool_id"],
                name=manifest["name"],
                description=manifest["description"],
                category=manifest["category"],
                upstream_repository=manifest["upstream_repository"],
                license=manifest["license"],
                current_version=manifest["version"],
                architecture_json=json.dumps(manifest["architecture"]),
                runtime=manifest["runtime"],
                installation_status=manifest["installation_status"],
                verification_status=manifest["verification_status"],
                manifest_json=json.dumps(manifest),
            )
            db.add(tool_row)
            db.flush()
            db.add(
                ToolVersion(
                    tool_pk=tool_row.id,
                    version=manifest["version"],
                    image_digest=manifest["image_digest"],
                    is_pinned=True,
                )
            )
            if manifest["tool_id"] in ADAPTER_MAP:
                adapter_cls = ADAPTER_MAP[manifest["tool_id"]]
                db.add(
                    ToolAdapterRecord(
                        tool_pk=tool_row.id,
                        adapter_class=adapter_cls.__name__,
                        entrypoint_module=adapter_cls.__module__,
                        health_status="Healthy",
                    )
                )
        else:
            tool_row.installation_status = manifest["installation_status"]
            tool_row.verification_status = manifest["verification_status"]
            tool_row.manifest_json = json.dumps(manifest)

    default_client = db.scalar(select(Client).where(Client.name == "BYTEX Internal Verification Lab"))
    if default_client is None:
        default_client = Client(
            name="BYTEX Internal Verification Lab",
            industry="Cybersecurity Research",
            contact_name="BYTEX Lab Operations",
            contact_email="lab-ops@bytex.local",
            emergency_contact="+60-3-5555-0199",
            notes="Authorized internal verification client for local loopback and baseline testing.",
            created_by=owner.id,
        )
        db.add(default_client)
        db.flush()

        now = datetime.now(timezone.utc)
        eng = Engagement(
            client_id=default_client.id,
            owner_id=owner.id,
            name="Internal Workstation Baseline Verification",
            status="ACTIVE",
            start_date=now - timedelta(days=1),
            expiry_date=now + timedelta(days=90),
            approved_assets_json=json.dumps(["127.0.0.1", "localhost", "example.com"]),
            excluded_assets_json=json.dumps(["169.254.169.254", "internal-restricted.local"]),
            approved_methods_json=json.dumps(["http_security_headers", "dns_inventory", "tcp_service_probe"]),
            rate_limit_rps=10,
            emergency_contact="+60-3-5555-0199",
            assigned_researchers_json=json.dumps([owner.email]),
        )
        db.add(eng)
        db.flush()

        for scope_type, ident, notes in [
            ("ip", "127.0.0.1", "Authorized local loopback interface"),
            ("domain", "localhost", "Authorized local workstation hostname"),
            ("domain", "example.com", "IANA RFC 2606 reserved documentation domain"),
        ]:
            db.add(
                Scope(
                    engagement_id=eng.id,
                    scope_type=scope_type,
                    asset_identifier=ident,
                    is_excluded=False,
                    is_active=True,
                    notes=notes,
                    created_by=owner.id,
                )
            )

    local_model = db.scalar(select(AiModel).where(AiModel.model_id == "llama3.1:8b-instruct-q4_K_M"))
    if local_model is None:
        db.add(
            AiModel(
                model_id="llama3.1:8b-instruct-q4_K_M",
                provider="ollama-local",
                quantization="Q4_K_M",
                estimated_ram_mb=5200,
                is_local=True,
                availability_status="OFFLINE",
            )
        )

    db.commit()
