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
    - `balanced`: Single-pass `BackdropFilter` blur capped at `sigma <= 12.0` + frosted specular glass sheen gradient (keeps Adreno 610 / Android 12 midrange phones looking luminous without GLSL shader overhead; 18s cold-start warmup grace prevents premature FPS downgrade).
    - `lite`: Zero `BackdropFilter` / zero GLSL offscreen blur passes, rendering a polished multi-stop frosted glass gradient (never flat grey) for 60fps on weak GPUs and zero OOM force-close.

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
  - **Bound Account HF API Key Persistence (`.pc_vault`):** Entering the Hugging Face API key once in Settings binds it (AES-256-GCM encrypted in Cloudflare Worker `.pc_vault/{alias}.json` using `CRP_ENCRYPTION_KEY || HF_BYTEX_TOKEN`) across Firebase UID, CloudeX ID, Email, Google Email, and Phone aliases. Reinstalling or logging in on a new device via Email, Google, Phone OTP, or Phone + Password automatically restores the HF API key and all 3 dataset IDs via `AccountService._mergeRestoredProfile` + `BackendGatewayService.fetchPcVaultKey`. Existing signed-in devices proactively backfill `.pc_vault` once per session in `CloudState._autoRecoverThreeDatasetsIfNeeded`.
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
  - `lib/screens/friends_sharing_screen.dart` & `lib/screens/chat_conversation_screen.dart`: Chat inbox, conversation view (with per-message `HH:mm` bubble timestamps and `lib/widgets/apple_emoji_text.dart` for Apple iOS Emoji rendering in text bubbles & tapback reactions), rich embeds (`lib/widgets/chat_rich_embeds.dart`), attachments (`lib/widgets/messenger_attachment_sheets.dart`).
  - `lib/services/webrtc_call_service.dart`, `lib/screens/webrtc_call_screen.dart`, `CloudexTelecomConnectionService.kt`, `CloudexScreenShareService.kt`: Voice & video WebRTC calls (STUN + TURN relays, caller/callee ICE polling, mid-call SDP renegotiation), Android 14+ `mediaProjection` foreground service for crash-free screen sharing, 2-row non-scrolling Liquid Glass call dock (centered End Call), and native Android incoming call UI (`NotificationCompat.CallStyle.forIncomingCall`).
- **Native Android Notification Engine (`CloudexFcmService.kt` + `CloudexCallAndChatNotifier.kt` + `MainActivity.kt`):**
  - **Active-Thread Suppression:** `MainActivity.onResume()` / `onPause()` updates `@Volatile appInForeground`, and `MessengerService.setActiveOpenThread(threadId)` updates `@Volatile activeOpenThreadId`. Incoming FCM or local notifications for the currently viewed thread are suppressed while the app is in foreground, and resume normally when the app is minimized.
  - **Unread Message Stacking, Direct Deep-Link & Conversation Avatars (`NotificationCompat.MessagingStyle` + `ShortcutInfoCompat`):** Stores up to 12 unread messages per thread in `cloudex_chat_notif_state_v1` SharedPreferences (with 4-second duplicate-burst protection), downloads & caches circular sender profile avatars (with colored initial fallback), publishes dynamic Conversation Shortcuts (`ShortcutManagerCompat.pushDynamicShortcut`) for Android 11+/HyperOS profile-photo notifications, and formats `callEvent` JSON cleanly. Each chat notification carries a unique `cloudex://chat/<threadId>` URI plus `extra_open_sender_name`/`extra_open_sender_avatar` hints so tapping it always opens that exact user's `ChatConversationScreen` (avoiding duplicate pushes). Incoming call `CallStyle` Answer uses direct `PendingIntent.getActivity` to bypass Android 10–17 background launch restrictions, and tapping the incoming call notification immediately renders `IncomingCallOverlay`. Cleared automatically when opening the thread, tapping **Mark as Read**, or sending an **Inline Reply**.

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
  - Uses native ExoPlayer (`Media3`) with MediaSession & HyperOS Super Island support (HyperIsland extras and double-posting are gated to Android 13+ Xiaomi/Redmi/POCO non-low-spec devices).
  - `BytexMediaSessionService.kt` decodes all local/cached/remote cover art asynchronously on `artworkExecutor`, debounces `refreshNotification()`, throttles position polling (`200ms` on low-spec devices vs `80ms` on mid/high), and skips dual-deck overlapping crossfade on low-RAM/lite devices.
  - `MusicStudioScreen` never rebuilds on playback position ticks, and `NowPlayingSheet` isolates playback position updates inside `ValueNotifier<Duration>` (`ValueListenableBuilder`) so only the scrubber/time labels and lyrics view update without rebuilding full-bleed artwork or blurs.
  - Tapping the media notification opens the active music player sheet directly without duplicating routes.
  - Swiping away the mini floating capsule stops playback across the entire system including Super Island.
  - Supports DJ crossfade mixing, unlimited radio streaming, favorites toggle (white star), previous/next, and +/-10s skip controls.
