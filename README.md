# cloudex

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Remote UI configuration

CloudeX 1.0.7+14 can read the data-only configuration in `ui_config.json` from
`app_updates/ui_config.json` in the Hugging Face dataset. Older app versions
ignore this file because its minimum supported version code is 14.

The config only selects UI options already implemented in the APK. Supported
values are `accent` (`blue`, `violet`, `cyan`, `green`, `orange`), `cardStyle`
(`solid`, `glass`), `motion` (`ios`, `reduced`), `showStudioShortcut`,
`showAlbums`, and `homeTitle` (up to 24 characters). It cannot deliver Dart,
Java, native libraries, or arbitrary widgets.

The app loads the last valid config from local storage first, then checks the
remote file at startup and when the app resumes after at least five minutes.
Invalid, oversized, unsupported, incompatible, or unavailable configs leave
the last valid config in place. A fresh install or a repo with no config uses
the built-in defaults. Device-level reduced-motion accessibility always wins.

To roll back a UI-only change, restore known-good values in `ui_config.json`,
increment `revision`, and run `publish-ui-config.bat`. Set `enabled` to `false`
to return compatible app versions to their built-in defaults. For a rollback
to a new UI option, first ship an APK containing that option. Keep
`minAppVersionCode` at 14 or raise it when the config needs newer app code.
The UI-only publisher changes only `app_updates/ui_config.json`; it does not
upload or replace the APK.
