"""BYTEX CyberDeck X Core Server FastAPI entrypoint."""

from contextlib import asynccontextmanager
import csv
from datetime import datetime, timedelta, timezone
import hashlib
import io
import json
from pathlib import Path
import sys
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from fastapi import Depends, FastAPI, HTTPException, Query, Request, WebSocket, WebSocketDisconnect, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse, PlainTextResponse, Response
import httpx
import psutil
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import settings
from app.database import Base, SessionLocal, engine, get_db
from app.models import (
    AiModel,
    AiSession,
    Approval,
    Artifact,
    AuditLog,
    Client,
    Device,
    DeviceSession,
    Engagement,
    Finding,
    Job,
    JobEvent,
    MobilePermission,
    Notification,
    Role,
    Runner,
    Scope,
    SystemSetting,
    Team,
    TeamMember,
    Tool,
    ToolVersion,
    User,
    UserRole,
)
from app.schemas import (
    AiAnalysisRequest,
    AiChatRequest,
    ApprovalDecisionRequest,
    ClientCreateRequest,
    DeviceRegisterRequest,
    EmergencyStopRequest,
    EngagementCreateRequest,
    EvidenceUploadRequest,
    JobCreateRequest,
    LoginRequest,
    MfaVerifyRequest,
    MobileTelemetryPayload,
    RefreshTokenRequest,
    RoleUpdateRequest,
    ScopeCreateRequest,
    TeamInvitationRequest,
)
from app.security import (
    create_jwt_token,
    decode_jwt_token,
    decrypt_secret,
    encrypt_secret,
    generate_totp_code,
    get_current_user,
    get_user_roles,
    hash_password,
    notify_owner,
    record_audit_event,
    require_owner,
    require_roles,
    verify_password,
    verify_totp_code,
)
from app.seed import seed_initial_state
from toolhub.compatibility.host_probe import detect_host_environment
from toolhub.parsers.finding_normalizer import normalize_adapter_findings
from toolhub.policies.scope_policy import ScopeValidationError
from toolhub.registry.catalog import get_adapter_for_tool, get_manifest_by_id, load_all_manifests

ASSESSMENT_PROFILES = [
    {"id": "profile_01", "name": "Website Security Baseline", "tool_id": "http_security_headers", "default_target": "https://example.com"},
    {"id": "profile_02", "name": "Web Application Security Review", "tool_id": "http_security_headers", "default_target": "https://example.com"},
    {"id": "profile_03", "name": "API Security Review", "tool_id": "http_security_headers", "default_target": "https://example.com"},
    {"id": "profile_04", "name": "Network Asset Inventory", "tool_id": "dns_inventory", "default_target": "127.0.0.1"},
    {"id": "profile_05", "name": "Cloud Configuration Assessment", "tool_id": "cloud_container_config_audit", "default_target": "127.0.0.1"},
    {"id": "profile_06", "name": "Source Code Security Review", "tool_id": "source_code_audit", "default_target": "127.0.0.1"},
    {"id": "profile_07", "name": "Container Security Assessment", "tool_id": "cloud_container_config_audit", "default_target": "127.0.0.1"},
    {"id": "profile_08", "name": "Firmware Security Analysis", "tool_id": "firmware_binary_inspector", "default_target": "127.0.0.1"},
    {"id": "profile_09", "name": "Malware Static Analysis", "tool_id": "firmware_binary_inspector", "default_target": "127.0.0.1"},
    {"id": "profile_10", "name": "Digital Forensics Analysis", "tool_id": "forensics_artifact_analyzer", "default_target": "127.0.0.1"},
    {"id": "profile_11", "name": "Security Configuration Audit", "tool_id": "cloud_container_config_audit", "default_target": "127.0.0.1"},
    {"id": "profile_12", "name": "Defensive Detection Validation", "tool_id": "tcp_service_probe", "default_target": "127.0.0.1"},
]


@asynccontextmanager
async def lifespan(_app: FastAPI):
    Base.metadata.create_all(bind=engine)
    with SessionLocal() as db:
        seed_initial_state(db)
    yield


app = FastAPI(
    title="BYTEX CyberDeck X Core API",
    version=settings.app_version,
    description="Owner-controlled cybersecurity research workstation and ToolHub execution engine.",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


def _is_emergency_stop_active(db: Session) -> bool:
    row = db.scalar(select(SystemSetting).where(SystemSetting.setting_key == "emergency_stop_active"))
    return bool(row and row.setting_value.lower() == "true")


def _issue_session_tokens(
    db: Session,
    user: User,
    roles: list[str],
    ip_address: str,
    user_agent: str,
    device_uid: str | None = None,
) -> dict[str, Any]:
    access_token, _, access_exp = create_jwt_token(
        subject=user.id,
        token_type="access",
        roles=roles,
        expires_delta=timedelta(minutes=settings.access_token_expire_minutes),
    )
    refresh_token, refresh_jti, refresh_exp = create_jwt_token(
        subject=user.id,
        token_type="refresh",
        roles=roles,
        expires_delta=timedelta(days=settings.refresh_token_expire_days),
    )
    device_row = None
    if device_uid:
        device_row = db.scalar(select(Device).where(Device.device_uid == device_uid))
        if device_row and device_row.status == "REVOKED":
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="This device has been revoked by the Owner.",
            )
    session_record = DeviceSession(
        user_id=user.id,
        device_id=device_row.id if device_row else None,
        refresh_token_jti=refresh_jti,
        ip_address=ip_address,
        user_agent=user_agent[:500],
        is_revoked=False,
        expires_at=refresh_exp,
    )
    db.add(session_record)
    user.last_login_at = datetime.now(timezone.utc)
    user.failed_login_attempts = 0
    db.flush()
    return {
        "access_token": access_token,
        "refresh_token": refresh_token,
        "token_type": "bearer",
        "expires_at": access_exp.isoformat(),
        "user": {
            "id": user.id,
            "email": user.email,
            "full_name": user.full_name,
            "is_owner": user.is_owner,
            "roles": roles,
        },
    }


@app.get("/", response_class=HTMLResponse)
@app.get("/workstation", response_class=HTMLResponse)
def serve_workstation_ui() -> HTMLResponse:
    index_file = REPO_ROOT / "desktop" / "public" / "index.html"
    if not index_file.exists():
        return HTMLResponse("<h1>BYTEX Workstation UI file not found</h1>", status_code=404)
    return HTMLResponse(index_file.read_text(encoding="utf-8"))


@app.get("/health")
def health_root(db: Session = Depends(get_db)) -> dict[str, Any]:
    return {
        "status": "OPERATIONAL",
        "product": "BYTEX CyberDeck X",
        "version": settings.app_version,
        "emergency_stop_active": _is_emergency_stop_active(db),
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }


@app.get(f"{settings.api_prefix}/assessments/profiles")
def list_assessment_profiles() -> list[dict[str, Any]]:
    return ASSESSMENT_PROFILES


@app.get(f"{settings.api_prefix}/labs/network-interfaces")
def inspect_host_network_interfaces(_current_user: User = Depends(get_current_user)) -> list[dict[str, Any]]:
    addrs = psutil.net_if_addrs()
    stats = psutil.net_if_stats()
    interfaces: list[dict[str, Any]] = []
    for iface_name, addr_list in addrs.items():
        st = stats.get(iface_name)
        ip_records = [
            {"family": str(a.family.name if hasattr(a.family, "name") else a.family), "address": a.address, "netmask": a.netmask}
            for a in addr_list
        ]
        interfaces.append(
            {
                "interface": iface_name,
                "is_up": bool(st.isup) if st else False,
                "speed_mbps": st.speed if st else 0,
                "mtu": st.mtu if st else 0,
                "addresses": ip_records,
            }
        )
    return interfaces


