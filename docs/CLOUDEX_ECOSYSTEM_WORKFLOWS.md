# CloudeX Ecosystem — Complete App Workflows & Engineering Reference

This document is the authoritative architectural and workflow map for the entire **CloudeX** Flutter + Android + Cloudflare Worker ecosystem. Any Cloud AI or developer editing `Imran0603/Cloudex` should read this guide first before making changes.

---

## 1. Core App Identity, Runtime & Performance Architecture

- **Android Package ID / Namespace:** `com.bytex.cloudex` (registered in Firebase project `cloudex-bytex` via `android/app/google-services.json`).
- **MethodChannels / EventChannels:** All native channels use the `com.bytex.cloudex/*` prefix (`audio_player`, `audio_events`, `btx_intent`, `gpu_transcoder`, `gpu_transcoder_events`, `telegram_web`, `youtube_webview`).
- **App Entry & Startup:** `lib/main.dart`
  - Initializes `DevicePerformanceService.instance.initialize()` first, then restores local state in parallel (`LiquidGlassShader.init`, `CloudState.init(syncRemote: false)`, `AppearanceService`, `AccountService`) so Frame 1 renders immediately without network blocking.
  - Defers remote sync, background upload init, messenger socket, and OTA checks until `addPostFrameCallback`.
- **Adaptive Hardware & Live FPS Performance Engine (`lib/services/device_performance_service.dart` + `MainActivity.kt`):**
  - Native Android probes real **GPU renderer** (`EGL14` + `GLES20.GL_RENDERER`), **CPU max clock** (`/sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_max_freq`), **CPU cores**, **RAM + `memoryClass`**, and **`MEDIA_PERFORMANCE_CLASS`**.
  - **Decoupled Budgets:**
    - **RAM Budget** (`imageCacheMaxBytes`, `imageCacheMaxCount`, `maxConcurrentThumbnails`) is strictly governed by physical RAM + live memory pressure (`WidgetsBindingObserver.didHaveMemoryPressure` + native `onTrimMemory`).
    - **GPU Render Tier** (`DeviceRenderTier.high` / `balanced` / `lite`) is governed by GPU + CPU score + live `SchedulerBinding.addTimingsCallback` frame-time telemetry.
  - **Liquid Glass Integration (`lib/widgets/liquid_glass.dart`):**
    - `high`: Full Impeller GLSL optical refraction shader (`shaders/liquid_glass.frag`) + blur.
    - `balanced`: Single-pass `BackdropFilter` blur capped at `sigma <= 10.0` (skips GLSL shader pass).
    - `lite`: Zero `BackdropFilter` / zero GLSL offscreen blur passes (renders crisp translucent frosted `DecoratedBox` for 60fps on weak GPUs and zero OOM force-close).

---

## 2. Cloud Files Workflow (100% Hugging Face Self-Contained Virtual File System)

- **Core Services:**
  - `lib/services/hf_virtual_catalog_service.dart`: Self-contained virtual file system stored inside each user's own Hugging Face dataset (zero central Cloudflare D1 storage limit, $0 server cost).
  - `lib/services/hf_service.dart`: Hugging Face dataset API client (tree listing without `?expand=true` to avoid 20s timeouts, opaque dataset ID regex `^d[0-9a-f]{12,20}$`, internal system path filtering including `index/`).
  - `lib/services/cloud_index_db_service.dart`: Local SQLite mirror (`cloudex_file_index_v2.db`) for instant offline/cold-start listing.
  - `lib/services/cloud_state.dart`: Central state manager for active files, folders, albums, trash, favorites, and Private Vault.
- **Storage Layout Inside User's HF Dataset:**
  - Physical files are organized by media type: `storage/{photos,videos,audio,documents,other}/`.
  - Virtual metadata catalog is stored as compact gzipped JSON at `index/catalog.json.gz` (decoded in a background isolate via `compute`).
  - Move, rename, copy, trash, and favorite operations update the virtual catalog + `.trash_index.json` + `.favorites_index.json` without re-uploading raw media.
- **Fast Cross-Device Login & Lazy Loading Invariants:**
  - New device login hydrates `index/catalog.json.gz` in `<1s` before running any full tree scan.
  - Legacy `Photos/Metadata/*.json` hydration runs `unawaited` in the background after UI renders (never blocks startup).
  - Video thumbnails (`lib/services/video_metadata_service.dart`) are **100% lazy-loaded on demand** (do not re-introduce bulk startup prewarm loops).
- **Global Search & Privacy Rules (`lib/screens/global_search_screen.dart`):**
  - Search understands folders and albums distinctly.
  - Files inside **Private Vault** and **Deleted/Trash** files MUST NEVER appear in global search results.
