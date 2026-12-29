# CloudeX System & Database Architecture Reference

This document is the authoritative long-term engineering reference for the **CloudeX** ecosystem: Flutter Mobile/Desktop client (`lib/`), Cloudflare Edge Gateway & Durable Objects (`cloudflare-worker/`), Multi-Tier SQLite/D1/Firestore Databases, 3-Dataset Hugging Face Git-LFS Cloud Storage, Media Streaming & FFmpeg ABR Pipeline, and Music Studio Search/Recommendation Engine.

---

## 1. High-Level System Topology

```mermaid
flowchart TD
    subgraph Client["CloudeX Flutter App & Web/PC Clients"]
        UI["Screens & Liquid Glass UI"]
        CS["CloudState + CloudOpQueue (WAL)"]
        LP["LocalVideoCacheProxy (HTTP 206)"]
        MS["WorldwideMusicService + Taste Engine"]
        AC["AccountService + SecureStorage"]
    end

    subgraph Edge["Cloudflare Worker Gateway (cloudex.bytex.work)"]
        GW["src/index.js Router + Bounded LRU Cache"]
        DO_MSG["MessengerHubDO (SQLite + WebSockets + Push)"]
        DO_CRP["CrpCoordinatorDO (15-Table CRP + 6-Table AI Vision)"]
        DO_PLAY["PlayArenaDO (Multiplayer Quiz/Game Rooms)"]
        WAI["Cloudflare Workers AI"]
    end

    subgraph CloudData["Identity, Cloud Storage & External Catalogs"]
        FB["Firebase Auth + Firestore (cloudex_users)"]
        HF_USER["User 3-Dataset HF Storage (Phone + PC + Vault)"]
        HF_SYS["Platform HF Datasets (Sharing / eLearning / OTA)"]
        CAT["Music Catalogs (Deezer / iTunes / JioSaavn / Audius / InnerTube)"]
    end

    AC <-->|"ID Token / Profile Sync"| FB
    AC <-->|"AES-256-GCM .pc_vault Recovery"| GW
    CS <-->|"NDJSON Atomic LFS Commits & Tree Sync"| HF_USER
    LP <-->|"Presigned CDN HTTP Range Streams"| HF_USER
    UI <-->|"REST + WebSocket"| GW
    GW <--> DO_MSG
    GW <--> DO_CRP
    GW <--> DO_PLAY
    GW <--> WAI
    GW <--> HF_SYS
    MS <--> CAT
```

---

## 2. User 3-Dataset Storage Architecture & Structural Auto-Discovery

Each CloudeX user's personal cloud storage is isolated across **three dedicated Hugging Face dataset repositories** owned by the user's Hugging Face token (`hf_...`):

| Role | Config Key | Visibility | Canonical Paths & Sentinel Files |
| :--- | :--- | :--- | :--- |
| **Phone / General Storage** | `hf_repo_id` (`phoneRepoId`) | Public (opaque `de<14-hex>` slug) | `photos/`, `videos/`, `music/`, `documents/`, `folders/<seg>/`, `albums/<seg>/`, `.trash/`, `.file_dates.json`, `.trash_index.json`, `.albums_index.json`, `.music_catalog.json` |
| **PC Cloud Disk** | `pc_repo_id` (`pcRepoId`) | Public (opaque `de<14-hex>` slug) | `.pc_devices.json`, `pc_sync/`, mounted Windows/macOS/Linux `npx cloudex login` sync workspace |
| **Private Vault** | `vault_repo_id` (`vaultRepoId`) | **Private** (`private: true`) | `.cloud_registry.json`, `.vault_meta.json`, `vault/photos/`, `vault/videos/`, `vault/folders/<seg>/`, `vault/albums/<seg>/`, `.enc` payloads |

### 2.1 Self-Healing 3-Dataset Auto-Discovery (`HfService.ensureThreeRandomDatasets`)

If Firestore profile sync fails, local storage is cleared, or a user logs in on a fresh device where only the Hugging Face API key (`hf_...`) is entered—even if that Hugging Face account owns dozens of unrelated ML/research datasets—CloudeX automatically recovers all three datasets without creating empty duplicates:

1. **Pass 1 — Registry Lookup (`O(1)` when `.cloud_registry.json` exists):**
   - Queries `/api/datasets?author=<username>&limit=500` with `Bearer <token>` so private datasets are included.
   - Prioritizes private opaque `de...` repositories and checks `.cloud_registry.json`, validating every referenced repo ID against `ownedIds`.
2. **Pass 2 — Parallel Structural Fingerprinting (`HfService.classifyThreeDatasetsFromMetadata`):**
   - Inspects recursive file trees (`/api/datasets/<id>/tree/main?recursive=true`) in parallel batches of 6.
   - **Vault Score:** `isPrivate` + `.cloud_registry.json` (`+220`) + `.vault_meta.json` (`+200`) + `vault/` or `.enc` files (`+140`) + opaque `de...` slug (`+80`).
   - **Phone Score:** `.file_dates.json` / `.trash_index.json` / `.albums_index.json` (`+140`) + CloudeX media folders (`+120 + 4×count`) + opaque `de...` slug (`+55`) + non-PC bonus (`+30`). Disambiguates pure PC repos (`mediaCount == 0 && pcScore >= 220`) so PC disks are never misclassified as Phone storage.
   - **PC Score:** `.pc_devices.json` or `pc_sync/` (`+220`) + opaque `de...` slug (`+55`).
3. **Pass 3 — Registry Self-Healing & Multi-Tier Credential Recovery:**
   - Writes the recovered `{ phoneRepoId, pcRepoId, vaultRepoId }` back into `<vaultRepoId>/.cloud_registry.json` and syncs them to Firestore (`cloudex_users/<uid>`) and `FlutterSecureStorage`.
   - On sign-in (`AccountService._mergeRestoredProfile`), CloudeX cascades through:
     1. **Firestore** (`cloudex_users/<uid>`)
     2. **Cloudflare Encrypted Vault** (`POST /pc/fetch-key` -> AES-256-GCM decrypted `.pc_vault/<uid>.json` authenticated with Firebase ID token & AAD = `uid`)
     3. **HF Token Structural Auto-Discovery** (`HfService.ensureThreeRandomDatasets`)

### 2.2 Lossless Collection Path Encoding (`HfService.collectionSegment`)