@app.get(f"{settings.api_prefix}/labs/esp32-firmware")
def inspect_esp32_firmware(_current_user: User = Depends(get_current_user)) -> dict[str, Any]:
    fw_path = REPO_ROOT / "firmware" / "esp32_cyberdeck" / "main" / "cyberdeck_main.c"
    if not fw_path.exists():
        raise HTTPException(status_code=404, detail="ESP32 firmware source not found.")
    raw = fw_path.read_bytes()
    return {
        "target_board": "GUITION ESP32-P4 + ESP32-C6 Companion",
        "framework": "ESP-IDF",
        "source_path": "firmware/esp32_cyberdeck/main/cyberdeck_main.c",
        "sha256_digest": hashlib.sha256(raw).hexdigest(),
        "size_bytes": len(raw),
        "modules": [
            "cloud_client",
            "authentication_manager",
            "device_registration",
            "job_monitor",
            "notification_manager",
            "dashboard_interface",
            "display_manager",
            "network_status",
            "firmware_update",
            "secure_transport",
            "c6_transport",
        ],
        "hdmi_note": "Built-in MIPI-DSI panel active; external HDMI output requires physical GUITION board pinout verification.",
    }


@app.get(f"{settings.api_prefix}/system/telemetry")
def get_system_telemetry(db: Session = Depends(get_db)) -> dict[str, Any]:
    vm = psutil.virtual_memory()
    disk = psutil.disk_usage(str(REPO_ROOT))
    net = psutil.net_io_counters()
    host_env = detect_host_environment()
    runners = db.scalars(select(Runner)).all()
    active_jobs = db.scalars(select(Job).where(Job.status == "RUNNING")).all()
    active_sessions = db.scalars(
        select(DeviceSession).where(DeviceSession.is_revoked.is_(False))
    ).all()

    return {
        "cpu_percent": psutil.cpu_percent(interval=0.05),
        "cpu_count_logical": psutil.cpu_count(logical=True),
        "ram_total_mb": round(vm.total / (1024 * 1024), 1),
        "ram_used_mb": round(vm.used / (1024 * 1024), 1),
        "ram_percent": vm.percent,
        "disk_total_gb": round(disk.total / (1024**3), 2),
        "disk_used_gb": round(disk.used / (1024**3), 2),
        "disk_percent": disk.percent,
        "network_bytes_sent": net.bytes_sent,
        "network_bytes_recv": net.bytes_recv,
        "host_environment": host_env,
        "emergency_stop_active": _is_emergency_stop_active(db),
        "active_jobs_count": len(active_jobs),
        "active_sessions_count": len(active_sessions),
        "runners": [
            {
                "id": r.id,
                "runner_name": r.runner_name,
                "runner_type": r.runner_type,
                "architecture": r.architecture,
                "isolation_mode": r.isolation_mode,
                "status": r.status,
                "cpu_cores": r.cpu_cores,
                "memory_mb": r.memory_mb,
            }
            for r in runners
        ],
    }


@app.post(f"{settings.api_prefix}/auth/login")
def login(payload: LoginRequest, request: Request, db: Session = Depends(get_db)) -> dict[str, Any]:
    client_ip = request.client.host if request.client else "127.0.0.1"
    user_agent = request.headers.get("user-agent", "BYTEX-Client")
    user = db.scalar(select(User).where(User.email == payload.email.strip().lower()))

    if user is None or not verify_password(payload.password, user.password_hash):
        if user is not None:
            user.failed_login_attempts += 1
        record_audit_event(
            db,
            action="AUTH_LOGIN_FAILED",
            resource_type="user",
            resource_id=payload.email,
            actor_email=payload.email,
            ip_address=client_ip,
            details={"reason": "Invalid credentials"},
        )
        notify_owner(
            db,
            event_category="Failed login",
            title="Failed Login Attempt Detected",
            summary=f"Failed authentication attempt for account '{payload.email}' from IP {client_ip}.",
            severity="Warning",
        )
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password.",
        )

    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Account has been disabled by the Owner.",
        )

    roles = get_user_roles(db, user.id)
    if user.mfa_enabled:
        mfa_secret = decrypt_secret(user.mfa_secret_encrypted)
        if payload.mfa_code:
            if not verify_totp_code(mfa_secret, payload.mfa_code):
                user.failed_login_attempts += 1
                record_audit_event(
                    db,
                    action="AUTH_MFA_FAILED",
                    resource_type="user",
                    resource_id=str(user.id),
                    actor_user_id=user.id,
                    actor_email=user.email,
                    ip_address=client_ip,
                )
                notify_owner(
                    db,
                    event_category="Failed login",
                    title="Invalid MFA Code Submitted",
                    summary=f"Account '{user.email}' submitted an invalid TOTP code from {client_ip}.",
                    severity="Warning",
                )
                db.commit()
                raise HTTPException(
                    status_code=status.HTTP_401_UNAUTHORIZED,
                    detail="Invalid MFA verification code.",
                )
        else:
            challenge_token, _, exp = create_jwt_token(
                subject=user.id,
                token_type="mfa_challenge",
                roles=roles,
                expires_delta=timedelta(minutes=5),
            )
            return {
                "mfa_required": True,
                "challenge_token": challenge_token,
                "expires_at": exp.isoformat(),
            }

    tokens = _issue_session_tokens(db, user, roles, client_ip, user_agent, payload.device_uid)
    record_audit_event(
        db,
        action="AUTH_LOGIN_SUCCESS",
        resource_type="user",
        resource_id=str(user.id),
        actor_user_id=user.id,
        actor_email=user.email,
        ip_address=client_ip,
    )
    notify_owner(
        db,
        event_category="Team login",
        title="Authenticated Session Started",
        summary=f"Operator '{user.email}' signed in from {client_ip}.",
        severity="Informational",
    )
    db.commit()
    return tokens


@app.post(f"{settings.api_prefix}/auth/mfa/verify")
def verify_mfa(payload: MfaVerifyRequest, request: Request, db: Session = Depends(get_db)) -> dict[str, Any]:
    client_ip = request.client.host if request.client else "127.0.0.1"
    user_agent = request.headers.get("user-agent", "BYTEX-Client")
    decoded = decode_jwt_token(payload.challenge_token)
    if decoded.get("type") != "mfa_challenge":
        raise HTTPException(status_code=400, detail="Provided token is not an MFA challenge token.")

    user = db.get(User, int(decoded["sub"]))
    if user is None or not user.is_active:
        raise HTTPException(status_code=401, detail="User account unavailable.")

    mfa_secret = decrypt_secret(user.mfa_secret_encrypted)
    if not verify_totp_code(mfa_secret, payload.mfa_code):
        user.failed_login_attempts += 1
        record_audit_event(
            db,
            action="AUTH_MFA_FAILED",
            resource_type="user",
            resource_id=str(user.id),
            actor_user_id=user.id,
            actor_email=user.email,
            ip_address=client_ip,
        )
        db.commit()
        raise HTTPException(status_code=401, detail="Invalid TOTP MFA code.")

    roles = get_user_roles(db, user.id)
    tokens = _issue_session_tokens(db, user, roles, client_ip, user_agent, payload.device_uid)
    record_audit_event(
        db,
        action="AUTH_MFA_VERIFIED",
        resource_type="user",
        resource_id=str(user.id),
        actor_user_id=user.id,
        actor_email=user.email,
        ip_address=client_ip,
    )
    notify_owner(
        db,
        event_category="Team login",
        title="MFA Verified Session Started",
        summary=f"Operator '{user.email}' completed MFA verification from {client_ip}.",
        severity="Informational",
    )
    db.commit()
    return tokens