- **External Imports & Media Downloads:**
  - **Google Drive (`lib/screens/google_drive_import_screen.dart`):** Full-screen preview and multi-select before importing into CloudeX.
  - **Telegram Private Links (`lib/services/telegram_session_service.dart`, `TelegramWebActivity.kt`, `TelegramHeadlessDownloader.kt`):** One-time in-app Telegram login with direct headless private download and logout option in Account Settings.
  - **On-Device GPU Video Transcoder (`lib/services/gpu_video_transcoder_service.dart`, `GpuVideoTranscoder.kt`):** Uses Android Media3 Transformer + MediaCodec hardware GPU on the user's device (no Docker required).

---

## 3. CloudeX Chat (Messenger & Calls) Workflow

- **Core Services & Screens:**
  - `lib/services/messenger_service.dart`: Real-time WebSocket chat, offline FIFO outbox (`cdx_messenger_outbox_v1`), media chunk streaming, typing indicators, starred messages, groups, and active open thread tracking (`setActiveOpenThread`).
  - `lib/screens/friends_sharing_screen.dart` & `lib/screens/chat_conversation_screen.dart`: Chat inbox, conversation view, rich embeds (`lib/widgets/chat_rich_embeds.dart`), attachments (`lib/widgets/messenger_attachment_sheets.dart`).
  - `lib/services/webrtc_call_service.dart`, `lib/screens/webrtc_call_screen.dart`, `CloudexTelecomConnectionService.kt`: Voice & video WebRTC calls with native Android incoming call UI (`NotificationCompat.CallStyle.forIncomingCall`).
- **Native Android Notification Engine (`CloudexFcmService.kt` + `CloudexCallAndChatNotifier.kt` + `MainActivity.kt`):**
  - **Active-Thread Suppression:** `MainActivity.onResume()` / `onPause()` updates `@Volatile appInForeground`, and `MessengerService.setActiveOpenThread(threadId)` updates `@Volatile activeOpenThreadId`. Incoming FCM or local notifications for the currently viewed thread are suppressed while the app is in foreground, and resume normally when the app is minimized.
  - **Unread Message Stacking (`NotificationCompat.MessagingStyle`):** Stores up to 12 unread messages per thread in `cloudex_chat_notif_state_v1` SharedPreferences (with 4-second duplicate-burst protection) and displays all unread messages in chronological order. Cleared automatically when opening the thread, tapping **Mark as Read**, or sending an **Inline Reply**.

---

## 4. CloudeX Learn (eLearning & BTX Ecosystem) Workflow

- **Core Screens & Engines:**
  - `lib/screens/learning_hub_screen.dart`, `lib/screens/learn_play_screen.dart`, `lib/screens/btx_studio_screen.dart`, `lib/screens/learn_math_labs_screen.dart`, `lib/screens/learn_simulators_screen.dart`, `lib/screens/learn_codelab_studio_screen.dart`, `lib/screens/learn_analytics_screen.dart`.
- **Winding Snake Road & Five-Round Independent Mastery:**
  - Structure: `Subtopic N.k -> Round 1 (Foundation) -> Round 2 (Conceptual) -> Round 3 (Application) -> Round 4 (Analysis) -> Round 5 (Mastery) -> Subtopic Mastery -> Chapter N Test`.
  - Every round has its own **independent question pool** (no cumulative copying from earlier rounds), with spaced-review questions from earlier subtopics (Subtopic 2 onward).
- **BTX Format (`BTX v1.0`) & BTX Creator Prompt `v7.3.3`:**
  - Package structure: `manifest.json` (`format: "BTX"`, `formatVersion: "1.0"`) + `course.json` inside `.btx`/`.zip`.
  - Includes Universal AI Compatibility Layer, Source Fidelity Engine, Pure KaTeX Math Lock, 5-Step Mathematical Verification, Natural Malaysian Academic Language (`en` + `ms`), Intelligent Question Quantity Engine (minimum 8 genuinely diverse questions per round, anti-duplication), and Ask AI Teacher.

---

## 5. CloudeX Music Studio Workflow

- **Core Files:**
  - `lib/screens/music_studio_screen.dart`, `lib/widgets/now_playing_sheet.dart`, `lib/services/bytex_audio_playback_service.dart`, `BytexMediaSessionService.kt`, `SubwooferAudioProcessor.kt`, `AiVocalPreProcessor.kt`, `MusicBeatSyncController.kt`.
- **Playback & System Integration:**
  - Uses native ExoPlayer (`Media3`) with MediaSession & HyperOS Super Island support.
  - Tapping the media notification opens the active music player sheet directly without duplicating routes.
  - Swiping away the mini floating capsule stops playback across the entire system including Super Island.
  - Supports DJ crossfade mixing, unlimited radio streaming, favorites toggle (white star), previous/next, and +/-10s skip controls.
- **Thermal-Safe Authentic Real-Cover Fluid Backdrop:**
  - Extracts a cached `64x64` `ui.Image` from the real album cover and renders slow, smooth, cloud-like motion on a low-resolution `72x128` offscreen backdrop to preserve authentic cover colors without overheating the GPU.
