"""Pydantic v2 request and response schemas for BYTEX API v1."""

from typing import Any
from pydantic import BaseModel, Field


class LoginRequest(BaseModel):
    email: str
    password: str
    mfa_code: str | None = None
    device_uid: str | None = None


class MfaVerifyRequest(BaseModel):
    challenge_token: str
    mfa_code: str
    device_uid: str | None = None


class RefreshTokenRequest(BaseModel):
    refresh_token: str


class TeamInvitationRequest(BaseModel):
    email: str
    full_name: str
    temporary_password: str = Field(min_length=8)
    role_name: str = Field(default="RESEARCHER")


class RoleUpdateRequest(BaseModel):
    role_name: str


class ClientCreateRequest(BaseModel):
    name: str
    industry: str = "Technology"
    contact_name: str
    contact_email: str
    emergency_contact: str
    notes: str = ""


class EngagementCreateRequest(BaseModel):
    client_id: int
    name: str
    start_date: str
    expiry_date: str
    approved_assets: list[str] = Field(default_factory=list)
    excluded_assets: list[str] = Field(default_factory=list)
    approved_methods: list[str] = Field(default_factory=lambda: ["passive_http", "dns_inventory", "tcp_probe"])
    rate_limit_rps: int = 10
    emergency_contact: str
    assigned_researchers: list[str] = Field(default_factory=list)


class ScopeCreateRequest(BaseModel):
    scope_type: str = Field(description="domain, ip, network_range, application, api")
    asset_identifier: str
    is_excluded: bool = False
    notes: str = ""


class EvidenceUploadRequest(BaseModel):
    artifact_name: str
    artifact_type: str = "evidence_document"
    content_text: str


class JobCreateRequest(BaseModel):
    engagement_id: int
    scope_id: int
    tool_id: str
    target: str
    assessment_profile: str = "Website Security Baseline"
    parameters: dict[str, Any] = Field(default_factory=dict)


class DeviceRegisterRequest(BaseModel):
    device_uid: str
    device_name: str
    platform_type: str = Field(description="android, ios, windows, linux, macos, esp32_p4_c6")
    os_version: str
    hardware_capabilities: dict[str, Any] = Field(default_factory=dict)


class MobileTelemetryPayload(BaseModel):
    device_uid: str
    engagement_id: int | None = None
    records: list[dict[str, Any]] = Field(default_factory=list)
    platform_limitations: list[str] = Field(default_factory=list)


class EmergencyStopRequest(BaseModel):
    reason: str = "Owner triggered global emergency stop."


class ApprovalDecisionRequest(BaseModel):
    decision: str = Field(description="APPROVED or REJECTED")
    reason: str = ""


class AiChatRequest(BaseModel):
    prompt: str
    engagement_id: int | None = None
    model_id: str = "local-deterministic-analyst"


class AiAnalysisRequest(BaseModel):
    engagement_id: int
    finding_ids: list[int] = Field(default_factory=list)