- Simple human-readable folder/album names without reserved characters (`_`, `/`, `\`, `%`) encode cleanly with underscores (`"ID Cards"` -> `"ID_Cards"`).
- Complex names containing underscores or special symbols encode losslessly with the `v2-` percent-encoded prefix (`"My_Work/2026"` -> `"v2-My_Work%2F2026"`), decoded symmetrically in `CloudFile._decodeCollectionSegment`.

---

## 3. Cloud Sync Engine & Optimistic Write-Ahead Queue (`CloudOpQueue`)

Moving, copying, and deleting files in Git-LFS backed repositories must feel instantaneous (`0 ms` UI latency) and survive app closes, flaky 4G connections, and partial retries without files "snapping back" or duplicating.

### 3.1 Architecture of `CloudOpQueue` (`lib/services/cloud_op_queue.dart`)

1. **Persistent WAL (`pending_cloud_ops_v2` in `SharedPreferences`):**
   - Every move, rename, copy, trash/delete, or cross-repo Vault transfer is persisted to disk **before** mutating UI state or firing network calls.
2. **Optimistic Tree Overlay (`applyOverlay`):**
   - Whenever `CloudState` refreshes the file tree from Hugging Face, `CloudOpQueue.applyOverlay` re-applies all in-flight pending mutations on top of the fetched tree (`deletedIds`, same-repo `oldPath -> newPath` rewrites, cross-repo removals/injections, and `copy` clones). Files never flicker or snap back while commits propagate.
3. **Non-Adjacent Conflict-Free Batch Coalescing (`_collectCompatibleBatch`):**
   - Coalesces compatible pending operations across the queue (even when interleaved with independent operations, provided touched `(repoId, path)` keys do not intersect skipped earlier operations) into **one atomic Hugging Face NDJSON commit**.
4. **Idempotent Pre-Flight Path Verification (`HfService.moveFilesBatch` & `deleteFilesBatch`):**
   - Queries `/api/datasets/<repo>/paths-info/main` first.
   - Already-deleted paths or already-moved `(oldPath absent, newPath present)` pairs are treated as succeeded instead of causing HTTP `400`/`404` commit failures on retry.
5. **0-Byte Cross-Repo LFS Pointer Move & Copy (`transferFilesBatchBetweenRepos` / `copyFilesBatchBetweenRepos`):**
   - Reads `(oid, size)` SHA-256 LFS pointers from `sourceRepoId` and commits `lfsFile` pointers directly to `targetRepoId` in ~1.2 seconds with **0 bytes of media re-uploaded**, falling back to streaming download + upload only if HF storage lacks deduplicated blob linkage.
   - Routine deletes/moves set `purgeGitHistory: false` so `super-squash` never races active directory reads; history squashing runs only on explicit permanent purge actions.

---

## 4. Database Schemas & Edge State (`cloudflare-worker/`)

### 4.1 Firebase Firestore & Encrypted PC/Account Vault

- **Firestore Collection `cloudex_users/{uid}`:**
  - Fields: `uid`, `username`, `email`, `phone`, `photoUrl`, `hfToken`, `hfRepoId`, `hfPcRepoId`, `hfVaultRepoId`, `hfSharingRepoId`, `updatedAt`.
- **Cloudflare Encrypted Credential Vault (`.pc_vault/{uid}.json` in `HF_SHARING_REPO`):**
  - Encrypted at the Cloudflare Worker edge using WebCrypto **AES-256-GCM** (`derivePcVaultKey` via SHA-256 of `PC_VAULT_MASTER_KEY`, random 96-bit IV, and Additional Authenticated Data `AAD = uid`).
  - Accessed strictly via `POST /pc/sync-key` and `POST /pc/fetch-key` after cryptographic verification of the caller's Firebase ID Token (`verifyFirebaseIdToken`). Never cached in Worker `MEMORY_CACHE`.

### 4.2 CloudeX Resource Pool (CRP) Schema (`migrations/0001_crp_schema.sql`)

Managed inside `CrpCoordinatorDO` SQLite / Cloudflare D1 (15 normalized tables with `PRAGMA foreign_keys = ON`):

| # | Table | Primary Key | Responsibility |
| :- | :--- | :--- | :--- |
| 1 | `crp_providers` | `id` | Registered compute providers (`cloudflare_account`, `docker_host`, `cloudflare_containers`), health & free-tier flags |
| 2 | `crp_accounts` | `id` | Bound Cloudflare accounts (up to 10/owner) with independent D1, Workers AI, and Container eligibility |
| 3 | `crp_credentials` | `id` | AES-256-GCM encrypted provider tokens (`iv_b64`, `ciphertext_b64`, `key_version`); never returned to clients |
| 4 | `crp_resources` | `id` | Per-provider resource capacities (`cpu`, `ram`, `ai_inference`, `video_processing`, etc.) |
| 5 | `crp_quotas` | `id` | Fixed per-provider quota caps, `used_amount`, `reserved_amount`, `reset_period`, `hard_stop` |
| 6 | `crp_allocations` | `id` | Concurrency, CPU millicore, RAM MB, and priority tier limits per workload type |
| 7 | `crp_reservations` | `id` | Two-phase pre-execution quota reservations (`reserved` -> `committed` / `released`) |
| 8 | `crp_usage` | `id` | Append-only historical resource consumption ledger indexed by `(provider_id, recorded_at DESC)` |
| 9 | `crp_jobs` | `id` | Distributed job lifecycle (`VIDEO_TRANSCODING`, `DOCUMENT_CONVERSION`, `AI_INFERENCE`, etc.) with `idempotency_key` |
| 10 | `crp_job_logs` | `id` | Ordered per-job execution telemetry logs |
| 11 | `crp_workers` | `id` | Worker script deployments & daily request counters |
| 12 | `crp_containers` | `id` | Non-root (`65534:65534`) isolated Docker / Cloudflare Container runtime instances |
| 13 | `crp_container_images` | `id` | Pinned trusted workload images (`ffmpeg`, `python`, `nodejs`, `libreoffice`, `imagemagick`) |
| 14 | `crp_health` | `id` | Provider latency & health heartbeat records |
| 15 | `crp_audit_logs` | `id` | Tamper-evident security & administrative action audit trail |

### 4.3 AI Vision Schema (`migrations/0002_ai_vision_schema.sql`)

| Table | Primary Key | Responsibility |
| :--- | :--- | :--- |
| `ai_vision_settings` | `owner_id` | Per-user model, quality profile (`FAST`/`BALANCED`/`HIGH_DETAIL`), upload caps, and daily neuron limit (`10000`) |
| `ai_vision_models_cache` | `model_id` | Verified vision model catalog and request schema kind |
| `ai_vision_cache` | `cache_key` | Content-hash deduplication cache tracking `neurons_saved` and `hit_count` |
| `ai_vision_history` | `id` | Per-user OCR/Analyze/Compare execution history & token/neuron metrics |
| `ai_vision_queue` | `id` | Deferred vision jobs queued when free-tier daily neurons are exhausted |
| `ai_vision_rate_limits` | `owner_id` | Sliding-window request rate limiter |

### 4.4 Real-Time Durable Objects & Platform Datasets

- **`MessengerHubDO` (`src/messenger_do.js`):** SQLite-backed real-time chat rooms, presence, signaling, FCM HTTP v1 Android push dispatch, and RFC 8291 Web Push VAPID notifications.
- **`PlayArenaDO` (`src/play_arena_do.js`):** Low-latency multiplayer eLearning quiz arena state machine.
- **eLearning Multi-Tenant Isolation (`src/learn_api.js` on `HF_LEARN_REPO`):**
  - All users share the platform `HF_LEARN_REPO` embedded in Cloudflare Worker secrets without exposing any HF token to clients.
  - Every user's generated `.btx` packages and courses are strictly partitioned by authenticated `ownerId` (`uid`), supporting **Private**, **Join-Code / QR (`CDX-XXXX-XXXX`)**, and **Public Subject** visibility modes.
- **Edge Cache Hygiene (`src/index.js`):**
  - `MEMORY_CACHE` is a bounded TTL LRU (`250` entries max, `30s` TTL) that bypasses `.pc_vault/*`, refreshes on `hfCommitFile`, and invalidates immediately on `hfDeleteFile`.

---

## 5. Low-Bandwidth Video Streaming & FFmpeg Multi-Resolution Pipeline

### 5.1 Why Direct HF CDN Plays Smoothly & How `LocalVideoCacheProxy` Matches It

1. **Presigned CDN Resolution (`HfService.getDirectMediaUrl`):**
   - Resolves `huggingface.co/datasets/.../resolve/main/<path>` with `followRedirects = false` once and caches the direct CloudFront/S3 presigned URL for 15 minutes (stripping the `Authorization` header on AWS URLs to avoid S3 `400 InvalidArgument` errors).
2. **Bandwidth-Yielding Range Proxy (`lib/services/local_video_cache_proxy.dart`):**
   - Serves `http://127.0.0.1:<ephemeral>/video?id=...` with full `Accept-Ranges: bytes` and `HTTP 206 Partial Content` support, storing `512 KB` chunks on disk so instant backward/forward seeking never re-downloads watched ranges and auto-purges temporary cache when the video closes.
   - **Critical Slow-Line Optimization:** Uses a single `512 KB` background prefetch worker that waits `2.5s` after playback starts and yields for `1.8s` (`lastActivePlaybackAt`) whenever ExoPlayer actively reads or seeks, with a `300ms` lock wait and immediate `request.response.flush()`. Background prefetch never competes with ExoPlayer's live playback socket on unstable 3G/4G connections.
3. **Post-Upload FFmpeg Multi-Resolution Transcoding (`lib/widgets/ffmpeg_resolution_sheet.dart`):**
   - After video upload in Home or Library, users can queue `1080p`, `720p`, `480p`, and `360p` renditions via `CrpService.instance.submitJob(jobType: CrpJobType.videoTranscoding, ...)` for adaptive low-bandwidth playback.

---

## 6. Music Studio Architecture (`WorldwideMusicService` & `MusicStudioScreen`)

 CloudeX separates **Library -> Music** (`widget.initialTab == 2`, original `_buildCloudeXOledLibrary` for user-uploaded cloud audio & `.btxm` packages) from **Music Studio** (`widget.initialTab == 0`, Apple Music 5-tab worldwide streaming & cloud studio).

### 6.1 Search Intent, Canonical Deduplication & Popularity Ranking

`WorldwideMusicService.searchWorldwide` queries **Deezer**, **Apple iTunes (MY + US)**, **JioSaavn**, **Audius**, and **iTunes Artist/Album Catalogs** in parallel and runs `deduplicateAndRankResults`:

1. **Canonical Deduplication:**
   - Normalizes `(canonicalBaseTitle, primaryArtistKey, variantTag)` by stripping `(Official Audio)`, `[Remastered]`, `- Single`, and `feat./ft.` suffixes while keeping intentional variants (`remix`, `live`, `acoustic`, `slowed`) separate from `'original'`.
   - Merges duplicate tracks across providers: retains the cleanest high-resolution (`600x600`) metadata from Apple/Deezer, boosts `popularityScore` via cross-provider consensus (`+160` per corroborating catalog), and attaches verified full-length `directFullStreamUrl` when duration matches within `<= 12s`.
2. **Artist Intent vs Song Title Intent:**
   - **Artist Intent** (e.g., `"Siti Nurhaliza"`, `"Jay Chou"`, `"The Weeknd"`): Places the matching Artist profile card at the top, immediately followed by that artist's most popular original songs sorted by listener popularity, then their albums.
   - **Song Title Intent** (e.g., `"Blinding Lights"`, `"Bukan Cinta Biasa"`): Combines title match relevance with global listener `popularityScore` (`Deezer rank` + storefront rank + user artist affinity) while heavily penalizing karaoke, tribute, ringtone, and cover uploads (`-2200`) unless explicitly requested. Famous original recordings always appear at the top.

### 6.2 Strict Audio & Time-Synced Lyrics Verification

To prevent playing a wrong song or displaying mismatched lyrics:
- **JioSaavn Resolver (`_resolveViaJioSaavn`):** Requires exact canonical base title (or `>= 85%` full-word overlap with matching variant tag), primary artist word-boundary match, and `|durationDelta| <= 10s`.
- **YouTube InnerTube Resolver (`selectVerifiedInnerTubeVideoId`):** Recursively parses structured `videoRenderer` / `compactVideoRenderer` objects (never raw regex first-match!), verifying canonical title tokens, artist/channel ownership (prioritizing `<Artist> - Topic` official audio & VEVO), rejecting covers/karaoke/1-hour loops, and enforcing `|durationDelta| <= 28s`. If no candidate passes verification, falls back cleanly to the verified provider preview rather than playing an unrelated track.
- **Lyrics Resolver (`fetchLyrics`):** Queries `AiEnhancedLrcService` using cleaned canonical title, primary artist, and `durationSec`, caching under `v2_<canonicalTitle>_<primaryArtist>`.

### 6.3 Personalized Recommendation Playlists (`buildRecommendedPlaylists`)

- Tracks user search intents (`recordSearchQuery`) and track plays/favorites (`recordTrackPlay`) in `SharedPreferences` (`discover_taste_profile_v1`), maintaining weighted **Artist Affinity** and **Style/Region Affinity** (`malay`, `cpop`, `kpop`, `indo`, `jpop`, `hiphop`, `chill`, `classics`, `pop`).
- Dynamically synthesizes personalized playlists (**"Your Daily Rotation"**, **"<Top Artist> Mix"**, and top style mixes such as **"Malay Pop For You"** or **"Mandopop & C-Pop Mix"**) rendered in **"Recommended For You"** / **"Made For Your Taste"** carousels.

---

## 7. Build, Verification & OTA Release Operations

1. **Static Analysis & Automated Tests:**
   ```powershell
   D:\flutter\bin\dart.bat analyze lib
   D:\flutter\bin\flutter.bat test
   node --check cloudflare-worker\src\index.js
   ```
2. **Version Bump Locations (must stay synchronized):**
   - `pubspec.yaml` -> `version: X.Y.Z+BUILD`
   - `lib/services/ota_update_service.dart` -> fallback version constants if applicable
   - `tool/publish_ota.dart` -> release notes summary
3. **Release APK Build & Hugging Face OTA Publish:**
   ```powershell
   D:\flutter\bin\flutter.bat build apk --release
   D:\flutter\bin\dart.bat run tool\publish_ota.dart
   ```
   `publish_ota.dart` uploads the signed release APK + `version.json` manifest (with SHA-256 digest, version code, and changelog) to the OTA dataset repository consumed by `OtaUpdateService`.

---

## 8. Million-User Scale & Edge Resilience Architecture (v1.0.84 / Gateway v1.5.0)

1. **Cryptographic Edge Authentication & Automatic Token Refresh:**
   - `cloudflare-worker/src/index.js` verifies Google Firebase ID tokens cryptographically using RSASSA-PKCS1-v1_5 (`RS256`) against Google's JWK set (`securetoken@system.gserviceaccount.com`, cached in isolate RAM for 50 minutes with single-flight coalescing), plus HMAC-SHA256 signed gateway session tokens (`cdx_sess_v1.<payload>.<hmac>`) for email/phone/BYTEX directory sessions.
   - `BackendGatewayService.ensureFreshIdToken()` inspects JWT `exp` claims and refreshes expiring tokens (`< 300s` remaining) via `securetoken.googleapis.com/v1/token` using a single-flight `Completer` so concurrent API calls share one refresh request.
2. **Single-Flight Request Coalescing, SWR Edge Caching & Atomic Batch Commits:**
   - `hfReadTextCached` / `hfReadJson` coalesce concurrent isolate reads via `INFLIGHT_READS` and serve `stale-while-revalidate` (`SWR`) entries while refreshing asynchronously.
   - `/api/ota/version`, `/api/ota/history`, and `/api/ota/ui-config` use `15s-30s` fresh + `120s-300s` SWR edge cache over `/resolve/main/`, preventing Hugging Face `HTTP 429` read storms during million-device OTA checks.
   - `hfCommitBatch` packs multi-file writes/deletes (`/auth/signup`, `/auth/phone/verify-otp`, `/shares/upload`, lecturer approvals) into a single atomic NDJSON commit with jittered exponential backoff.
3. **`O(log N)` SQLite User Directory & Durable Offline Chat Outbox:**
   - `/auth/signup`, `/auth/signin`, `/auth/phone/verify-otp`, and `/users/register` write through to `MessengerHubDO` SQLite (`users_presence` indexed by `idx_users_username` and `idx_users_display`), replacing sequential HF file scans with `< 2 ms` prefix-ranked SQLite queries.
   - `MessengerHubDO` deduplicates `/messages/send` by `id` / `clientMessageId` and prunes stale `active_calls`, `bot_updates`, and expired `smart_invites`.
   - `MessengerService` persists outgoing payloads in `cdx_messenger_outbox_v1` (`SharedPreferences`) and flushes FIFO upon WebSocket reconnect.
4. **256-Bucket Sharded eLearning Profiles & Mastery Sync:**
   - Learner onboarding profiles and cross-device mastery records (`GET/POST /api/learn/mastery/sync`) shard across `learn/users/profiles/<shard2>/<uid>.json` and `learn/users/mastery/<shard2>/<uid>.json` (FNV-1a 2-hex-digit hash), eliminating global `roles.json` Git write contention while preserving backward-compatible fallback reads.
5. **Self-Healing `CloudOpQueue`, Music Edge Catalog & Gapless Pre-Resolver:**
   - `CloudOpQueue` uses jittered exponential backoff, dead-letter poison protection (`maxDeadLetterRetries = 12`), and remote convergence checks (`isBatchAlreadyConverged` via `HfService.checkFileExists`) so already-applied moves/deletes self-heal cleanly.
   - `/api/music/catalog` caches regional Apple Music storefront charts at the Cloudflare edge (`15m` fresh + `60m` SWR), and `WorldwideMusicService.prefetchUpcomingTracks` pre-resolves verified full-length audio streams for the next 2 queued tracks (`0 ms` Next-song transition).
   - `SystemDiagnosticsScreen` (reachable from `ProfileScreen`) exposes real measured gateway RTT, SWR hit ratio, token TTL, 3-Dataset HEAD SHAs, and 1-tap queue flush controls.
