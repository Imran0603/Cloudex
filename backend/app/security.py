"""Authentication, TOTP MFA, RBAC authorization, and cryptographic helpers."""

import base64
from datetime import datetime, timedelta, timezone
import hashlib
import hmac
import json
import os
import struct
import time
from typing import Any
import uuid

from cryptography.fernet import Fernet
from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import jwt
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import settings
from app.database import get_db
from app.models import AuditLog, Notification, Role, User, UserRole

bearer_scheme = HTTPBearer(auto_error=False)


def _get_fernet() -> Fernet:
    key_bytes = hashlib.sha256(settings.jwt_secret.encode("utf-8")).digest()
    return Fernet(base64.urlsafe_b64encode(key_bytes))


def encrypt_secret(plaintext: str) -> str:
    return _get_fernet().encrypt(plaintext.encode("utf-8")).decode("utf-8")


def decrypt_secret(ciphertext: str) -> str:
    return _get_fernet().decrypt(ciphertext.encode("utf-8")).decode("utf-8")


def hash_password(password: str) -> str:
    salt = os.urandom(16)
    iterations = 600_000
    derived = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iterations)
    return f"pbkdf2_sha256${iterations}${salt.hex()}${derived.hex()}"


def verify_password(password: str, stored_hash: str) -> bool:
    try:
        scheme, iter_str, salt_hex, hash_hex = stored_hash.split("$")
        if scheme != "pbkdf2_sha256":
            return False
        derived = hashlib.pbkdf2_hmac(
            "sha256",
            password.encode("utf-8"),
            bytes.fromhex(salt_hex),
            int(iter_str),
        )
        return hmac.compare_digest(derived.hex(), hash_hex)
    except Exception:
        return False


def generate_totp_code(base32_secret: str, for_time: int | None = None) -> str:
    """Compute a 6-digit RFC 6238 TOTP code (30-second step)."""
    normalized = base32_secret.strip().replace(" ", "").upper()
    padding = "=" * ((8 - len(normalized) % 8) % 8)
    key = base64.b32decode(normalized + padding, casefold=True)
    counter = int((for_time if for_time is not None else time.time()) // 30)
    msg = struct.pack(">Q", counter)
    digest = hmac.new(key, msg, hashlib.sha1).digest()
    offset = digest[-1] & 0x0F
    code_int = (struct.unpack(">I", digest[offset : offset + 4])[0] & 0x7FFFFFFF) % 1_000_000
    return f"{code_int:06d}"


def verify_totp_code(base32_secret: str, code: str) -> bool:
    clean_code = code.strip()
    if len(clean_code) != 6 or not clean_code.isdigit():
        return False
    now = int(time.time())
    for drift in (-30, 0, 30):
        if hmac.compare_digest(generate_totp_code(base32_secret, now + drift), clean_code):
            return True
    return False


def create_jwt_token(
    subject: int,
    token_type: str,
    roles: list[str],
    expires_delta: timedelta,
    jti: str | None = None,
) -> tuple[str, str, datetime]:
    now = datetime.now(timezone.utc)
    expires_at = now + expires_delta
    token_jti = jti or str(uuid.uuid4())
    payload = {
        "sub": str(subject),
        "type": token_type,
        "roles": roles,
        "jti": token_jti,
        "iat": int(now.timestamp()),
        "exp": int(expires_at.timestamp()),
    }
    encoded = jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)
    return encoded, token_jti, expires_at


def decode_jwt_token(token: str) -> dict[str, Any]:
    try:
        return jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])
    except jwt.PyJWTError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Invalid or expired token: {exc}",
        ) from exc


def get_user_roles(db: Session, user_id: int) -> list[str]:
    stmt = (
        select(Role.name)
        .join(UserRole, UserRole.role_id == Role.id)
        .where(UserRole.user_id == user_id)
    )
    return list(db.scalars(stmt).all())


def record_audit_event(
    db: Session,
    action: str,
    resource_type: str,
    resource_id: str,
    actor_user_id: int | None = None,
    actor_email: str = "system",
    ip_address: str = "127.0.0.1",
    details: dict[str, Any] | None = None,
) -> AuditLog:
    """Append an immutable, hash-chained audit record."""
    last_log = db.scalar(select(AuditLog).order_by(AuditLog.id.desc()).limit(1))
    prev_hash = last_log.integrity_hash if last_log else ("0" * 64)
    details_str = json.dumps(details or {}, sort_keys=True)
    chain_input = f"{prev_hash}|{actor_email}|{action}|{resource_type}|{resource_id}|{details_str}"
    integrity_hash = hashlib.sha256(chain_input.encode("utf-8")).hexdigest()

    entry = AuditLog(
        actor_user_id=actor_user_id,
        actor_email=actor_email,
        action=action,
        resource_type=resource_type,
        resource_id=str(resource_id),
        ip_address=ip_address,
        details_json=details_str,
        integrity_hash=integrity_hash,
    )
    db.add(entry)
    db.flush()
    return entry


def notify_owner(
    db: Session,
    event_category: str,
    title: str,
    summary: str,
    severity: str = "Informational",
) -> None:
    owner = db.scalar(select(User).where(User.is_owner.is_(True)).limit(1))
    if owner is None:
        return
    notif = Notification(
        recipient_user_id=owner.id,
        event_category=event_category,
        severity=severity,
        title=title,
        summary=summary,
        channel="web_dashboard",
    )
    db.add(notif)
    db.flush()


def get_current_user(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    if credentials is None or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Bearer authentication token.",
        )
    payload = decode_jwt_token(credentials.credentials)
    if payload.get("type") != "access":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token is not a valid access token (complete MFA verification first).",
        )
    user_id = int(payload["sub"])
    user = db.get(User, user_id)
    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User account is disabled or does not exist.",
        )
    request.state.user = user
    return user


def require_roles(*allowed_roles: str):
    def _dependency(
        current_user: User = Depends(get_current_user),
        db: Session = Depends(get_db),
    ) -> User:
        roles = get_user_roles(db, current_user.id)
        if current_user.is_owner or "OWNER" in roles:
            return current_user
        if not any(r in roles for r in allowed_roles):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Operation requires one of roles: {', '.join(allowed_roles)}.",
            )
        return current_user

    return _dependency


def require_owner(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> User:
    roles = get_user_roles(db, current_user.id)
    if not current_user.is_owner and "OWNER" not in roles:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the primary BYTEX Owner / Super Admin can perform this action.",
        )
    return current_user
