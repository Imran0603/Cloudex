# CloudeX project map

Flutter application with Android-first release and Hugging Face dataset storage. Keep this map current when moving first-party code.

## First-party entry points

- `lib/main.dart` — Flutter startup, providers, routing, background initialization.
- `lib/screens/` — application screens and user flows.
- `lib/widgets/` — reusable UI, players, media viewers, glass effects and renderers.
- `lib/services/` — state, networking, Hugging Face, messaging, OTA, audio and persistence.
- `lib/models/` — app and API data models.
- `lib/theme/` — design tokens and theme definitions.
- `lib/studio/` — media creation and editing flows.
- `assets/` — fonts, images, localization, shader and bundled content.
- `android/` — native Android runtime, notifications, media services and release config.
- `cloudflare-worker/src/` — deployed worker APIs, Durable Objects and web portal.
- `backend/` — Python API and container configuration.
- `tool/` — local maintenance and OTA publishing scripts.
- `test/` — Flutter tests and fixtures. Run only when requested.

## Cloud storage ownership

`lib/services/cloud_state.dart` owns app-visible file state and mutations. `lib/services/hf_service.dart` owns Hugging Face API and repository operations. `lib/services/cloud_op_queue.dart` persists pending mutations and retries them. Keep path encoding/decoding shared between these layers; queued work must stay idempotent across app restarts.

## OTA

`lib/services/ota_update_service.dart` downloads and verifies Android packages. `tool/publish_ota.dart` publishes release metadata and APK to Hugging Face. `publish-ota.bat` is the Windows entry point. Never print or commit the root token files; publishing expects the local ignored `hf_token.txt`.

## Generated and vendored content

Do not reorganize or remove `.dart_tool/`, `build/`, platform `*/flutter/` generated files, `.agents/skills/`, or copies consumed by the Worker’s static hosting without checking their generation/deployment source first. Identical hashes alone do not establish that a copy is unused.
