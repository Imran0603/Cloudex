# CloudeX audit and repair log (2026-12-18)

## Scope reviewed

Inventoried 2,366 project files outside generated build output, Dart tool state, vendored `.agents` skills and Worker dependencies. Source review and targeted searches covered Flutter storage/state, Hugging Face API paths, OTA publisher/installer, Android FCM and job services, Cloudflare gateway/messenger, lyrics preprocessing and audio beat thresholds, plus backend MFA login. There is no Git repository metadata in this checkout, so the current files are the only rollback point.

## Repairs prepared for the next Android OTA

- Cloud operation retries no longer discard pending moves/deletes after five failures. Retry delay backs off to five minutes; successful completion remains queued if local persistence fails.
- Hugging Face cross-repository file moves now remain pending if deleting the original fails; queue callers wait for persistence rather than leaving operations unrecorded. Moves, renames, copies, permanent deletes, and empty-trash actions are queued while offline when the repository is known.
- New album/folder path segments are encoded independently from path separators. Legacy names are normalized when compared, so slash names do not appear twice.
- Image thumbnail URLs follow renamed/moved files, preventing requests against the old path.
- OTA installer validates the completed APK SHA-256 before presenting it to Android Package Installer.
- AI lyric matching uses the generated vocal-EQ audio for song probes and alignment chunks.
- Beat-only haptic/flashlight triggers require stronger kick/snare confidence.
- MFA login no longer returns a locally generated TOTP value in its response.
- Removed an obsolete shader test API call so the test source matches the current shader interface. Tests were not executed.
- Added this project map to help locate first-party code and identify generated/vendor directories.

## Cloudflare gateway deployed

- `hfCommitFile` now updates its memory cache only after Hugging Face confirms the commit and returns failure on network errors.
- Per-user Hugging Face PC vault records now use AES-GCM encryption with the configured `CRP_ENCRYPTION_KEY`, authenticated to the Firebase user ID. Existing plaintext records are migrated during successful PC login. Vault records bypass the in-memory JSON cache.
- Wrangler dry-run and deployment completed. Firebase messaging service account secret is configured; closed-app chat push is already implemented with high-priority FCM, while Android periodic jobs are only a best-effort fallback.

## Duplicate and remaining findings

- No byte-identical Dart, Worker JS, Python or Android Kotlin source files were found. Two XML copies are intentional Android resource/variant copies (`launch_background.xml` across API resource folders and debug/profile manifests); kept in place.
- Analyzer reports 160 existing warnings/info across the full project, with no compile errors. The focused changed-file analysis reported only pre-existing unused-code warnings in gallery/vault screens.
- No functional UI layout was changed.
- Android can delay or suppress background work after vendor force-stop/battery-management policies even when app permissions are enabled. FCM is the reliable push route; the periodic 15-minute check is not guaranteed delivery.
- Cloudflare and Firebase live service secrets cannot be validated by reading source. The worker secret names were present in Wrangler configuration, but delivery still depends on valid credentials and device notification permission.
- Full manual device verification on unstable mobile networking, video codecs, sync across PC/phone, and closed-app notification delivery is still needed; it was not run in this environment.
