# BYTEX CyberDeck X Architecture and Phase 1 Implementation Plan

## 1. Repository and Environment Audit

### Host Hardware and OS Inspection
- OS: Windows 11 (AMD64)
- CPU: Intel Core i5-8250U @ 1.60GHz (4 physical cores, 8 logical processors)
- RAM: 19.88 GB physical memory
- Installed Runtimes:
  - Python 3.11.15 (`backend/.venv` isolated virtual environment)
  - Node.js v24.19.0 and npm 11.17.0
  - Flutter 3.47.6 (Dart 3.13.5) at `d:\flutter\bin\flutter.bat`
- Unavailable Host Dependencies (Reported Transparently):
  - WSL2: Not installed on host (`wsl.exe --install` required for Linux container guests)
  - Docker Desktop: Not installed on host (`docker` CLI unavailable)
  - Local PostgreSQL Windows Service: Not running on host

### Existing Repository Components Preserved
- Root Flutter application (`lib/`, `test/`, `assets/`, `pubspec.yaml`) preserved without modification.
- `enterprise-wifi-bridge/` and `cloudflare-worker/` preserved without modification.

## 2. System Ecosystem Structure

```text
d:\vscode\CloudeX\
├── DESIGN.md                        # Workstation design system and WCAG contrast decisions
├── BYTEX_ARCHITECTURE.md            # Technical architecture and environment audit
├── docker-compose.yml               # Full 10-service production & WSL2/Docker orchestration
├── .env.example                     # Environment configuration template
├── scripts/
│   ├── start-bytex.ps1              # Starts FastAPI backend and Desktop workstation locally
│   ├── stop-bytex.ps1               # Stops running BYTEX processes cleanly
│   └── verify-bytex.ps1             # Executes automated backend, ToolHub, and Flutter test suites
├── backend/                         # BYTEX Core Server (Python FastAPI + SQLAlchemy 2.0 + Alembic)
│   ├── .venv/                       # Isolated Python virtual environment
│   ├── alembic.ini                  # Alembic configuration
│   ├── alembic/                     # PostgreSQL schema + Row-Level Security migrations
│   ├── app/
│   │   ├── main.py                  # FastAPI application entrypoint and OpenAPI v1 router
│   │   ├── config.py                # Settings and environment detection
│   │   ├── database.py              # SQLAlchemy engine (PostgreSQL primary, SQLite local fallback)
│   │   ├── models.py                # All 26 required relational tables with constraints
│   │   ├── schemas.py               # Pydantic v2 request/response schemas
│   │   ├── security.py              # PBKDF2-HMAC-SHA256 / Argon2 password hashing, JWT, TOTP MFA
│   │   ├── seed.py                  # Idempotent bootstrap of Owner account, roles, and ToolHub manifests
│   │   └── api/
│   │       └── v1/                  # /api/v1 endpoints (auth, users, teams, clients, tools, jobs, findings, notifications, devices, mobile, owner, ai)
│   └── tests/
│       └── test_bytex_phase1.py     # Comprehensive pytest suite for Phase 1 acceptance criteria
├── toolhub/                         # Standardized Cybersecurity Tool Adapter Architecture
│   ├── registry/
│   │   └── catalog.py               # ToolHub manifest loader and real host compatibility verifier
│   ├── adapters/
│   │   ├── base.py                  # Abstract ToolAdapter with 7 mandatory lifecycle methods
│   │   ├── http_headers_adapter.py  # Real HTTP/TLS security header and cipher inspector
│   │   ├── dns_inventory_adapter.py # Real authorized DNS record and asset resolver
│   │   └── tcp_probe_adapter.py     # Real scope-enforced TCP service banner verifier
│   ├── manifests/                   # Version-pinned JSON manifests with SHA-256 digests
│   ├── compatibility/
│   │   └── host_probe.py            # Detects OS, CPU arch, binary availability, and container runtime
│   ├── policies/
│   │   └── scope_policy.py          # Strict IP/CIDR/domain scope and rate-limit enforcement
│   ├── runtime/
│   │   ├── amd64/
│   │   └── arm64/
│   ├── parsers/
│   └── tests/
├── desktop/                         # BYTEX Desktop Workstation (Next.js / React / TypeScript / Tailwind)
│   ├── package.json
│   └── src/                         # Live workstation UI connected to FastAPI /api/v1
└── bytex_mobile/                    # BYTEX Mobile Native-Integrated Flutter Application
    ├── pubspec.yaml
    ├── lib/                         # Full Section 18.2 modular architecture
    └── test/                        # Automated widget and unit tests
```

## 3. Database Architecture (26 Required Tables)

All 26 tables specified in Section 24 are implemented in SQLAlchemy (`backend/app/models.py`) and Alembic (`backend/alembic/versions/0001_initial_schema.py`):
1. `users`
2. `roles`
3. `user_roles`
4. `teams`
5. `team_members`
6. `clients`
7. `engagements`
8. `scopes`
9. `approvals`
10. `authorization_documents`
11. `tools`
12. `tool_versions`
13. `tool_adapters`
14. `runners`
15. `jobs`
16. `job_events`
17. `findings`
18. `artifacts`
19. `notifications`
20. `audit_logs` (append-only enforced via PostgreSQL trigger and SQLAlchemy ORM event listeners)
21. `devices`
22. `device_sessions`
23. `mobile_permissions`
24. `ai_sessions`
25. `ai_models`
26. `system_settings`