- **Synced Lyrics Engine:**
  - Smooth active-line transitions, `(...)` instrumental countdown (for gaps >= 11s, fading dot-by-dot in the last 3s, hidden when paused), auto-hiding player controls when scrolling lyrics (reappearing smoothly on scroll), and accurate "Back to current lyrics" indicator.

---

## 6. CloudeX Settings, AI Core & Task Workflow

- **CloudeX AI Core (`packages/` & `lib/services/`):**
  - Centralized multi-provider AI infrastructure (Google Gemini, OpenAI, Anthropic, Groq, OpenRouter, Ollama, custom OpenAI-compatible endpoints) shared across Cloud, Learn, Chat, and Task.
  - Includes encrypted credential vault, provider/model capability registry, intelligent model router, automatic fallback, and token/cost usage dashboard.
  - Legacy standalone AI Vision settings were consolidated into AI Core.
- **CloudeX Task & Home Screen Layout (`lib/screens/home_screen.dart`):**
  - Home screen replaces Docs with PC button and places **Tasks** in the former PC slot.
- **Settings & Account (`lib/screens/profile_screen.dart`, `lib/screens/version_history_screen.dart`):**
  - Account management, Telegram login/logout, Appearance (Light/Dark), AI Core provider settings, Performance tier telemetry, and OTA Updates / Version History.

---

## 7. Automated Build, Test & OTA Release Workflow (For Cloud AI & GitHub Actions)

### Version Bump Checklist (Always update all 3 files together)
1. `pubspec.yaml` (`version: X.Y.Z+BUILD`)
2. `lib/services/ota_update_service.dart` (`_cachedVersionCode` and `_cachedVersionName`)
3. `tool/publish_ota.dart` (`_currentReleaseNotes`)

### Verification Commands
```bash
dart analyze --no-fatal-warnings lib/
flutter test test/device_performance_service_test.dart test/hf_virtual_catalog_test.dart
flutter build apk --release
```

### Automated Cloud Build & OTA Publish (Cloud VM & GitHub Actions)

#### A. Cloud VM Environment (Primary AI Cloud Build & OTA Execution)
When a Cloud AI runs inside the user's Cloud VM with `HF_TOKEN` and Cloudflare credentials configured:
1. **APK Signing Keystore Consistency (`~/.android/debug.keystore`):**
   - `android/app/build.gradle.kts` signs release APKs with `signingConfigs.getByName("debug")` (`~/.android/debug.keystore`).
   - Android **rejects OTA upgrades** if the new APK's signing certificate differs from the installed `com.bytex.cloudex` APK.
   - Before running `flutter build apk --release` on a fresh Cloud VM, verify `~/.android/debug.keystore` matches the project's shared signing keystore (restore it from `ANDROID_DEBUG_KEYSTORE_B64` if provided in the VM environment: `mkdir -p ~/.android && printf '%s' "$ANDROID_DEBUG_KEYSTORE_B64" | base64 -d > ~/.android/debug.keystore`). Never commit any `.keystore` or `.jks` file to git.
2. **Direct Cloud VM Build & OTA Publish Commands:**
   ```bash
   flutter pub get
   dart analyze --no-fatal-warnings lib/
   flutter test test/device_performance_service_test.dart test/hf_virtual_catalog_test.dart
   flutter build apk --release
   dart run tool/publish_ota.dart
   ```
   - `tool/publish_ota.dart` automatically reads `HF_TOKEN` from the VM environment (`Platform.environment['HF_TOKEN']`), computes SHA-256, generates Smart Delta `.cdxpatch` files, uploads `CloudeX.apk` + deltas + `version.json` + `versions_history.json` to `6002-30-90/8472916304`, and triggers the FCM Push OTA notification.
   - After publishing, verify live OTA metadata at `https://cloudex.bytex.work/api/ota/version`.
3. **Mandatory Post-Edit Repo Sync (Always Keep `Imran0603/Cloudex` Updated):**
   - Update `docs/CLOUDEX_ECOSYSTEM_WORKFLOWS.md` (and `AGENTS.md` if top-level architecture changed) with any new/modified/removed files or workflows.
   - Stage, commit, and push all updated source files, `version.json`, and `versions_history.json` back to `Imran0603/Cloudex` (`main` branch) cleanly (never commit secrets or binaries).

#### B. GitHub Actions Fallback (`.github/workflows/build_and_publish_android_ota.yml`)
- **Required GitHub Repository Secrets** (`Settings -> Secrets and variables -> Actions`):
  - `HF_TOKEN`: Hugging Face write token for OTA dataset `6002-30-90/8472916304`.
  - `ANDROID_DEBUG_KEYSTORE_B64`: Base64 of the shared `debug.keystore` so GitHub-built APKs match local/Cloud-VM signing signatures for seamless OTA upgrades.
- Triggered automatically on pushing a git tag `v*` (e.g. `v1.0.121`) or manually via **Actions -> Build Android APK & Publish OTA -> Run workflow**.
