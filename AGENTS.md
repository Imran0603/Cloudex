<!-- antislop:start -->
## antislop
For UI, copy, people, mobile layout, or code comments work, read these installed skill files directly (use these paths even if a same-named global skill exists):
- Core filter, always on: `antislop`: `.agents/skills/antislop/SKILL.md`
- UI / visual: `antislop-ui`: `.agents/skills/antislop-ui/SKILL.md`
- Copy & text: `antislop-copywriting`: `.agents/skills/antislop-copywriting/SKILL.md`
- People: `antislop-human`: `.agents/skills/antislop-human/SKILL.md`
- Mobile / responsive: `antislop-layoutmobile`: `.agents/skills/antislop-layoutmobile/SKILL.md`
- Code comments: `antislop-code`: `.agents/skills/antislop-code/SKILL.md`

Before starting, follow the core's "Two Usage Modes" section in strict order: explicit session instruction first, then global preference, then ask. A session instruction always wins. For a resolved mode, say `antislop active: <mode> (session override).` or `antislop active: <mode> (global preference).` once before presenting findings or making edits, using the actual mode and source. Acknowledging the user's request without naming the source does not replace this notice.
Only an explicit choice of antislop during or after selects a session mode. A request to review, audit, or avoid file edits does not select a mode; read the global preference in that case. Another skill's mode does not select antislop's mode.
<!-- antislop:end -->

## CloudeX Ecosystem Workflows & Architecture (Read First)
Before modifying any feature in this repository, read [`docs/CLOUDEX_ECOSYSTEM_WORKFLOWS.md`](docs/CLOUDEX_ECOSYSTEM_WORKFLOWS.md) for the complete architecture, file map, invariants, and release workflow covering:
- **Core App & Adaptive Performance:** Android package `com.bytex.cloudex`, `DevicePerformanceService` (RAM/CPU/GPU + live `FrameTiming` + `onTrimMemory`), `LiquidGlassShader` (`high`/`balanced`/`lite`).
- **Cloud Files:** 100% Hugging Face self-contained virtual catalog (`index/catalog.json.gz`), SQLite mirror, lazy-load thumbnails, Private Vault & Trash search exclusion, Google Drive import, Telegram private download.
- **CloudeX Chat:** Real-time WebSocket messenger, WebRTC calls, native Android `CloudexCallAndChatNotifier.kt` (active-thread foreground suppression + `MessagingStyle` unread stacking).
- **CloudeX Learn:** Winding Snake Road, 5-Round Independent Quiz Pools, BTX v1.0 & BTX Creator Prompt v7.3.3.
- **Music Studio:** ExoPlayer + HyperOS Super Island, thermal-safe `72x128` real-cover fluid backdrop, synced lyrics, DJ mixing, unlimited radio.
- **Settings, AI Core & Task:** Centralized multi-provider AI Core, CloudeX Task, Account/Telegram session settings.
- **Web Apps & Cloudflare Worker Gateway:** `cloudflare-worker/` (`https://cloudex.bytex.work` & `https://cloudearn.bytex.work`, Durable Objects, Workers AI `/api/learn/ai-teacher`, Static Assets `cloudflare-worker/public/`, auto-deployed via `.github/workflows/deploy_cloudflare_worker.yml` using `CF_TOKEN`), plus standalone web apps in `web-apps/` (`cloudearn/` 1:1 standalone web on `cloudearn.bytex.work` with OpenSearch + dynamic sitemap, `cloudex/`, `cloudhat/`, `shared/`) and Flutter Web (`web/`).
- **CI/CD & OTA Releases:** Bump `pubspec.yaml`, `lib/services/ota_update_service.dart`, and `tool/publish_ota.dart`; GitHub Actions workflow `.github/workflows/build_and_publish_android_ota.yml` builds `com.bytex.cloudex` APK and publishes OTA via `${{ secrets.HF_TOKEN }}`.

### Mandatory Post-Edit Repo Update & Zero-Touch GitHub Actions CI/CD Rule (For All Cloud AI Agents)
All 3 production secrets are already configured in **GitHub Repository Secrets** (`Imran0603/Cloudex -> Settings -> Secrets -> Actions`):
- **`HF_TOKEN`**: Hugging Face write token for OTA dataset `6002-30-90/8472916304` (used automatically by `.github/workflows/build_and_publish_android_ota.yml` via `dart run tool/publish_ota.dart`).
- **`ANDROID_DEBUG_KEYSTORE_B64`**: Base64 of the shared Android signing keystore (restored automatically to `~/.android/debug.keystore` by GitHub Actions so every APK keeps the exact same signature as existing `com.bytex.cloudex` installs).
- **`CF_TOKEN`**: Cloudflare API token (used automatically by `.github/workflows/deploy_cloudflare_worker.yml` as `CLOUDFLARE_API_TOKEN` to deploy `cloudflare-worker/` to `https://cloudex.bytex.work`).

**Important:** Cloud AI VMs do NOT hold these secrets directly — **GitHub Actions executes all signed APK builds, OTA publishes, and Cloudflare Worker deploys automatically when you push to `main`!**

After making any code change, feature addition, or bug fix in `Imran0603/Cloudex`:
1. **Always update `docs/CLOUDEX_ECOSYSTEM_WORKFLOWS.md`** (and this `AGENTS.md` summary if top-level architecture changes) to reflect all newly added, modified, or removed files and workflows so the repository documentation never goes stale.
2. **Verify locally in the VM:** Run `dart analyze --no-fatal-warnings` on touched files and relevant `flutter test` suites.
3. **For Flutter/Android app releases:** Bump all 3 version files (`pubspec.yaml`, `lib/services/ota_update_service.dart`, `tool/publish_ota.dart`). Pushing the bumped `pubspec.yaml` to `main` **automatically triggers** `.github/workflows/build_and_publish_android_ota.yml` (which restores `ANDROID_DEBUG_KEYSTORE_B64`, builds `com.bytex.cloudex` APK, publishes OTA + Smart Delta + FCM Push via `HF_TOKEN`, and commits updated `version.json` & `versions_history.json` back to `main`).
4. **For Cloudflare Worker & Standalone Web changes (`cloudflare-worker/**` or `web-apps/**`):** Pushing to `main` **automatically triggers** `.github/workflows/deploy_cloudflare_worker.yml` using `CF_TOKEN` (deploys both `cloudex.bytex.work` and `cloudearn.bytex.work`).
5. **Always commit and push the updated files back to `Imran0603/Cloudex` (`main`)** cleanly. Never commit secrets (`hf_token.txt`, `.env`, `*.keystore`, `*.jks`) or large binaries (`*.apk`, `*.cdxpatch`).
