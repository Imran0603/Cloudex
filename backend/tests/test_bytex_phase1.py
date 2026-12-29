"""Automated acceptance tests for the complete BYTEX CyberDeck X platform."""

from pathlib import Path
import sys

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
BACKEND_DIR = Path(__file__).resolve().parent.parent
for p in (str(REPO_ROOT), str(BACKEND_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

from fastapi.testclient import TestClient
import pytest
from sqlalchemy import inspect

from app.config import settings
from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import AuditLog
from app.security import generate_totp_code
from app.seed import seed_initial_state


@pytest.fixture(scope="module")
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with SessionLocal() as db:
        seed_initial_state(db)
    with TestClient(app) as c:
        yield c


def _owner_login_tokens(client: TestClient) -> dict:
    totp = generate_totp_code(settings.owner_mfa_secret)
    resp = client.post(
        "/api/v1/auth/login",
        json={
            "email": settings.owner_email,
            "password": settings.owner_password,
            "mfa_code": totp,
        },
    )
    assert resp.status_code == 200, resp.text
    return resp.json()


def test_all_26_required_tables_created(client: TestClient) -> None:
    inspector = inspect(engine)
    tables = set(inspector.get_table_names())
    expected_26 = {
        "users",
        "roles",
        "user_roles",
        "teams",
        "team_members",
        "clients",
        "engagements",
        "scopes",
        "approvals",
        "authorization_documents",
        "tools",
        "tool_versions",
        "tool_adapters",
        "runners",
        "jobs",
        "job_events",
        "findings",
        "artifacts",
        "notifications",
        "audit_logs",
        "devices",
        "device_sessions",
        "mobile_permissions",
        "ai_sessions",
        "ai_models",
        "system_settings",
    }
    missing = expected_26 - tables
    assert not missing, f"Missing required tables: {missing}"


def test_workstation_html_served_and_antislop_compliant(client: TestClient) -> None:
    resp = client.get("/")
    assert resp.status_code == 200
    html = resp.text
    assert "\u2014" not in html, "Em dash found in Workstation HTML!"
    assert '<html lang="' in html
    assert "<header" in html and "<nav" in html and "<main" in html and "<footer" in html
    assert html.count("<h1") == 1


def test_authentication_mfa_challenge_and_token_rotation(client: TestClient) -> None:
    step1 = client.post(
        "/api/v1/auth/login",
        json={"email": settings.owner_email, "password": settings.owner_password},
    )
    assert step1.status_code == 200
    body1 = step1.json()
    assert body1["mfa_required"] is True
    challenge_token = body1["challenge_token"]

    totp = generate_totp_code(settings.owner_mfa_secret)
    step2 = client.post(
        "/api/v1/auth/mfa/verify",
        json={"challenge_token": challenge_token, "mfa_code": totp},
    )
    assert step2.status_code == 200
    tokens = step2.json()
    assert "access_token" in tokens
    assert "refresh_token" in tokens

    old_refresh = tokens["refresh_token"]
    rot = client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh})
    assert rot.status_code == 200
    new_tokens = rot.json()
    assert new_tokens["refresh_token"] != old_refresh

    reuse = client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh})
    assert reuse.status_code == 401


def test_owner_team_management_and_self_promotion_prevention(client: TestClient) -> None:
    owner_tokens = _owner_login_tokens(client)
    headers = {"Authorization": f"Bearer {owner_tokens['access_token']}"}

    bad_invite = client.post(
        "/api/v1/teams/invitations",
        headers=headers,
        json={
            "email": "second-owner@bytex.local",
            "full_name": "Invalid Second Owner",
            "temporary_password": "Researcher#2026!",
            "role_name": "OWNER",
        },
    )
    assert bad_invite.status_code == 400

    invite = client.post(
        "/api/v1/teams/invitations",
        headers=headers,
        json={
            "email": "analyst1@bytex.local",
            "full_name": "Research Analyst One",
            "temporary_password": "Researcher#2026!",
            "role_name": "RESEARCHER",
        },
    )
    assert invite.status_code == 201
    member_id = invite.json()["member_id"]

    res_login = client.post(
        "/api/v1/auth/login",
        json={"email": "analyst1@bytex.local", "password": "Researcher#2026!"},
    )
    assert res_login.status_code == 200
    res_headers = {"Authorization": f"Bearer {res_login.json()['access_token']}"}

    promote_attempt = client.patch(
        f"/api/v1/teams/members/{member_id}/role",
        headers=res_headers,
        json={"role_name": "OWNER"},
    )
    assert promote_attempt.status_code == 403

    audit_attempt = client.get("/api/v1/owner/audit-logs", headers=res_headers)
    assert audit_attempt.status_code == 403


