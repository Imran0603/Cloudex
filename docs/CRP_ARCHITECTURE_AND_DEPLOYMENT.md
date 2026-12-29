# CloudeX Resource Pool (CRP) — Architecture & Deployment Guide

## 1. Existing Architecture Reuse
- **Authentication**: Reuses `verifyCallerIdentity` in `cloudflare-worker/src/index.js` (Firebase ID JWT + `X-CloudeX-Id` headers). Every `/api/crp/*` route validates caller identity before forwarding to `CrpCoordinatorDO` (or D1).
- **Database**:
  - **All 15 tables** defined in `cloudflare-worker/migrations/0001_crp_schema.sql`: `crp_providers`, `crp_accounts`, `crp_credentials`, `crp_resources`, `crp_quotas`, `crp_allocations`, `crp_reservations`, `crp_usage`, `crp_jobs`, `crp_job_logs`, `crp_workers`, `crp_containers`, `crp_container_images`, `crp_health`, `crp_audit_logs`.
  - Runs immediately on **Cloudflare Free-Tier Durable Object SQLite** (`CrpCoordinatorDO`), and optionally attaches **Cloudflare D1 (`CRP_DB`)** via `0001_crp_schema.sql`.
- **Encrypted Credentials**: Bound Cloudflare API tokens (up to **10 independent accounts**) and Local Docker Agent secrets are encrypted with **AES-256-GCM** using Web Crypto (`CRP_ENCRYPTION_KEY`) before saving in `crp_credentials`. Raw tokens are **never** stored in plaintext and **never** returned to the frontend.

## 2. Free-First Infrastructure Safeguards
- **Workers Free, D1 Free, Durable Objects SQLite, and Workers AI (10,000 Neurons/day)** are enabled by default.
- **Cloudflare Containers** require the **Workers Paid plan (\$5 USD/month minimum, NO free tier)** with 25 GiB-hours RAM / 375 vCPU-minutes / 200 GB-hours disk included monthly and 10ms overage billing. Therefore:
  - `wrangler.toml` does **not** activate `[[containers]]` automatically.
  - `crp_containers_adapter.js` blocks paid deployments unless `approvePaidDeployment === true` AND live Cloudflare subscription verification confirms `Workers Paid` eligibility.
  - See `cloudflare-worker/crp_containers.wrangler.example.toml` when ready to opt in.

## 3. Environment Variables & Secrets
### Cloudflare Worker (`cloudflare-worker/`)
- `CRP_ENCRYPTION_KEY`: 32+ char secret set via `npx wrangler secret put CRP_ENCRYPTION_KEY` (AES-256-GCM key for `crp_credentials`).
- `HF_BYTEX_TOKEN`: Existing Hugging Face write token secret.
- `FIREBASE_PROJECT_ID`: Existing Firebase token verification project ID.

### Local Docker Host Agent (`crp-docker-agent/`)
- `CRP_DOCKER_AGENT_SECRET`: Shared bearer secret (`X-Crp-Secret`) protecting `/health`, `/containers`, `/images`, and `/jobs/execute`.
- Trusted pinned images enforced on host:
  1. `python:3.12.8-slim`
  2. `node:22.12.0-alpine`
  3. `linuxserver/ffmpeg:version-7.0.2-cli`
  4. `linuxserver/libreoffice:24.8.2`
  5. `dpokidov/imagemagick:7.1.1-41-ubuntu`

## 4. Running the Local Docker Host Agent (Free-First)
```bash
cd crp-docker-agent
CRP_DOCKER_AGENT_SECRET="your-strong-secret" docker compose -f docker-compose.crp.yml up -d
```
Or expose locally via Python:
```bash
pip install -r crp-docker-agent/requirements.txt
CRP_DOCKER_AGENT_SECRET="your-strong-secret" uvicorn app:app --host 0.0.0.0 --port 7890
```
Then bind `http://localhost:7890` (or tunnel URL) inside **Profile -> CloudeX Resource Pool (CRP) -> Docker Manager**.