@app.post(f"{settings.api_prefix}/auth/refresh")
def refresh_access_token(
    payload: RefreshTokenRequest,
    request: Request,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    client_ip = request.client.host if request.client else "127.0.0.1"
    user_agent = request.headers.get("user-agent", "BYTEX-Client")
    decoded = decode_jwt_token(payload.refresh_token)
    if decoded.get("type") != "refresh":
        raise HTTPException(status_code=401, detail="Invalid refresh token type.")

    jti = decoded.get("jti", "")
    session_row = db.scalar(select(DeviceSession).where(DeviceSession.refresh_token_jti == jti))
    if session_row is None or session_row.is_revoked:
        raise HTTPException(status_code=401, detail="Refresh token has been revoked or rotated.")

    session_row.is_revoked = True
    user = db.get(User, int(decoded["sub"]))
    if user is None or not user.is_active:
        raise HTTPException(status_code=401, detail="User disabled.")

    roles = get_user_roles(db, user.id)
    tokens = _issue_session_tokens(db, user, roles, client_ip, user_agent)
    record_audit_event(
        db,
        action="AUTH_TOKEN_ROTATED",
        resource_type="device_session",
        resource_id=str(session_row.id),
        actor_user_id=user.id,
        actor_email=user.email,
        ip_address=client_ip,
    )
    db.commit()
    return tokens


@app.post(f"{settings.api_prefix}/auth/logout")
def logout(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    sessions = db.scalars(
        select(DeviceSession).where(
            DeviceSession.user_id == current_user.id,
            DeviceSession.is_revoked.is_(False),
        )
    ).all()
    for s in sessions:
        s.is_revoked = True
    record_audit_event(
        db,
        action="AUTH_LOGOUT",
        resource_type="user",
        resource_id=str(current_user.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
    )
    db.commit()
    return {"status": "LOGGED_OUT", "revoked_sessions": len(sessions)}


@app.get(f"{settings.api_prefix}/users/me")
def get_me(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    roles = get_user_roles(db, current_user.id)
    return {
        "id": current_user.id,
        "email": current_user.email,
        "full_name": current_user.full_name,
        "is_owner": current_user.is_owner,
        "is_active": current_user.is_active,
        "mfa_enabled": current_user.mfa_enabled,
        "roles": roles,
        "last_login_at": current_user.last_login_at.isoformat() if current_user.last_login_at else None,
    }


@app.get(f"{settings.api_prefix}/teams")
def list_teams(
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    teams = db.scalars(select(Team)).all()
    result: list[dict[str, Any]] = []
    for t in teams:
        members = db.scalars(select(TeamMember).where(TeamMember.team_id == t.id)).all()
        member_items = []
        for m in members:
            u = db.get(User, m.user_id)
            if u:
                member_items.append(
                    {
                        "member_id": m.id,
                        "user_id": u.id,
                        "email": u.email,
                        "full_name": u.full_name,
                        "is_owner": u.is_owner,
                        "is_active": u.is_active,
                        "role_name": m.role_name,
                        "invitation_status": m.invitation_status,
                        "joined_at": m.joined_at.isoformat(),
                    }
                )
        result.append(
            {
                "id": t.id,
                "name": t.name,
                "description": t.description,
                "owner_id": t.owner_id,
                "members": member_items,
            }
        )
    return result


@app.post(f"{settings.api_prefix}/teams/invitations", status_code=201)
def invite_team_member(
    payload: TeamInvitationRequest,
    owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    role_name = payload.role_name.strip().upper()
    if role_name == "OWNER":
        raise HTTPException(
            status_code=400,
            detail="Cannot assign OWNER role; there is exactly one primary Owner account.",
        )
    role_row = db.scalar(select(Role).where(Role.name == role_name))
    if role_row is None:
        raise HTTPException(status_code=400, detail=f"Unsupported role '{role_name}'.")

    email = payload.email.strip().lower()
    existing = db.scalar(select(User).where(User.email == email))
    if existing is not None:
        raise HTTPException(status_code=409, detail=f"User '{email}' already exists.")

    new_user = User(
        email=email,
        full_name=payload.full_name.strip(),
        password_hash=hash_password(payload.temporary_password),
        is_owner=False,
        is_active=True,
        mfa_enabled=False,
        mfa_secret_encrypted=encrypt_secret(settings.owner_mfa_secret),
    )
    db.add(new_user)
    db.flush()
    db.add(UserRole(user_id=new_user.id, role_id=role_row.id, assigned_by=owner.id))

    team = db.scalar(select(Team).limit(1))
    member = TeamMember(
        team_id=team.id,
        user_id=new_user.id,
        role_name=role_name,
        invitation_status="ACTIVE",
        invited_by=owner.id,
    )
    db.add(member)
    db.flush()

    record_audit_event(
        db,
        action="TEAM_MEMBER_INVITED",
        resource_type="team_member",
        resource_id=str(member.id),
        actor_user_id=owner.id,
        actor_email=owner.email,
        details={"invited_email": email, "role": role_name},
    )
    db.commit()
    return {
        "member_id": member.id,
        "user_id": new_user.id,
        "email": new_user.email,
        "full_name": new_user.full_name,
        "role_name": role_name,
        "status": "ACTIVE",
    }


@app.patch(f"{settings.api_prefix}/teams/members/{{member_id}}/role")
def update_team_member_role(
    member_id: int,
    payload: RoleUpdateRequest,
    owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    member = db.get(TeamMember, member_id)
    if member is None:
        raise HTTPException(status_code=404, detail="Team member not found.")
    target_user = db.get(User, member.user_id)
    if target_user and target_user.is_owner:
        raise HTTPException(status_code=400, detail="Cannot modify the primary Owner's role.")

    new_role_name = payload.role_name.strip().upper()
    if new_role_name == "OWNER":
        raise HTTPException(status_code=400, detail="Promotion to OWNER is forbidden.")

    role_row = db.scalar(select(Role).where(Role.name == new_role_name))
    if role_row is None:
        raise HTTPException(status_code=400, detail=f"Invalid role '{new_role_name}'.")

    member.role_name = new_role_name
    existing_ur = db.scalars(select(UserRole).where(UserRole.user_id == member.user_id)).all()
    for ur in existing_ur:
        db.delete(ur)
    db.flush()
    db.add(UserRole(user_id=member.user_id, role_id=role_row.id, assigned_by=owner.id))

    record_audit_event(
        db,
        action="TEAM_MEMBER_ROLE_UPDATED",
        resource_type="team_member",
        resource_id=str(member.id),
        actor_user_id=owner.id,
        actor_email=owner.email,
        details={"new_role": new_role_name},
    )
    db.commit()
    return {"member_id": member.id, "user_id": member.user_id, "role_name": new_role_name}


@app.delete(f"{settings.api_prefix}/teams/members/{{member_id}}")
def remove_team_member(
    member_id: int,
    owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    member = db.get(TeamMember, member_id)
    if member is None:
        raise HTTPException(status_code=404, detail="Team member not found.")
    target_user = db.get(User, member.user_id)
    if target_user and target_user.is_owner:
        raise HTTPException(status_code=400, detail="Cannot remove or disable the primary Owner.")

    if target_user:
        target_user.is_active = False
        sessions = db.scalars(
            select(DeviceSession).where(DeviceSession.user_id == target_user.id)
        ).all()
        for s in sessions:
            s.is_revoked = True

    db.delete(member)
    record_audit_event(
        db,
        action="TEAM_MEMBER_REVOKED",
        resource_type="team_member",
        resource_id=str(member_id),
        actor_user_id=owner.id,
        actor_email=owner.email,
    )
    db.commit()
    return {"status": "REVOKED", "member_id": member_id}


@app.post(f"{settings.api_prefix}/clients", status_code=201)
def create_client(
    payload: ClientCreateRequest,
    current_user: User = Depends(require_roles("OWNER", "TEAM_ADMIN")),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    client = Client(
        name=payload.name.strip(),
        industry=payload.industry.strip(),
        contact_name=payload.contact_name.strip(),
        contact_email=payload.contact_email.strip(),
        emergency_contact=payload.emergency_contact.strip(),
        notes=payload.notes.strip(),
        created_by=current_user.id,
    )
    db.add(client)
    db.flush()
    record_audit_event(
        db,
        action="CLIENT_CREATED",
        resource_type="client",
        resource_id=str(client.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"name": client.name},
    )
    db.commit()
    return {
        "id": client.id,
        "name": client.name,
        "industry": client.industry,
        "contact_name": client.contact_name,
        "contact_email": client.contact_email,
        "emergency_contact": client.emergency_contact,
    }


@app.get(f"{settings.api_prefix}/clients")
def list_clients(
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    clients = db.scalars(select(Client).order_by(Client.id.asc())).all()
    return [
        {
            "id": c.id,
            "name": c.name,
            "industry": c.industry,
            "contact_name": c.contact_name,
            "contact_email": c.contact_email,
            "emergency_contact": c.emergency_contact,
            "notes": c.notes,
            "created_at": c.created_at.isoformat(),
        }
        for c in clients
    ]


@app.post(f"{settings.api_prefix}/engagements", status_code=201)
def create_engagement(
    payload: EngagementCreateRequest,
    current_user: User = Depends(require_roles("OWNER", "TEAM_ADMIN")),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    client = db.get(Client, payload.client_id)
    if client is None:
        raise HTTPException(status_code=404, detail="Client not found.")

    eng = Engagement(
        client_id=client.id,
        owner_id=current_user.id,
        name=payload.name.strip(),
        status="ACTIVE",
        start_date=datetime.fromisoformat(payload.start_date.replace("Z", "+00:00")),
        expiry_date=datetime.fromisoformat(payload.expiry_date.replace("Z", "+00:00")),
        approved_assets_json=json.dumps(payload.approved_assets),
        excluded_assets_json=json.dumps(payload.excluded_assets),
        approved_methods_json=json.dumps(payload.approved_methods),
        rate_limit_rps=payload.rate_limit_rps,
        emergency_contact=payload.emergency_contact,
        assigned_researchers_json=json.dumps(payload.assigned_researchers),
    )
    db.add(eng)
    db.flush()
    record_audit_event(
        db,
        action="ENGAGEMENT_CREATED",
        resource_type="engagement",
        resource_id=str(eng.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"name": eng.name, "client_id": client.id},
    )
    db.commit()
    return {"id": eng.id, "name": eng.name, "client_id": eng.client_id, "status": eng.status}


@app.get(f"{settings.api_prefix}/engagements")
def list_engagements(
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    engagements = db.scalars(select(Engagement).order_by(Engagement.id.asc())).all()
    items = []
    for e in engagements:
        scopes = db.scalars(select(Scope).where(Scope.engagement_id == e.id)).all()
        items.append(
            {
                "id": e.id,
                "client_id": e.client_id,
                "name": e.name,
                "status": e.status,
                "start_date": e.start_date.isoformat(),
                "expiry_date": e.expiry_date.isoformat(),
                "approved_assets": json.loads(e.approved_assets_json),
                "excluded_assets": json.loads(e.excluded_assets_json),
                "approved_methods": json.loads(e.approved_methods_json),
                "rate_limit_rps": e.rate_limit_rps,
                "emergency_contact": e.emergency_contact,
                "scopes": [
                    {
                        "id": s.id,
                        "scope_type": s.scope_type,
                        "asset_identifier": s.asset_identifier,
                        "is_excluded": s.is_excluded,
                        "is_active": s.is_active,
                        "notes": s.notes,
                    }
                    for s in scopes
                ],
            }
        )
    return items


@app.post(f"{settings.api_prefix}/engagements/{{engagement_id}}/scopes", status_code=201)
def add_engagement_scope(
    engagement_id: int,
    payload: ScopeCreateRequest,
    current_user: User = Depends(require_roles("OWNER", "TEAM_ADMIN")),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    eng = db.get(Engagement, engagement_id)
    if eng is None:
        raise HTTPException(status_code=404, detail="Engagement not found.")

    scope = Scope(
        engagement_id=eng.id,
        scope_type=payload.scope_type.strip().lower(),
        asset_identifier=payload.asset_identifier.strip(),
        is_excluded=payload.is_excluded,
        is_active=True,
        notes=payload.notes.strip(),
        created_by=current_user.id,
    )
    db.add(scope)
    db.flush()
    record_audit_event(
        db,
        action="SCOPE_ADDED",
        resource_type="scope",
        resource_id=str(scope.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"engagement_id": eng.id, "asset": scope.asset_identifier},
    )
    db.commit()
    return {
        "id": scope.id,
        "engagement_id": eng.id,
        "scope_type": scope.scope_type,
        "asset_identifier": scope.asset_identifier,
        "is_excluded": scope.is_excluded,
    }


@app.post(f"{settings.api_prefix}/engagements/{{engagement_id}}/evidence", status_code=201)
def upload_engagement_evidence(
    engagement_id: int,
    payload: EvidenceUploadRequest,
    current_user: User = Depends(require_roles("OWNER", "TEAM_ADMIN", "RESEARCHER")),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    eng = db.get(Engagement, engagement_id)
    if eng is None:
        raise HTTPException(status_code=404, detail="Engagement not found.")

    raw_bytes = payload.content_text.encode("utf-8")
    digest = hashlib.sha256(raw_bytes).hexdigest()
    artifacts_dir = REPO_ROOT / "backend" / "artifacts_store"
    artifacts_dir.mkdir(parents=True, exist_ok=True)
    dest_path = artifacts_dir / f"{digest}_{payload.artifact_name}"
    dest_path.write_bytes(raw_bytes)

    artifact = Artifact(
        engagement_id=eng.id,
        artifact_name=payload.artifact_name,
        artifact_type=payload.artifact_type,
        sha256_hash=digest,
        size_bytes=len(raw_bytes),
        storage_path=str(dest_path),
        created_by=current_user.id,
    )
    db.add(artifact)
    db.flush()
    record_audit_event(
        db,
        action="EVIDENCE_STORED",
        resource_type="artifact",
        resource_id=str(artifact.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"sha256": digest, "size_bytes": len(raw_bytes)},
    )
    db.commit()
    return {
        "id": artifact.id,
        "artifact_name": artifact.artifact_name,
        "sha256_hash": artifact.sha256_hash,
        "size_bytes": artifact.size_bytes,
    }


@app.get(f"{settings.api_prefix}/tools")
def list_tools(_current_user: User = Depends(get_current_user)) -> list[dict[str, Any]]:
    return load_all_manifests()


@app.get(f"{settings.api_prefix}/tools/{{tool_id}}")
def get_tool_detail(tool_id: str, _current_user: User = Depends(get_current_user)) -> dict[str, Any]:
    manifest = get_manifest_by_id(tool_id)
    if manifest is None:
        raise HTTPException(status_code=404, detail=f"Tool '{tool_id}' not found in ToolHub registry.")
    adapter = get_adapter_for_tool(tool_id)
    manifest["adapter_health"] = adapter.health_check() if adapter else {"healthy": False, "reason": "No local adapter installed"}
    return manifest


@app.get(f"{settings.api_prefix}/tools/{{tool_id}}/versions")
def get_tool_versions(
    tool_id: str,
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    tool_row = db.scalar(select(Tool).where(Tool.tool_id == tool_id))
    if tool_row is None:
        raise HTTPException(status_code=404, detail="Tool not found.")
    versions = db.scalars(select(ToolVersion).where(ToolVersion.tool_pk == tool_row.id)).all()
    return [
        {
            "version": v.version,
            "image_digest": v.image_digest,
            "is_pinned": v.is_pinned,
            "released_at": v.released_at.isoformat(),
        }
        for v in versions
    ]


@app.post(f"{settings.api_prefix}/jobs", status_code=201)
def create_and_execute_job(
    payload: JobCreateRequest,
    current_user: User = Depends(require_roles("OWNER", "TEAM_ADMIN", "RESEARCHER")),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    if _is_emergency_stop_active(db):
        record_audit_event(
            db,
            action="JOB_REJECTED_EMERGENCY_STOP",
            resource_type="job",
            resource_id=payload.tool_id,
            actor_user_id=current_user.id,
            actor_email=current_user.email,
        )
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Global Emergency Stop is active. All new job executions are blocked until the Owner resumes operations.",
        )

    eng = db.get(Engagement, payload.engagement_id)
    if eng is None or eng.status != "ACTIVE":
        raise HTTPException(status_code=400, detail="Engagement is not active or does not exist.")

    scope = db.get(Scope, payload.scope_id)
    if scope is None or scope.engagement_id != eng.id or not scope.is_active:
        raise HTTPException(status_code=400, detail="Specified scope does not belong to this engagement.")

    manifest = get_manifest_by_id(payload.tool_id)
    if manifest is None:
        raise HTTPException(status_code=404, detail=f"Tool '{payload.tool_id}' is not registered.")

    adapter = get_adapter_for_tool(payload.tool_id)
    if adapter is None or manifest["installation_status"] != "Installed":
        compat = manifest.get("live_compatibility", {})
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail={
                "error": f"Tool '{payload.tool_id}' is unavailable on this host.",
                "status": manifest.get("status", "Unavailable"),
                "missing_dependencies": compat.get("missing_dependencies", []),
                "architecture_limitation": compat.get("architecture_limitation", "None"),
                "installation_requirements": compat.get("installation_requirements", ""),
            },
        )

    all_scopes = db.scalars(select(Scope).where(Scope.engagement_id == eng.id)).all()
    approved_scope_dicts = [
        {
            "scope_type": s.scope_type,
            "asset_identifier": s.asset_identifier,
            "is_active": s.is_active and not s.is_excluded,
        }
        for s in all_scopes
    ]
    excluded_list = json.loads(eng.excluded_assets_json) + [
        s.asset_identifier for s in all_scopes if s.is_excluded
    ]

    try:
        adapter.validate_scope(payload.target, approved_scope_dicts, excluded_list)
    except ScopeValidationError as exc:
        record_audit_event(
            db,
            action="SCOPE_VIOLATION_BLOCKED",
            resource_type="engagement",
            resource_id=str(eng.id),
            actor_user_id=current_user.id,
            actor_email=current_user.email,
            details={"target": payload.target, "tool_id": payload.tool_id, "reason": str(exc)},
        )
        notify_owner(
            db,
            event_category="Scope violation",
            title="Out-of-Scope Job Blocked",
            summary=f"Operator '{current_user.email}' attempted to run '{payload.tool_id}' against out-of-scope target '{payload.target}'.",
            severity="Critical",
        )
        db.commit()
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail=str(exc)) from exc

    merged_params = {**payload.parameters, "target": payload.target}
    try:
        validated_params = adapter.validate_input(merged_params)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    runner = db.scalar(select(Runner).limit(1))
    safe_params = {k: (v.hex() if isinstance(v, bytes) else v) for k, v in validated_params.items()}
    job = Job(
        user_id=current_user.id,
        engagement_id=eng.id,
        scope_id=scope.id,
        tool_id=payload.tool_id,
        runner_id=runner.id if runner else None,
        target=payload.target,
        assessment_profile=payload.assessment_profile,
        runtime=manifest["runtime"],
        parameters_json=json.dumps(safe_params),
        status="RUNNING",
    )
    db.add(job)
    db.flush()

    db.add(
        JobEvent(
            job_id=job.id,
            event_type="JOB_STARTED",
            message=f"Dispatched '{payload.tool_id}' for scoped target '{payload.target}'.",
        )
    )
    notify_owner(
        db,
        event_category="Assessment started",
        title=f"Job #{job.id} Started ({payload.tool_id})",
        summary=f"Operator '{current_user.email}' started {payload.assessment_profile} on '{payload.target}'.",
        severity="Informational",
    )

    prepared = adapter.prepare_job(str(job.id), validated_params)
    try:
        raw_output = adapter.execute(prepared)
        parsed = adapter.parse_output(raw_output)
        normalized_findings = normalize_adapter_findings(parsed, eng.client_id, eng.id, job.id)

        created_findings: list[Finding] = []
        for f_data in normalized_findings:
            f_row = Finding(**f_data)
            db.add(f_row)
            created_findings.append(f_row)
        db.flush()

        job.status = "COMPLETED"
        job.ended_at = datetime.now(timezone.utc)
        job.output_summary_json = json.dumps(parsed["summary"])
        job.resource_usage_json = json.dumps(
            {
                "cpu_percent": psutil.cpu_percent(interval=None),
                "ram_percent": psutil.virtual_memory().percent,
            }
        )
        db.add(
            JobEvent(
                job_id=job.id,
                event_type="JOB_COMPLETED",
                message=f"Completed execution with {len(created_findings)} finding(s).",
            )
        )
        notify_owner(
            db,
            event_category="Assessment completed",
            title=f"Job #{job.id} Completed",
            summary=f"Tool '{payload.tool_id}' finished on '{payload.target}' with {len(created_findings)} finding(s).",
            severity="Informational",
        )
    except Exception as exc:
        job.status = "FAILED"
        job.ended_at = datetime.now(timezone.utc)
        job.error_message = str(exc)
        db.add(
            JobEvent(
                job_id=job.id,
                event_type="JOB_FAILED",
                message=f"Execution failed: {exc}",
            )
        )
        notify_owner(
            db,
            event_category="Assessment failed",
            title=f"Job #{job.id} Failed ({payload.tool_id})",
            summary=f"Execution against '{payload.target}' failed: {exc}",
            severity="Warning",
        )
    finally:
        adapter.cleanup(prepared)

    record_audit_event(
        db,
        action="JOB_EXECUTED",
        resource_type="job",
        resource_id=str(job.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"tool_id": job.tool_id, "target": job.target, "status": job.status},
    )
    db.commit()

    return {
        "id": job.id,
        "tool_id": job.tool_id,
        "target": job.target,
        "status": job.status,
        "assessment_profile": job.assessment_profile,
        "output_summary": json.loads(job.output_summary_json),
        "error_message": job.error_message,
        "started_at": job.started_at.isoformat(),
        "ended_at": job.ended_at.isoformat() if job.ended_at else None,
    }


@app.get(f"{settings.api_prefix}/jobs")
def list_jobs(
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    jobs = db.scalars(select(Job).order_by(Job.id.desc()).limit(50)).all()
    return [
        {
            "id": j.id,
            "user_id": j.user_id,
            "engagement_id": j.engagement_id,
            "scope_id": j.scope_id,
            "tool_id": j.tool_id,
            "target": j.target,
            "assessment_profile": j.assessment_profile,
            "runtime": j.runtime,
            "status": j.status,
            "output_summary": json.loads(j.output_summary_json),
            "error_message": j.error_message,
            "started_at": j.started_at.isoformat(),
            "ended_at": j.ended_at.isoformat() if j.ended_at else None,
        }
        for j in jobs
    ]


@app.get(f"{settings.api_prefix}/jobs/{{job_id}}")
def get_job(
    job_id: int,
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    j = db.get(Job, job_id)
    if j is None:
        raise HTTPException(status_code=404, detail="Job not found.")
    return {
        "id": j.id,
        "user_id": j.user_id,
        "engagement_id": j.engagement_id,
        "scope_id": j.scope_id,
        "tool_id": j.tool_id,
        "target": j.target,
        "assessment_profile": j.assessment_profile,
        "runtime": j.runtime,
        "status": j.status,
        "parameters": json.loads(j.parameters_json),
        "resource_usage": json.loads(j.resource_usage_json),
        "output_summary": json.loads(j.output_summary_json),
        "error_message": j.error_message,
        "started_at": j.started_at.isoformat(),
        "ended_at": j.ended_at.isoformat() if j.ended_at else None,
    }


@app.post(f"{settings.api_prefix}/jobs/{{job_id}}/cancel")
def cancel_job(
    job_id: int,
    current_user: User = Depends(require_roles("OWNER", "TEAM_ADMIN", "RESEARCHER")),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    j = db.get(Job, job_id)
    if j is None:
        raise HTTPException(status_code=404, detail="Job not found.")
    if j.status in ("QUEUED", "RUNNING"):
        j.status = "CANCELLED"
        j.ended_at = datetime.now(timezone.utc)
        db.add(
            JobEvent(
                job_id=j.id,
                event_type="JOB_CANCELLED",
                message=f"Job cancelled by '{current_user.email}'.",
            )
        )
        record_audit_event(
            db,
            action="JOB_CANCELLED",
            resource_type="job",
            resource_id=str(j.id),
            actor_user_id=current_user.id,
            actor_email=current_user.email,
        )
        db.commit()
    return {"id": j.id, "status": j.status}


@app.get(f"{settings.api_prefix}/jobs/{{job_id}}/events")
def get_job_events(
    job_id: int,
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    events = db.scalars(
        select(JobEvent).where(JobEvent.job_id == job_id).order_by(JobEvent.id.asc())
    ).all()
    return [
        {
            "id": ev.id,
            "job_id": ev.job_id,
            "event_type": ev.event_type,
            "message": ev.message,
            "created_at": ev.created_at.isoformat(),
        }
        for ev in events
    ]


@app.get(f"{settings.api_prefix}/findings")
def list_findings(
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    findings = db.scalars(select(Finding).order_by(Finding.id.desc())).all()
    return [
        {
            "id": f.id,
            "client_id": f.client_id,
            "engagement_id": f.engagement_id,
            "job_id": f.job_id,
            "asset": f.asset,
            "title": f.title,
            "description": f.description,
            "severity": f.severity,
            "cvss_score": f.cvss_score,
            "evidence_reference": f.evidence_reference,
            "affected_component": f.affected_component,
            "reproduction_notes": f.reproduction_notes,
            "business_impact": f.business_impact,
            "remediation": f.remediation,
            "verification_status": f.verification_status,
            "discovered_at": f.discovered_at.isoformat(),
        }
        for f in findings
    ]


@app.get(f"{settings.api_prefix}/findings/{{finding_id}}")
def get_finding(
    finding_id: int,
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    f = db.get(Finding, finding_id)
    if f is None:
        raise HTTPException(status_code=404, detail="Finding not found.")
    return {
        "id": f.id,
        "client_id": f.client_id,
        "engagement_id": f.engagement_id,
        "job_id": f.job_id,
        "asset": f.asset,
        "title": f.title,
        "description": f.description,
        "severity": f.severity,
        "cvss_score": f.cvss_score,
        "evidence_reference": f.evidence_reference,
        "affected_component": f.affected_component,
        "reproduction_notes": f.reproduction_notes,
        "business_impact": f.business_impact,
        "remediation": f.remediation,
        "references": f.references_list,
        "verification_status": f.verification_status,
        "discovered_at": f.discovered_at.isoformat(),
    }


@app.get(f"{settings.api_prefix}/reports/{{engagement_id}}")
def generate_engagement_report(
    engagement_id: int,
    format: str = Query(default="json", description="json, csv, or html"),
    db: Session = Depends(get_db),
) -> Response:
    eng = db.get(Engagement, engagement_id)
    if eng is None:
        raise HTTPException(status_code=404, detail="Engagement not found.")
    client = db.get(Client, eng.client_id)
    findings = db.scalars(select(Finding).where(Finding.engagement_id == eng.id)).all()
    jobs = db.scalars(select(Job).where(Job.engagement_id == eng.id)).all()
    scopes = db.scalars(select(Scope).where(Scope.engagement_id == eng.id)).all()

    severity_counts: dict[str, int] = {"Critical": 0, "High": 0, "Medium": 0, "Low": 0, "Informational": 0}
    for f in findings:
        severity_counts[f.severity] = severity_counts.get(f.severity, 0) + 1

    fmt = format.lower().strip()
    if fmt == "csv":
        buf = io.StringIO()
        writer = csv.writer(buf)
        writer.writerow(["Finding ID", "Severity", "CVSS", "Asset", "Component", "Title", "Remediation"])
        for f in findings:
            writer.writerow([f.id, f.severity, f.cvss_score, f.asset, f.affected_component, f.title, f.remediation])
        return PlainTextResponse(content=buf.getvalue(), media_type="text/csv")

    if fmt == "html":
        rows_html = "".join(
            f"<tr><td>#{f.id}</td><td>{f.severity} ({f.cvss_score})</td><td>{f.asset}</td>"
            f"<td>{f.title}</td><td>{f.evidence_reference}</td><td>{f.remediation}</td></tr>"
            for f in findings
        )
        html_doc = f"""<!DOCTYPE html>
<html lang="en">
<head><meta charset="UTF-8"><title>BYTEX Report BYTEX-RPT-{eng.id:04d}</title>
<style>body{{font-family:sans-serif;padding:24px;color:#0D1117;}}table{{width:100%;border-collapse:collapse;margin-top:16px;}}th,td{{border:1px solid #CBD5E1;padding:8px;text-align:left;font-size:13px;}}th{{background:#E9EEF5;}}</style>
</head>
<body>
<h1>BYTEX CyberDeck X Security Assessment Report (BYTEX-RPT-{eng.id:04d})</h1>
<p><strong>Client:</strong> {client.name if client else 'Unknown'} | <strong>Engagement:</strong> {eng.name} | <strong>Total Findings:</strong> {len(findings)}</p>
<table><thead><tr><th>ID</th><th>Severity</th><th>Asset</th><th>Title</th><th>Evidence</th><th>Remediation</th></tr></thead>
<tbody>{rows_html}</tbody></table>
</body></html>"""
        return HTMLResponse(content=html_doc)

    report_payload = {
        "report_id": f"BYTEX-RPT-{eng.id:04d}",
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "executive_summary": {
            "client_name": client.name if client else "Unknown",
            "engagement_name": eng.name,
            "status": eng.status,
            "total_findings": len(findings),
            "severity_breakdown": severity_counts,
        },
        "assessment_scope": [
            {"type": s.scope_type, "identifier": s.asset_identifier, "excluded": s.is_excluded}
            for s in scopes
        ],
        "authorization": {
            "start_date": eng.start_date.isoformat(),
            "expiry_date": eng.expiry_date.isoformat(),
            "emergency_contact": eng.emergency_contact,
            "rate_limit_rps": eng.rate_limit_rps,
        },
        "tools_used": sorted({j.tool_id for j in jobs}),
        "findings": [
            {
                "id": f.id,
                "title": f.title,
                "severity": f.severity,
                "cvss_score": f.cvss_score,
                "asset": f.asset,
                "affected_component": f.affected_component,
                "evidence_reference": f.evidence_reference,
                "remediation": f.remediation,
                "verification_status": f.verification_status,
            }
            for f in findings
        ],
    }
    return Response(content=json.dumps(report_payload), media_type="application/json")


@app.get(f"{settings.api_prefix}/notifications")
def list_notifications(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    rows = db.scalars(
        select(Notification)
        .where(Notification.recipient_user_id == current_user.id)
        .order_by(Notification.id.desc())
        .limit(50)
    ).all()
    return [
        {
            "id": n.id,
            "event_category": n.event_category,
            "severity": n.severity,
            "title": n.title,
            "summary": n.summary,
            "channel": n.channel,
            "is_read": n.is_read,
            "created_at": n.created_at.isoformat(),
        }
        for n in rows
    ]


@app.patch(f"{settings.api_prefix}/notifications/{{notification_id}}/read")
def mark_notification_read(
    notification_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    notif = db.get(Notification, notification_id)
    if notif is None or notif.recipient_user_id != current_user.id:
        raise HTTPException(status_code=404, detail="Notification not found.")
    notif.is_read = True
    db.commit()
    return {"id": notif.id, "is_read": True}


@app.post(f"{settings.api_prefix}/devices/register", status_code=201)
def register_device(
    payload: DeviceRegisterRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    existing = db.scalar(select(Device).where(Device.device_uid == payload.device_uid))
    if existing:
        if existing.status == "REVOKED":
            raise HTTPException(status_code=403, detail="Device is revoked and cannot re-register.")
        existing.last_seen_at = datetime.now(timezone.utc)
        existing.os_version = payload.os_version
        existing.hardware_capabilities_json = json.dumps(payload.hardware_capabilities)
        db.commit()
        return {
            "id": existing.id,
            "device_uid": existing.device_uid,
            "device_name": existing.device_name,
            "platform_type": existing.platform_type,
            "status": existing.status,
        }

    device = Device(
        user_id=current_user.id,
        device_uid=payload.device_uid.strip(),
        device_name=payload.device_name.strip(),
        platform_type=payload.platform_type.strip().lower(),
        os_version=payload.os_version.strip(),
        hardware_capabilities_json=json.dumps(payload.hardware_capabilities),
        status="ACTIVE",
    )
    db.add(device)
    db.flush()

    record_audit_event(
        db,
        action="DEVICE_REGISTERED",
        resource_type="device",
        resource_id=str(device.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"device_uid": device.device_uid, "platform": device.platform_type},
    )
    notify_owner(
        db,
        event_category="New device",
        title="New Connected Device Registered",
        summary=f"Device '{device.device_name}' ({device.platform_type}) registered by '{current_user.email}'.",
        severity="Informational",
    )
    db.commit()
    return {
        "id": device.id,
        "device_uid": device.device_uid,
        "device_name": device.device_name,
        "platform_type": device.platform_type,
        "status": device.status,
    }


@app.get(f"{settings.api_prefix}/devices")
def list_devices(
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    devices = db.scalars(select(Device).order_by(Device.id.desc())).all()
    return [
        {
            "id": d.id,
            "user_id": d.user_id,
            "device_uid": d.device_uid,
            "device_name": d.device_name,
            "platform_type": d.platform_type,
            "os_version": d.os_version,
            "hardware_capabilities": json.loads(d.hardware_capabilities_json),
            "status": d.status,
            "registered_at": d.registered_at.isoformat(),
            "last_seen_at": d.last_seen_at.isoformat(),
            "revoked_at": d.revoked_at.isoformat() if d.revoked_at else None,
        }
        for d in devices
    ]


@app.get(f"{settings.api_prefix}/devices/{{device_id}}/status")
def get_device_status(
    device_id: int,
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    d = db.get(Device, device_id)
    if d is None:
        raise HTTPException(status_code=404, detail="Device not found.")
    return {
        "id": d.id,
        "device_uid": d.device_uid,
        "device_name": d.device_name,
        "status": d.status,
        "last_seen_at": d.last_seen_at.isoformat(),
    }


@app.post(f"{settings.api_prefix}/devices/{{device_id}}/revoke")
def revoke_device(
    device_id: int,
    owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    d = db.get(Device, device_id)
    if d is None:
        raise HTTPException(status_code=404, detail="Device not found.")
    d.status = "REVOKED"
    d.revoked_at = datetime.now(timezone.utc)

    sessions = db.scalars(select(DeviceSession).where(DeviceSession.device_id == d.id)).all()
    for s in sessions:
        s.is_revoked = True

    record_audit_event(
        db,
        action="DEVICE_REVOKED",
        resource_type="device",
        resource_id=str(d.id),
        actor_user_id=owner.id,
        actor_email=owner.email,
        details={"device_uid": d.device_uid},
    )
    db.commit()
    return {"id": d.id, "device_uid": d.device_uid, "status": d.status}


def _record_mobile_lab_submission(
    db: Session,
    current_user: User,
    lab_type: str,
    payload: MobileTelemetryPayload,
) -> dict[str, Any]:
    device = db.scalar(select(Device).where(Device.device_uid == payload.device_uid))
    if device is None or device.status == "REVOKED":
        raise HTTPException(status_code=403, detail="Device must be registered and active before submitting mobile telemetry.")
    device.last_seen_at = datetime.now(timezone.utc)

    for limit_note in payload.platform_limitations:
        db.add(
            MobilePermission(
                device_id=device.id,
                permission_name=lab_type,
                grant_status="OBSERVED",
                os_limitation_note=limit_note[:500],
            )
        )

    record_audit_event(
        db,
        action=f"MOBILE_{lab_type.upper()}_SUBMITTED",
        resource_type="device",
        resource_id=str(device.id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"record_count": len(payload.records), "limitations": payload.platform_limitations},
    )
    db.commit()
    return {
        "status": "RECORDED",
        "lab_type": lab_type,
        "device_uid": device.device_uid,
        "records_ingested": len(payload.records),
    }


@app.post(f"{settings.api_prefix}/mobile/nfc-results", status_code=201)
def submit_mobile_nfc(
    payload: MobileTelemetryPayload,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return _record_mobile_lab_submission(db, current_user, "nfc", payload)


@app.post(f"{settings.api_prefix}/mobile/bluetooth-results", status_code=201)
def submit_mobile_bluetooth(
    payload: MobileTelemetryPayload,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return _record_mobile_lab_submission(db, current_user, "bluetooth", payload)


@app.post(f"{settings.api_prefix}/mobile/network-diagnostics", status_code=201)
def submit_mobile_wifi(
    payload: MobileTelemetryPayload,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return _record_mobile_lab_submission(db, current_user, "wifi_diagnostics", payload)


@app.get(f"{settings.api_prefix}/owner/audit-logs")
def get_owner_audit_logs(
    _owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    logs = db.scalars(select(AuditLog).order_by(AuditLog.id.desc()).limit(100)).all()
    return [
        {
            "id": log.id,
            "actor_user_id": log.actor_user_id,
            "actor_email": log.actor_email,
            "action": log.action,
            "resource_type": log.resource_type,
            "resource_id": log.resource_id,
            "ip_address": log.ip_address,
            "details": json.loads(log.details_json),
            "integrity_hash": log.integrity_hash,
            "created_at": log.created_at.isoformat(),
        }
        for log in logs
    ]


@app.get(f"{settings.api_prefix}/owner/approvals")
def get_owner_approvals(
    _owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    approvals = db.scalars(select(Approval).order_by(Approval.id.desc())).all()
    return [
        {
            "id": a.id,
            "engagement_id": a.engagement_id,
            "requested_by": a.requested_by,
            "approved_by": a.approved_by,
            "operation_type": a.operation_type,
            "justification": a.justification,
            "status": a.status,
            "created_at": a.created_at.isoformat(),
        }
        for a in approvals
    ]


@app.post(f"{settings.api_prefix}/owner/approvals/{{approval_id}}/decide")
def decide_approval(
    approval_id: int,
    payload: ApprovalDecisionRequest,
    owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    approval = db.get(Approval, approval_id)
    if approval is None:
        raise HTTPException(status_code=404, detail="Approval request not found.")
    decision = payload.decision.strip().upper()
    if decision not in ("APPROVED", "REJECTED"):
        raise HTTPException(status_code=400, detail="Decision must be APPROVED or REJECTED.")
    approval.status = decision
    approval.approved_by = owner.id
    approval.decided_at = datetime.now(timezone.utc)
    record_audit_event(
        db,
        action=f"APPROVAL_{decision}",
        resource_type="approval",
        resource_id=str(approval.id),
        actor_user_id=owner.id,
        actor_email=owner.email,
    )
    db.commit()
    return {"id": approval.id, "status": approval.status}


@app.post(f"{settings.api_prefix}/owner/emergency-stop")
def trigger_emergency_stop(
    payload: EmergencyStopRequest,
    owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    setting = db.scalar(
        select(SystemSetting).where(SystemSetting.setting_key == "emergency_stop_active")
    )
    if setting is None:
        setting = SystemSetting(setting_key="emergency_stop_active", setting_value="true", updated_by=owner.id)
        db.add(setting)
    else:
        setting.setting_value = "true"
        setting.updated_by = owner.id
        setting.updated_at = datetime.now(timezone.utc)

    active_jobs = db.scalars(select(Job).where(Job.status.in_(["QUEUED", "RUNNING"]))).all()
    cancelled_ids: list[int] = []
    for j in active_jobs:
        j.status = "CANCELLED_EMERGENCY_STOP"
        j.ended_at = datetime.now(timezone.utc)
        cancelled_ids.append(j.id)
        db.add(
            JobEvent(
                job_id=j.id,
                event_type="EMERGENCY_STOP",
                message=f"Terminated by Owner Emergency Stop: {payload.reason}",
            )
        )

    record_audit_event(
        db,
        action="EMERGENCY_STOP_TRIGGERED",
        resource_type="system",
        resource_id="global",
        actor_user_id=owner.id,
        actor_email=owner.email,
        details={"reason": payload.reason, "cancelled_job_ids": cancelled_ids},
    )
    notify_owner(
        db,
        event_category="Emergency stop",
        title="GLOBAL EMERGENCY STOP ENGAGED",
        summary=f"Owner triggered Emergency Stop ({payload.reason}). Cancelled {len(cancelled_ids)} active job(s).",
        severity="Critical",
    )
    db.commit()
    return {
        "emergency_stop_active": True,
        "cancelled_jobs_count": len(cancelled_ids),
        "cancelled_job_ids": cancelled_ids,
        "reason": payload.reason,
    }


@app.post(f"{settings.api_prefix}/owner/resume-operations")
def resume_operations(
    owner: User = Depends(require_owner),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    setting = db.scalar(
        select(SystemSetting).where(SystemSetting.setting_key == "emergency_stop_active")
    )
    if setting:
        setting.setting_value = "false"
        setting.updated_by = owner.id
        setting.updated_at = datetime.now(timezone.utc)
    record_audit_event(
        db,
        action="EMERGENCY_STOP_CLEARED",
        resource_type="system",
        resource_id="global",
        actor_user_id=owner.id,
        actor_email=owner.email,
    )
    db.commit()
    return {"emergency_stop_active": False}


@app.get(f"{settings.api_prefix}/ai/models")
def list_ai_models(
    _current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    ollama_online = False
    installed_ollama_models: list[str] = []
    try:
        with httpx.Client(timeout=1.5) as client:
            resp = client.get(f"{settings.ollama_base_url}/api/tags")
            if resp.status_code == 200:
                ollama_online = True
                installed_ollama_models = [m.get("name", "") for m in resp.json().get("models", [])]
    except Exception:
        ollama_online = False

    models = db.scalars(select(AiModel)).all()
    return {
        "ollama_service_reachable": ollama_online,
        "ollama_endpoint": settings.ollama_base_url,
        "live_ollama_models": installed_ollama_models,
        "registered_models": [
            {
                "model_id": m.model_id,
                "provider": m.provider,
                "quantization": m.quantization,
                "estimated_ram_mb": m.estimated_ram_mb,
                "is_local": m.is_local,
                "availability_status": "ONLINE" if (ollama_online and m.model_id in installed_ollama_models) else "OFFLINE (Ollama Daemon Not Running)",
            }
            for m in models
        ],
    }


@app.post(f"{settings.api_prefix}/ai/chat")
def ai_research_chat(
    payload: AiChatRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    ollama_reply = None
    actual_provider = "deterministic-rule-engine (Ollama offline)"
    try:
        with httpx.Client(timeout=2.0) as client:
            resp = client.post(
                f"{settings.ollama_base_url}/api/generate",
                json={"model": payload.model_id, "prompt": payload.prompt, "stream": False},
            )
            if resp.status_code == 200:
                ollama_reply = resp.json().get("response")
                actual_provider = f"ollama-local ({payload.model_id})"
    except Exception:
        ollama_reply = None

    if ollama_reply is None:
        findings_count = db.query(Finding).count()
        reply_text = (
            f"[Local Ollama inference daemon at {settings.ollama_base_url} is currently offline on this host. "
            f"Responding via BYTEX deterministic finding analyzer.] "
            f"Current workspace holds {findings_count} recorded finding(s). "
            f"Query analyzed: '{payload.prompt[:120]}'. "
            "Policy reminder: AI assistant cannot expand engagement scope or approve restricted operations."
        )
    else:
        reply_text = ollama_reply

    session_row = AiSession(
        user_id=current_user.id,
        engagement_id=payload.engagement_id,
        model_name=payload.model_id,
        provider_type=actual_provider,
        prompt_summary=payload.prompt[:500],
        response_summary=reply_text[:1000],
    )
    db.add(session_row)
    record_audit_event(
        db,
        action="AI_CHAT_INVOKED",
        resource_type="ai_session",
        resource_id=payload.model_id,
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"provider": actual_provider},
    )
    db.commit()
    return {
        "provider_used": actual_provider,
        "ollama_online": ollama_reply is not None,
        "response": reply_text,
    }


@app.post(f"{settings.api_prefix}/ai/analysis")
def ai_finding_correlation(
    payload: AiAnalysisRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    stmt = select(Finding).where(Finding.engagement_id == payload.engagement_id)
    if payload.finding_ids:
        stmt = stmt.where(Finding.id.in_(payload.finding_ids))
    findings = db.scalars(stmt).all()

    grouped_by_component: dict[str, list[str]] = {}
    for f in findings:
        grouped_by_component.setdefault(f.affected_component, []).append(f.title)

    record_audit_event(
        db,
        action="AI_FINDING_CORRELATION",
        resource_type="engagement",
        resource_id=str(payload.engagement_id),
        actor_user_id=current_user.id,
        actor_email=current_user.email,
        details={"findings_analyzed": len(findings)},
    )
    db.commit()
    return {
        "engagement_id": payload.engagement_id,
        "findings_analyzed": len(findings),
        "component_clusters": grouped_by_component,
        "remediation_priority": [
            {"finding_id": f.id, "title": f.title, "severity": f.severity, "remediation": f.remediation}
            for f in sorted(findings, key=lambda x: x.cvss_score, reverse=True)
        ],
    }


@app.websocket(f"{settings.api_prefix}/ws/events")
async def websocket_events(websocket: WebSocket) -> None:
    await websocket.accept()
    try:
        with SessionLocal() as db:
            await websocket.send_json(
                {
                    "event": "CONNECTED",
                    "emergency_stop_active": _is_emergency_stop_active(db),
                    "timestamp": datetime.now(timezone.utc).isoformat(),
                }
            )
        while True:
            data = await websocket.receive_text()
            if data == "ping":
                await websocket.send_json({"event": "PONG", "timestamp": datetime.now(timezone.utc).isoformat()})
    except WebSocketDisconnect:
        return