def test_toolhub_all_adapters_and_reports_execution(client: TestClient) -> None:
    owner_tokens = _owner_login_tokens(client)
    headers = {"Authorization": f"Bearer {owner_tokens['access_token']}"}

    profiles_resp = client.get("/api/v1/assessments/profiles")
    assert profiles_resp.status_code == 200
    assert len(profiles_resp.json()) == 12

    tools_resp = client.get("/api/v1/tools", headers=headers)
    assert tools_resp.status_code == 200
    tools_list = tools_resp.json()
    assert len(tools_list) == 174
    tools = {t["tool_id"]: t for t in tools_list}
    for verified_id in (
        "dns_inventory",
        "tcp_service_probe",
        "http_security_headers",
        "source_code_audit",
        "firmware_binary_inspector",
        "forensics_artifact_analyzer",
        "cloud_container_config_audit",
        "windows_socket_inspector",
        "dependency_cve_auditor",
        "scapy_network_analyzer",
        "esptool_firmware_inspector",
        "pefile_malware_inspector",
        "yara_rule_scanner",
        "nmap",
        "trivy",
        "semgrep",
    ):
        assert tools[verified_id]["status"] == "Verified"

    engs = client.get("/api/v1/engagements", headers=headers).json()
    eng = engs[0]
    localhost_scope = next(s for s in eng["scopes"] if s["asset_identifier"] == "127.0.0.1")

    for tool_id in (
        "dns_inventory",
        "source_code_audit",
        "firmware_binary_inspector",
        "forensics_artifact_analyzer",
        "cloud_container_config_audit",
        "windows_socket_inspector",
        "dependency_cve_auditor",
        "scapy_network_analyzer",
        "esptool_firmware_inspector",
        "pefile_malware_inspector",
        "yara_rule_scanner",
    ):
        job_resp = client.post(
            "/api/v1/jobs",
            headers=headers,
            json={
                "engagement_id": eng["id"],
                "scope_id": localhost_scope["id"],
                "tool_id": tool_id,
                "target": "127.0.0.1",
                "assessment_profile": f"Automated Test ({tool_id})",
            },
        )
        assert job_resp.status_code == 201, job_resp.text
        assert job_resp.json()["status"] == "COMPLETED"

    # Out-of-scope target must be rejected with 403 Forbidden.
    out_of_scope_resp = client.post(
        "/api/v1/jobs",
        headers=headers,
        json={
            "engagement_id": eng["id"],
            "scope_id": localhost_scope["id"],
            "tool_id": "dns_inventory",
            "target": "unauthorized-domain.invalid",
            "assessment_profile": "Network Asset Inventory",
        },
    )
    assert out_of_scope_resp.status_code == 403

    # Verify JSON, CSV, and HTML report formats.
    for fmt in ("json", "csv", "html"):
        rep = client.get(f"/api/v1/reports/{eng['id']}?format={fmt}", headers=headers)
        assert rep.status_code == 200

    # Verify host network interfaces and ESP32 firmware endpoints.
    nics = client.get("/api/v1/labs/network-interfaces", headers=headers)
    assert nics.status_code == 200
    assert len(nics.json()) >= 1

    fw = client.get("/api/v1/labs/esp32-firmware", headers=headers)
    assert fw.status_code == 200
    assert len(fw.json()["modules"]) == 11


def test_device_registration_mobile_telemetry_and_revocation(client: TestClient) -> None:
    owner_tokens = _owner_login_tokens(client)
    headers = {"Authorization": f"Bearer {owner_tokens['access_token']}"}

    reg = client.post(
        "/api/v1/devices/register",
        headers=headers,
        json={
            "device_uid": "PIXEL9-PRO-NFC-001",
            "device_name": "Owner Pixel 9 Pro",
            "platform_type": "android",
            "os_version": "Android 15",
            "hardware_capabilities": {"nfc": True, "ble": True, "wifi_rtt": True},
        },
    )
    assert reg.status_code == 201
    device_id = reg.json()["id"]

    nfc_sub = client.post(
        "/api/v1/mobile/nfc-results",
        headers=headers,
        json={
            "device_uid": "PIXEL9-PRO-NFC-001",
            "records": [{"tag_type": "ISO-DEP / NDEF", "payload_bytes": 64}],
            "platform_limitations": ["Secure Element payment AIDs restricted by Android OS."],
        },
    )
    assert nfc_sub.status_code == 201

    revoke = client.post(f"/api/v1/devices/{device_id}/revoke", headers=headers)
    assert revoke.status_code == 200
    assert revoke.json()["status"] == "REVOKED"

    blocked = client.post(
        "/api/v1/mobile/nfc-results",
        headers=headers,
        json={"device_uid": "PIXEL9-PRO-NFC-001", "records": []},
    )
    assert blocked.status_code == 403


def test_emergency_stop_and_append_only_audit_logs(client: TestClient) -> None:
    owner_tokens = _owner_login_tokens(client)
    headers = {"Authorization": f"Bearer {owner_tokens['access_token']}"}

    stop_resp = client.post(
        "/api/v1/owner/emergency-stop",
        headers=headers,
        json={"reason": "Automated test verification of emergency stop"},
    )
    assert stop_resp.status_code == 200
    assert stop_resp.json()["emergency_stop_active"] is True

    engs = client.get("/api/v1/engagements", headers=headers).json()
    eng = engs[0]
    scope_id = eng["scopes"][0]["id"]

    blocked_job = client.post(
        "/api/v1/jobs",
        headers=headers,
        json={
            "engagement_id": eng["id"],
            "scope_id": scope_id,
            "tool_id": "dns_inventory",
            "target": "127.0.0.1",
        },
    )
    assert blocked_job.status_code == 503

    resume = client.post("/api/v1/owner/resume-operations", headers=headers)
    assert resume.status_code == 200
    assert resume.json()["emergency_stop_active"] is False

    logs = client.get("/api/v1/owner/audit-logs", headers=headers).json()
    assert len(logs) >= 5

    with SessionLocal() as db:
        first_log = db.query(AuditLog).first()
        assert first_log is not None
        first_log.action = "TAMPERED"
        with pytest.raises(RuntimeError, match="immutable"):
            db.commit()
        db.rollback()
