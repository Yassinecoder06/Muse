# Muse for Android

Notes, calendar and alarms that ring until you stop them. What it does, and what stays on the web, is in the [main README](../README.md#muse-for-android); how it works is in the [design](../docs/superpowers/specs/2026-12-23-android-app-design.md).

## Build and publish

Needs Flutter 3.44, JDK 21 and the Android SDK (platform 36).

```bash
flutter test
flutter build apk --release --target-platform android-arm64
cp build/app/outputs/flutter-apk/app-release.apk ../downloads/muse.apk   # on the server
```

Then publish the same file on GitHub, once the code is on `main`. Keep the name `muse.apk`: the "latest" link depends on it.

```bash
gh release create android-v1.0.4 ../downloads/muse.apk --target main --title "Muse for Android 1.0.4" --notes "What changed"
```

Raise `version` in `pubspec.yaml` for each release (`1.0.1+2`), or phones refuse the update.

## The signing key

`android/key.properties` (git-ignored) points to the key that signs the app. Phones only accept an update signed with the same key, so **back it up**. Without it the build uses this computer's debug key.

## Code

- `lib/data/store.dart`: everything the screens show, the offline queue and sync
- `lib/data/alarms.dart`: Android alarms and notifications
- `lib/data/background.dart`: alarm buttons, the 15-minute sync and pings while the app is closed
- `lib/ui/`: one file per screen; `assets/editor.html` is the note editor