- **Thermal-Safe & Low-Spec Adaptive Real-Cover Fluid Backdrop (`AmbientAppleMusicBackdrop`):**
  - On `high` tier: extracts a cached `64x64` `ui.Image` from the real album cover and renders ~24 FPS slow motion on a `72x128` offscreen backdrop (`sigma: 10.5`).
  - On `balanced` tier: throttles to ~12 FPS with capped blur (`sigma: 6.5`).
  - On `lite` / low-spec devices: 0 FPS (ticker stopped) and zero GPU offscreen blur — decodes a tiny `24x24` cover once per song, extracts the real album palette via `extractFullAlbumPalette` (cached in `_litePaletteCache`), and renders a smooth crossfading multi-stop cover-colored ambient gradient so low-spec GPUs never freeze or force-close.
- **Synced Lyrics Engine:**
  - Smooth active-line transitions, `(...)` instrumental countdown (for gaps >= 11s, fading dot-by-dot in the last 3s, hidden when paused), auto-hiding player controls when scrolling lyrics (reappearing smoothly on scroll), and accurate "Back to current lyrics" indicator.

---

## 6. CloudeX Settings, AI Core & Task Workflow

- **CloudeX AI Core (`packages/cloudex_ai_core` & `lib/services/cloudex_ai_hub.dart`):**
  - Centralized multi-provider AI infrastructure (Google Gemini, **Cloudflare Workers AI** [`CloudflareWorkersAiAdapter`, `providerId = 'cloudflare_ai'`], **Universal On-Device Local AI** [`LocalOnDeviceAiAdapter`, `providerId = 'local_on_device'` powered by dual native Android engines in `LocalOnDeviceLlmEngine.kt`: **Google LiteRT-LM `com.google.ai.edge.litertlm:litertlm-android:0.21.0`** for `.litertlm` models with GPU-first OpenCL acceleration + automatic CPU fallback and `enable_thinking=false` default + **Google MediaPipe Tasks GenAI `com.google.mediapipe:tasks-genai:0.10.27`** for `.task`/`.bin` models with native ChatML/Gemma/Llama chat templates, `<think>` stripping & KV-cache clamp + built-in categorized **In-App Model Store** in `LocalAiModelStore` & `LocalAiModelStoreSheet` with 23 live-verified `.litertlm`/`.task` models across 5 categories, **hardware-aware recommendations via `DevicePerformanceService`** (`★ Untuk Phone Ini` filter + RAM warning badges), search + custom `owner/repo` download, and secure Cloudflare Worker shared HF proxy `GET /api/ai/local-models/tree` & `/download` supporting `.litertlm`, `.task`, and `.bin` using server-side `env.HF_BYTEX_TOKEN`], OpenAI, Anthropic, Groq, OpenRouter, Ollama, custom OpenAI-compatible endpoints) shared across Cloud, Learn, Chat, and Task.
  - **All 3 Connection & Security Modes Live + Task-Specialty Auto-Routing:** `Client-Side BYOK`, `Hosted AI Gateway` (auto-routes via CloudeX CRP Workers AI pool `cloudex.bytex.work/api/crp/ai/v1`), and `Self-Hosted AI Gateway` (custom URL + Bearer token). When `autoRouteByTaskSpecialty` is enabled (default ON), `AiModelRouter` automatically boosts the best Cloud API model per task (Coding, Reasoning, Structured JSON/Task, Fast Summary), and `LocalAiModelStore.selectBestDownloadedModelForTask` automatically hot-switches across multiple downloaded offline `.litertlm`/`.task`/`.bin` models by specialty (Coding → Qwen Coder, Reasoning → Qwen 3/SmolLM3/DeepSeek-R1/Phi-4/Gemma 4, Translation → TranslateGemma/Qwen, JSON/Task → Qwen 3 1.7B/Qwen 2.5 1.5B/Gemma 3 1B, Fast Summary → Ultra-Light).
  - **Shared AI Brain, Adaptive Learning Engine, In-App Few-Shot Training & Cross-Provider Token-Saving Cache (`AiSharedBrain` + `AiUserBehaviorProfile` + `AiTrainingExample`) + Built-In `CloudeX AI Chat` (`lib/screens/cloudex_ai_chat_screen.dart`):** One unified memory & zero-token self-adapting learning brain shared across ALL Cloud API providers and On-Device Local AI with **native multi-turn conversation memory** (`AiRequest.conversationHistory` → LiteRT-LM `Message.user`/`Message.model` `initialMessages` & MediaPipe native role turns, up to 6 turns local / 8 turns cloud); automatically observes user conversations & in-app behavior to adapt natural Malaysian Malay / English tone, reply length, topic affinities, and personal facts; supports **1-tap memory-only "Ajar / Betulkan AI"** (`CupertinoIcons.pencil`, saves corrections quietly to memory without altering chat bubbles) + auto-capturing 👍 replies into `AiTrainingExample` pairs for **strictly-gated Few-Shot Learning** and **official ChatML `.jsonl` dataset export**; supports 👍/👎 feedback that dynamically adjusts `AiModelRouter` model scores; includes a SHA-256 24h cross-provider response cache (`120` LRU entries, `0 tokens`, `0ms`); and **auto-syncs encrypted (AES-256-GCM) inside the user's bound `.pc_vault` account backup** so reinstalls and new devices automatically restore all learned memory, training pairs, and behavior profiles.
  - **Full-App AI Agent, Native Multimodal Vision, Live Token Streaming, Offline OCR/Document Reader, Hands-Free Voice Live & `@CX-AI` Chat Mention (`lib/services/cloudex_ai_app_agent.dart`, `lib/services/local_document_text_extractor.dart`, `android/app/src/main/kotlin/com/bytex/cloudex/LocalOnDeviceLlmEngine.kt`, `android/app/src/main/kotlin/com/bytex/cloudex/LocalOnDeviceOcrEngine.kt`):** Gives every AI (Cloud API & Local AI) live, privacy-safe read/action access across the full CloudeX app — **Cloud Storage** (`CloudState.publicActiveFiles` + keyword search + folder/type breakdown, never leaks Private Vault), **CloudeX Task** (`CloudeXTaskStore`, live read + `create_task` + `complete_task`), **eLearning** (`LearnService`, courses/XP/streak + active course `keyNotes` for offline tutoring/flashcards), **Music Studio** (`BytexAudioPlaybackService`, now playing + synced `currentLyrics` excerpt + `pause`/`resume`/`skipNext`/`skipPrevious`), **CloudeX Chat** (`MessengerService`), **Settings/Device**, plus **Exact Offline Math Calculator & Live Date/Time/Unit Converter**. Supports **True On-Device Multimodal Vision** via Google LiteRT-LM `visionBackend` + `Content.ImageFile` for `.litertlm` vision models (LFM3-VL, Gemma 3/4), **Live Token-by-Token Streaming** via Android `EventChannel("com.bytex.cloudex/local_llm_stream")`, 100% offline document & OCR reading (`LocalDocumentTextExtractor` for text `.pdf`/`.docx`/`.doc`/`.pptx`/`.xlsx`/`.odt`/`.rtf` + native Android **ML Kit Text Recognition `16.0.1` + `PdfRenderer`**), **🎙️ Voice Input (`speech_to_text`)**, **🔊 Read Aloud (`flutter_tts`)**, **Hands-Free Voice-to-Voice Live Mode**, and a **1-Tap Super-Tools Bar** (`Ringkas`, `Terjemah`, `Jadi Task`, `Buat Kuiz`, `Semak Kod`, `Draf`) in `CloudexAiChatScreen`.
  - **Advanced Multi-Source Live Web Search & Deep Research (`lib/services/ai_web_search_service.dart` + Cloudflare Worker `POST/GET /api/ai/web-search`) & ChatGPT + iOS AI Chat UI (`lib/screens/cloudex_ai_chat_screen.dart`):** Gives BOTH On-Device Local AI (0 API token cost!) and Cloud AI real-time internet search with **100% Wikipedia blocklist** (`wikipedia.org`/`wikimedia.org`/`wiktionary.org` filtered out across all sources) and authoritative domain ranking (`.gov.my`/`.edu`/major news/official docs boosted). Priority #1 auto-uses **Tavily AI Search** (`TAVILY_API_KEY`) or **Brave Search** (`BRAVE_SEARCH_API_KEY`) when configured in Cloudflare Worker Secrets; Priority #2 (zero-key, always active for all users) runs parallel **Bing Full Web (`format=rss`) + DuckDuckGo Web + Google News Malaysia RSS (`hl=ms&gl=MY`) + SSRF-safe Live Webpage Reader** (reads pasted `https://` URLs or full article bodies of top 2 web pages in **Deep Research** mode). `CloudexAiChatScreen` uses a clean **ChatGPT + iOS editorial layout** (centered model/web picker sheet, borderless full-width AI replies, neutral iOS user bubbles, floating composer capsule with inline Web globe toggle, dynamic Send/Voice Live button, monochrome clickable citation cards, and anti-refusal file-first prompt framing with isolated Local AI context on fresh file/web queries).
  - **7-Language On-Device Local Neural Voices (`lib/services/local_neural_tts_service.dart`, `lib/widgets/local_neural_voice_sheet.dart`, `sherpa_onnx: 1.13.8`), Full KaTeX/Markdown Renderer (`lib/widgets/ai_rich_message_renderer.dart`), Rich Multimedia AI Cards (`lib/widgets/ai_rich_media_strip.dart`), & Hybrid 7-Language Dictionary (`lib/services/ai_language_dictionary_service.dart` + Worker `/api/ai/dictionary`):** Downloadable 100% offline neural TTS packs managed from **AI Core Settings -> Suara Neural (7 Bahasa)** covering BM (20 MB), EN (20 MB), ZH (13 MB), KO (63 MB), JA (126 MB Kokoro), TH (102 MB), and AR (20 MB), with auto language detection and system TTS fallback; `AiRichMessageRenderer` renders full KaTeX/LaTeX math (`flutter_math_fork` KaTeX port supporting `$$`, `\[`, `\begin{align/equation/cases/pmatrix}`, ` ```katex/latex/math `, and chemistry `\ce{}`), Markdown tables, blockquotes, strikethrough, clickable links, copyable code blocks, and automatic Arabic/Jawi RTL; `AiRichMediaStrip` + `/api/ai/web-search` (`media` payload) + `CloudexAiAppAgent.collectRichAppMediaCards` embed interactive **Photo galleries** (Tavily `include_images` / Brave thumbnails), **YouTube Video cards**, **OpenStreetMap Nominatim + Google Maps Location cards**, **1-tap playable Music Studio song cards**, and **privacy-safe public Cloud Storage file cards** directly inside AI Chat replies; and `AiLanguageDictionaryService` provides 0 MB cloud translations/romanization/definitions across all 7 languages via `/api/ai/dictionary` with a tiny built-in offline glossary + automatic LRU offline cache.
  - **Advanced Recursive Self-Improvement (RSI), 120+ AI Tools Ecosystem & Autonomous Tool Auto-Downloader (`lib/services/ai_recursive_self_improvement_service.dart`, `lib/services/ai_tool_ecosystem_service.dart`, `lib/widgets/ai_tools_rsi_sheet.dart`, Worker `GET /api/ai/tools/catalog` & `POST /api/ai/tools/discover`):** `AiRecursiveSelfImprovementService` evaluates AI replies across 3 rubrics (Malaysian Malay fidelity, context grounding, anti-loop clarity), triggers bounded self-critique refinement when needed, distills high-confidence `AiRsiRule`s from 👍/👎 feedback & manual corrections, injects top evolved rules into system prompts, and mirrors them to `AiSharedBrain` for `.pc_vault` sync; `AiToolEcosystemService` ships **120 categorized tools across 12 domains** with deterministic offline executors (BMI, Loan EMI, Percentage, SHA-256, Base64, UUID, Secure Password, HEX/RGB, Binary/Hex, Unix Time, QR Code, etc.) plus **autonomous missing-tool installation** from Hugging Face Public Library (`6002-30-90/8472916304/ai_tools/manifest.json`) and live Web Tool Auto-Discovery (`/api/ai/tools/discover`); and `CloudexAiChatScreen` + `AiToolsRsiSheet` feature an organized **Adaptive Liquid Glass** top bar, floating composer capsule, and quick Tools/RSI pills.
  - **Autonomous Multi-Step Agent, MCP Client, Native Android GPS & Phone Control, AI Web/App Builder + 1-Tap Live Deploy, Text-to-Image, Multi-Session History, AI Canvas & Personal Cloud RAG (`android/app/src/main/kotlin/com/bytex/cloudex/DeviceAgentController.kt`, `lib/services/ai_device_control_service.dart`, `lib/services/ai_mcp_client_service.dart`, `lib/services/ai_autonomous_agent_service.dart`, `lib/services/ai_web_builder_service.dart`, `lib/services/ai_image_gen_service.dart`, `lib/services/ai_chat_sessions_service.dart`, `lib/widgets/ai_autonomous_hub_sheet.dart`, `lib/widgets/ai_canvas_sheet.dart`, Worker `POST /api/ai/image-gen`, `POST /api/ai/web-builder/deploy`, `GET /apps/:slug`):** Native `com.bytex.cloudex/device_agent` channel gives CloudeX AI live GPS location (+ Android 11+ active single-fix fallback & Nominatim reverse geocoding) and safe Android phone control (flashlight, volume, alarms/timers, installed app launch, Settings panels, battery status); `AiMcpClientService` connects any remote MCP Streamable HTTP / JSON-RPC 2.0 server (`initialize`, `tools/list`, `tools/call`); `AiAutonomousAgentService` runs compound multi-step agent plans (strictly gated on 2+ actionable intents), 1-tap Automations (Morning Briefing, Focus Mode, Night Routine, Nearby Plan), and privacy-safe Personal Cloud Storage RAG over pinned public files; `AiWebBuilderService` + Worker `/api/ai/web-builder/deploy` & `/apps/:slug` (Cloudflare D1 `CLOUD_INDEX_DB`) let AI build single-file HTML/CSS/JS web apps (4096 tokens) and deploy them live to `https://cloudex.bytex.work/apps/<slug>` in 1 tap from chat or `AiCanvasSheet`; `AiImageGenService` + Worker `/api/ai/image-gen` generate Flux-1 Schnell / SDXL images in chat; and `AiChatSessionsService` manages ChatGPT-style multi-session chat threads.
  - **CRP ↔ AI Core Auto-Sync:** Binding any Cloudflare account in CRP (`CrpService.connectCloudflareAccount` / `refreshDashboard`) automatically mirrors it into AI Core (`CloudexAiHub.syncCloudflareFromCrp`), supporting both direct Cloudflare API tokens (`https://api.cloudflare.com/client/v4/accounts/<id>/ai/v1`) and pooled CRP Workers AI inference via `POST /api/crp/ai/v1/chat/completions` (`CrpCoordinatorDO`) with automatic multi-account failover.
  - Includes encrypted credential vault (auto-synced into the user's AES-256-GCM bound `.pc_vault` alongside HF API key and portable 256px profile photo so reinstalls restore everything automatically), provider/model capability registry, intelligent model router, transient retry with backoff, 6-step automatic fallback, and token/cost usage dashboard.
  - Legacy standalone AI Vision settings were consolidated into AI Core.
- **CloudeX Task 2.0 (`lib/task/screens/cloudex_task_screen.dart`, `lib/task/services/task_store.dart`, `lib/task/engines/task_ai_assistant.dart`, `lib/task/widgets/task_ai_assistant_sheet.dart`):**
  - Streamlined into **5 core workspaces** (`Today`, `Tasks`, `Calendar`, `Projects`, `Focus`) plus a **Workspace Tools** sheet (Inbox, Automation Rules, Archive & Trash, Cloud Sync & AI Core Settings).
  - **AI Task Assistant 2.1:** 5 AI power modes (`Draft Tasks`, `Auto-Project` with subtasks + deadlines, `Plan My Day` time-blocked schedule, `Fix Overdue` 1-tap rescheduling, `Workload Risks`), 1-tap Quick Prompt Chips, selectable checkboxes before approving drafts, and **1-tap `✨ Break Down with AI`** inside every task card's quick menu.
  - **Productivity & Ecosystem Power Features:** Inline expandable subtask checklist directly on task cards, local device Due Reminder notifications (`OtaNotificationService.showTaskReminderNotification`), **Chat → Task** 1-tap conversion from any CloudeX Chat message long-press menu (`ChatConversationScreen._showMessageActions`), 1-tap Starter Templates, smart Quick Capture (`!high`, `#work`, `@tomorrow` + due-date chips), swipe-to-complete/archive task cards, **Eisenhower 2×2 Priority Matrix**, real **Interactive Monthly Calendar Grid**, expandable Project workspaces, and a **7-Day Activity bar chart** in Focus Studio. Home screen replaces Docs with PC button and places **Tasks** in the former PC slot.
- **Settings & Account (`lib/screens/profile_screen.dart`, `lib/screens/version_history_screen.dart`):**
  - Account management (portable data-URI profile photo, full bound account restore on reinstall), real SMS OTP gateway support on Cloudflare Worker (`TWILIO_ACCOUNT_SID`/`TWILIO_AUTH_TOKEN`/`TWILIO_FROM_NUMBER` or `SMS_WEBHOOK_URL`), Telegram login/logout, Appearance (Light/Dark), AI Core provider settings, Performance tier telemetry, and OTA Updates / Version History. Obsolete `Antigravity Studio` notification channels are automatically removed on startup.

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

### Automated Zero-Touch CI/CD (GitHub Actions + All 3 Repository Secrets)

All 3 secrets are configured in **`Imran0603/Cloudex -> Settings -> Secrets and variables -> Actions`**:
1. **`HF_TOKEN`**: Hugging Face write token for OTA dataset `6002-30-90/8472916304`.
2. **`ANDROID_DEBUG_KEYSTORE_B64`**: Base64 of the shared `debug.keystore` so every cloud-built APK shares the exact same signing certificate as existing `com.bytex.cloudex` installs (zero OTA signature conflicts).
3. **`CF_TOKEN`**: Cloudflare API token mapped to `CLOUDFLARE_API_TOKEN` for deploying `cloudflare-worker/` to `https://cloudex.bytex.work`.

#### How Any Cloud AI Ships Updates End-to-End (Zero Manual Steps Required)
Cloud AI VMs do **not** need local access to these secrets. Instead:
1. Edit code, run `dart analyze --no-fatal-warnings` and `flutter test`, and update `docs/CLOUDEX_ECOSYSTEM_WORKFLOWS.md` (and `AGENTS.md` if top-level architecture changed).
2. **For Flutter / Android App Updates:** Bump the 3 version files (`pubspec.yaml`, `lib/services/ota_update_service.dart`, `tool/publish_ota.dart`) and `git push origin main`.
   - Pushing a changed `pubspec.yaml` to `main` (or a `v*` tag) **automatically triggers** `.github/workflows/build_and_publish_android_ota.yml`:
     - Restores `ANDROID_DEBUG_KEYSTORE_B64` -> `~/.android/debug.keystore`, exports `CLOUDEX_DEBUG_KEYSTORE` (wired explicitly into `android/app/build.gradle.kts`), and verifies the built APK's SHA-256 certificate matches the restored keystore before publishing OTA.
     - Compiles `flutter build apk --release` (`com.bytex.cloudex`) and uploads `CloudeX.apk` as a GitHub Artifact.
     - Runs `HF_TOKEN=${{ secrets.HF_TOKEN }} dart run tool/publish_ota.dart` to publish `CloudeX.apk`, Smart Delta `.cdxpatch`, `version.json`, `versions_history.json`, and send the FCM Push OTA notification.
     - Automatically commits and pushes the updated `version.json` and `versions_history.json` back to `main` (`[skip ci]`).
3. **For Cloudflare Worker & Standalone Web Updates (`cloudflare-worker/**` or `web-apps/**`):** Commit and push to `main`.
   - Pushing changes under `cloudflare-worker/**` or `web-apps/**` **automatically triggers** `.github/workflows/deploy_cloudflare_worker.yml`, which syncs `web-apps/*` into `cloudflare-worker/public/web-apps/` and deploys directly to `https://cloudex.bytex.work` and `https://cloudearn.bytex.work` using `CF_TOKEN`.

---

## 8. Web Apps (`web-apps/` & `web/`) and Cloudflare Worker Gateway (`cloudflare-worker/`)

- **Cloudflare Worker Gateway (`cloudflare-worker/src/index.js` + `cloudflare-worker/wrangler.toml`):**
  - Hosts custom domains `https://cloudex.bytex.work` and `https://cloudearn.bytex.work` (`run_worker_first = true` on `[assets]`) with Durable Objects (`MessengerHubDO`, `CrpCoordinatorDO`, `PlayArenaDO`), Workers AI (`AI`, including `POST /api/learn/ai-teacher` bilingual KaTeX academic tutor), Static Assets (`[assets] directory = "./public"`), OTA gateway (`/api/ota/version`), FCM push relay, and Messenger APIs.
  - Auto-deployed on every push to `main` touching `cloudflare-worker/**` or `web-apps/**` via `.github/workflows/deploy_cloudflare_worker.yml` using GitHub Secret `CF_TOKEN`.
- **Standalone Cloudearn Web (`https://cloudearn.bytex.work` -> `web-apps/cloudearn/`):**
  - 1:1 standalone web counterpart to CloudeX Learn (`web-apps/cloudearn/index.html`, `cloudearn.css`, `cloudearn-app.js`, `manifest.webmanifest`, `opensearch.xml`, `sw.js`, `btx_creator_latest.txt`, `assets/subjects/*.jpg`).
  - Features Winding Snake Road + 5-segment SVG rings + 5-round independent mastery (`Pass >= 70%`), bilingual EN / Malaysian Academic BM / Bilingual EN+MS study notes with KaTeX math and Web Speech read-aloud, multi-type quiz engine with interrupted session resume, 7 Math Labs + 4 Physics/Logic Simulators + 4 CodeLab/CLI tools + SM-2 flashcards + Mistake Clinic, BTX v1.0 `.btx`/`.zip`/`.json` auto-heal importer/exporter + Official BTX Creator Prompt `v7.3.3`, CloudeX Firebase account sync (`/api/learn/mastery/sync`), Study Groups, Leaderboard, Chrome OpenSearch (`opensearch.xml`), Schema.org `WebSite` + `SearchAction` JSON-LD, and dynamic `/sitemap.xml` on `cloudearn.bytex.work`.
- **Other Standalone Web Apps (`web-apps/`):**
  - `web-apps/cloudex/` (CloudeX Web), `web-apps/cloudhat/` (Cloudhat Web), `web-apps/shared/` (`cloudex-tokens.css`, `cloudex-api.js`, `cloudex-immersive.js`, app icons), `web-apps/index.html`, and `web-apps/sw.js`.
  - `.github/workflows/deploy_cloudflare_worker.yml` automatically copies `web-apps/*` into `cloudflare-worker/public/web-apps/` on deploy (keep `cloudflare-worker/public/web-apps/` synced in git as well).
- **Flutter Web (`web/`):** Standard Flutter web entrypoint and manifest.

---

## 9. CloudeX AI Cloud APK Factory, Universal File Export & Interactive Visuals (`v1.0.166+232`)

- **Universal File Export Engine (`lib/services/ai_document_export_service.dart`):**
  - Pure-Dart offline + online generator working across API-key AI, Cloud AI, and Local On-Device AI.
  - Generates valid `.pdf` (PDF 1.4 with multi-page layout, Markdown tables, and embedded PNG XObjects), `.docx` (OOXML Word with headings, styled tables, and embedded PNG drawings), `.xlsx` (OOXML Excel), `.csv`, `.json`, `.md`, `.txt`, `.html`, and any fenced ` ```file:nama.ext ` or code block.
- **Interactive Visual & Poll Blocks (`lib/widgets/ai_visual_blocks.dart`, wired into `lib/widgets/ai_rich_message_renderer.dart`):**
  - ` ```poll `: Interactive single/multi-select poll card for questions, voting, and plans with 1-tap **"Hantar ke AI"** submission.
  - ` ```chart ` / ` ```graph `: Native `CustomPainter` Bar, Line, Area, Pie, and Donut charts with 1-tap PNG, PDF, and Word (`.docx`) export.
  - ` ```flowchart ` / ` ```mermaid `: Native layered flowchart / Carta Alir renderer with 1-tap PNG, PDF, and Word (`.docx`) export.
  - ` ```template `: Document templates (Resume, Invoice, Proposal, Schedule, Report) with 1-tap PDF, Word, and Markdown export.
  - Markdown Tables upgraded with 1-tap **CSV**, **Excel (.xlsx)**, **PDF**, and **Word (.docx)** export toolbar.
- **CloudeX Cloud APK Factory (`lib/services/ai_apk_factory_service.dart` + `cloudflare-worker/src/index.js` + `Imran0603/cloudex-app-factory`):**
  - Cloudflare Worker endpoints `POST /api/ai/apk-factory/build` and `GET /api/ai/apk-factory/status` commit project files to `Imran0603/cloudex-app-factory` (`projects/<slug>/`) and trigger either `build_web_apk.yml` (Fast Mode Web-to-APK) or `build_flutter_apk.yml` (Full Flutter APK Mode) on GitHub Actions, publishing downloadable `.apk` releases at `apk-<slug>`.

---

## 10. Dedicated Voice Live Screen, Smarter Local AI & On-Demand AI File Cards (`v1.0.167+233`)

- **Dedicated Voice Live Conversation Screen (`lib/screens/ai_voice_live_screen.dart`):**
  - Full-screen hands-free voice chat room with reactive sound-level Voice Orb, BM/EN/Auto language switcher, safe device STT locale matching (`_stt.locales()` fallback), and auto-listen → AI reply → Neural/System TTS speak → auto-listen loop.
- **Local AI Comprehension & Memory Upgrades (`lib/services/malay_shortform_normalizer.dart`, `android/app/src/main/kotlin/com/bytex/cloudex/LocalOnDeviceLlmEngine.kt`, `lib/screens/cloudex_ai_chat_screen.dart`):**
  - 100+ Malaysian Malay shortform normalizer (`xtau`, `dh`, `mcm`, `blh`, `skrg`, `knp`, `camne`, etc.) applied before Local AI inference.
  - Persistent `_activeDocName` / `_activeDocText` across follow-up turns so uploaded PDFs/documents stay in memory without unrelated Cloud Storage RAG file hijacks.
  - Expanded LiteRT-LM native context caps (`safeSys = 900`, `safeUser = 3600`, `history = 8 turns × 420 chars`).
- **Neural Voice Download Progress & Centered Composer (`lib/services/local_neural_tts_service.dart`, `lib/widgets/local_neural_voice_sheet.dart`):**
  - Smooth animated progress bar with `sizeLabel` byte-estimation fallback and 100ms throttled UI updates.
  - Vertically centered composer typing capsule (`CrossAxisAlignment.center` + `TextAlignVertical.center`).
  - Clean on-demand AI file generation (` ```file:nama.pdf/.docx/.json/... `) with compact download button and automatic offscreen chart rendering into PDF/Word documents.
  - **Self-Awareness & Human-Like Contextual Reasoning (`v1.0.168+234`):** Both Cloud AI and Local On-Device AI (`safeSys = 1400`) receive a complete CloudeX capability manifest and human-like intent/subtext/step-by-step problem-solving directive.
  - **File Preview Before Download & AI Revision Loop (`v1.0.169+235`):** `AiDownloadableFileCard` opens a full-screen preview sheet before download with a **"Minta AI Betulkan"** dialog that sends targeted revision instructions back to CloudeX AI to regenerate the corrected file, plus improved interactive poll follow-up phrasing.
  - **Max Local AI Optimization & Natural Chat File Revision (`v1.0.170+236`):** Dynamic task-focused Local AI prompt injection (eliminating prompt bloat on 1B–3B models), optimal low-hallucination temperature (`0.25` structured / `0.40` chat), `MalayShortformNormalizer.polishLocalAiReply` + `extractRelevantSnippet` extractive PDF RAG, and `_activeGeneratedFileName`/`_activeGeneratedFileContent` session memory so users simply preview files and chat naturally to request revisions.
  - **Stop Generation, Edit User Message, Regenerate Reply & Local/Cloud Video Understanding (`v1.0.171+237`):** Added composer Stop button (`_stopGeneration`), Edit & Resend on user bubbles (`_editUserMessage`), Regenerate (`_regenerateAiMessage`) on AI replies, and multi-frame video understanding (`FlutterVideoThumbnailPlus` + offline OCR + Vision JPEG) for `.mp4`/`.mov`/`.mkv`/`.webm` up to 50 MB.
  - **14 Male & Female Local Neural Voices + Multi-Frame Video Vision (`v1.0.172+238`):** `LocalNeuralTtsService` and `LocalNeuralVoiceSheet` now offer selectable **Perempuan & Lelaki** voices for all 7 languages (14 specs with native Piper/Kokoro Male+Female models where available and pitch-compensated PCM output where single-speaker), persisted per language in `SharedPreferences`; Cloud Vision AI now receives all 3 extracted video keyframes (`extraBase64Frames`).
  - **Advanced 3D Three.js, 2D Game, Motion Video (.webm) & 12 New Studio/Engineering Skills (`v1.0.173+239`):** Upgraded `AiWebBuilderService.buildStudioSystemInstruction` with specialized modes for Three.js 3D (`three@0.170.0` + `OrbitControls` + PBR), 2D Canvas 60fps Physics Games (Web Audio SFX + touch D-pad), 2D/3D Timeline Video Studio (`canvas.captureStream(30)` + `MediaRecorder` `.webm` download), GLSL Shaders, SVG Designer, Web Audio Synth, and 16:9 Presentation Slides; expanded `AiToolEcosystemService` to 130+ tools including SQL/API Architect, Regex/Big-O, and Malaysia Finance/Zakat/KWSP Planner.
  - **Live GitHub, Hugging Face, API Ping & DevOps CLI Mastery (`v1.0.174+240`):** Added Category 14 (8 built-in tools, 140+ total) in `AiToolEcosystemService` with live GitHub REST API (`_runGithubLiveTool`), live Hugging Face Hub API (`_runHuggingFaceLiveTool`), live HTTP API endpoint ping (`_runApiPingTool`), and CLI command mastery (`gh`, `git`, `huggingface-cli`, `npx wrangler`, `firebase`, `flutter`/`adb`/`gradle`, `docker`/`linux`/`nginx`, `curl`, OWASP security audit) accessible to both Cloud AI and Local AI.
  - **Full AI System Audit Fixes & 1-Paste Custom Skill Installer (`v1.0.175+241`):** Added `AiToolEcosystemService.tryInstallSkillFromChat` wired into `CloudexAiChatScreen._sendMessage` so users can paste `npx skills add owner/repo`, GitHub/Hugging Face URLs, or attach `SKILL.md` directly in chat to install lightweight custom skills locally (`SharedPreferences`) for both Cloud AI and Local AI; fixed 4 audited bugs (cleared `_activeDocName`/`_activeDocText`/`_activeGeneratedFileName`/`_activeGeneratedFileContent` on session switch/new chat, allowed `att.kind == 'video'` for Local Vision models, tightened `refersToActiveDoc` and generated-file revision regexes to remove false-positive triggers on bare `"ni"`/`"tu"`/`"itu"`, and fixed `unawaited_return_in_try_block` warnings).
  - **Automatic Rolling Chat Context Compaction, User HF Skill Backup & Deep Audit Fixes (`v1.0.176+242`):** Added `AiContextCompactorService` (`lib/services/ai_context_compactor_service.dart`, tested in `test/ai_context_compactor_service_test.dart`) + `AiChatSessionMeta.compactedSummary` + built-in `chat_context_compactor` skill so long conversations automatically compact older turns into token-safe memory blocks for both Cloud AI and Local AI; added `AiToolEcosystemService.syncCustomSkillsToUserHf` & `restoreCustomSkillsFromUserHf` to automatically back up and restore user-installed custom skills in `CloudeX_AI/custom_skills.json` on the user's bound Hugging Face dataset; and fixed 4 deep-audited bugs in `CloudexAiChatScreen` (captured `_activeGeneratedFileName`/`_activeGeneratedFileContent` from AI `file:` blocks, applied `MalayShortformNormalizer.polishLocalAiReply` on Local AI replies, included `att.kind == 'video'` in `requiredModalities` for Cloud Vision routing, and guarded post-action/catch blocks with `reqGen == _conversationGen`).
  - **Real-Data 14-Subsystem E2E User Audit & Bug Fixes (`v1.0.177+243`):** Added `test/ai_ecosystem_e2e_audit_test.dart` (24/24 tests passing across all 14 AI subsystems) and fixed 4 real production issues exposed by real-data testing: rewrote `MalayShortformNormalizer.extractRelevantSnippet` to prioritize highest-scoring matching paragraphs before capped intro context so long Page-1 sections never hide Page-2+ answers; fixed `_findBestCatalogMatch` in `AiToolEcosystemService` so non-generic 3–5 letter technical keywords (`bmi`, `uuid`, `hex`, `rgb`, `sql`, `adb`, `curl`, `kwsp`, `zakat`, `svg`, `glsl`) score 4 and trigger reliably; added Malay word-order SVG/logo patterns (`logo svg`, `buat logo`, `reka logo`) to `AiWebBuilderService.isWebBuilderPrompt`; and added the `Vision` capability badge to `lfm3_vl_2b` in `LocalAiModelStore`.
