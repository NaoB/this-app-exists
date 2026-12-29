# CLAUDE.md

## 🚨 This repository is PUBLIC

Everything committed here is visible to anyone on the internet, including the full git history. Once something is pushed, treat it as leaked: deleting it in a later commit does not remove it.

**Never commit or push:**
- Secrets: API keys, tokens, passwords, signing keystores (`*.jks`, `*.keystore`), `key.properties`, service-account JSON, `.env` files
- Personal data: real names, addresses, phone numbers, emails, health or financial details, contacts, location data
- Content of the owner's personal life that a mini app processes (notes, budgets, lists…). Mini apps must keep that data **on the device** (local storage). It is never hardcoded or committed as sample data. Use obviously fake placeholders instead.
- Internal URLs, private server addresses, or anything copied from the owner's other private projects

**If you detect that something private could be committed or pushed: STOP everything.** Do not commit, do not push, do not "fix it quietly". Alert the owner, explain what you found and where, and wait for instructions. This applies to diffs you wrote, files the owner provided, and generated files alike.

Before every push, review `git diff --cached` (or the commits being pushed) with this rule in mind.

Secrets needed by CI (e.g. a future signing key) go in **GitHub Actions secrets**, never in the repo.

## Goal

This app is a **personal harness**: one Android app that contains many small, independent **mini apps**, each on its own page, built on demand for the owner's needs (a tracker, a calculator, a timer, a little game…).

The harness provides the shell: a home screen listing the mini apps, navigation, a shared theme and shared helpers (e.g. local storage). Adding a new mini app should be fast, touch as few files as possible, and never break the others.

## Architecture

```
lib/
  main.dart              # App entry: HarnessApp (MaterialApp, themes, home)
  harness/               # Shell: home screen, registry, shared widgets & services
    mini_app.dart        # MiniApp: id, title, description, icon, page builder
    registry.dart        # The list of mini apps. Adding one = adding one entry here
    home_page.dart       # Lists the mini apps, opens one on tap
    app_storage.dart     # AppStorage(appId): on-device key/value storage, namespaced per mini app
    navigation.dart      # harnessNavigatorKey, miniAppRoute, openMiniApp (open an app from anywhere)
    background_work.dart # setBackgroundWork(appId, active:): while any work runs, Back on home minimizes instead of closing
  apps/
    <app_name>/          # One folder per mini app, self-contained
      <app_name>.dart    # Exposes `<appName>App` (a MiniApp) + its page(s)
tool/
  patch_android.py       # Android manifest customizations, applied in CI (see below)
  annotate_tests.py      # CI: failing tests -> GitHub annotations (readable via the API)
test/
  harness/               # Harness tests (registry sanity, navigation)
  apps/<app_name>_test.dart
```

### Adding a mini app

1. Create `lib/apps/<app_name>/<app_name>.dart` exposing `final <appName>App = MiniApp(...)` and its page.
2. Import it in `lib/harness/registry.dart` and add it to `miniApps`.
3. Add `test/apps/<app_name>_test.dart` with at least one widget test.

Rules:
- A mini app lives entirely in `lib/apps/<app_name>/`. It may use `lib/harness/` but never imports another mini app.
- Registering a mini app = one entry in `registry.dart` (id, title, icon, short description, page builder).
- Every mini app gets at least one widget test.
- Prefer zero new dependencies; if one is needed, keep it small, well-known, and justify it in the commit message.

- Mini apps that touch device features hide them behind a small interface (e.g. `MeterBackend`) so pages can be widget-tested with a fake.

Current mini apps:
- `works_on_my_machine`: demo, random developer excuses.
- `sound_meter`: live dB, peak hold, Leq, 5-minute chart, vibration alert above a threshold, calibration offset, Fast/Slow response. Measuring lives in a shared session (`soundMeterSession`) that outlives the page: it keeps going when the page is closed or the app is in the background (microphone foreground service). The notification shows live dB / Leq / Peak (refreshed every second) and tapping it reopens the meter. Pause or swiping the app away stops it; Back on the home screen only minimizes the app while it measures (`setBackgroundWork`).
- `chan_explorer`: 4chan picture browser. Boards (adult ones hidden by default), catalog with sort and search, image grid, fullscreen swipe/zoom viewer with WebM/MP4. Downloads go to the "This App Exists" gallery album. Saved threads keep every full-size file in Android's `no_backup` folder, and get new images when their thread or board is opened. Everything goes through a shared session (`chanSession`) that outlives the pages. Follow the [4chan API rules](https://github.com/4chan/4chan-API): max one API request per second, `If-Modified-Since`, no "4chan" in the app's title.

## Working environment (important)

- The owner works **from a smartphone only**: no computer, no emulator, no Android Studio.
- The APK **cannot be built** in the Claude workspace (the Android SDK host is blocked). If `storage.googleapis.com` is reachable, the Flutter SDK can be downloaded from there (see `releases_linux.json`) to run `flutter analyze` and `flutter test` locally before pushing. Don't commit the `pubspec.lock` or `analysis_options.yaml` changes this makes.
- **GitHub Actions is the compiler.** Every push to `main` (or a manual run on another branch) runs `.github/workflows/build.yml`: `flutter create` (generates `android/`, which is not committed yet), `flutter analyze`, `flutter test`, `flutter build apk --release`. The APK is uploaded as a run artifact.
- `android/` customizations (permissions, services in `AndroidManifest.xml`) go in `tool/patch_android.py`, which CI runs right after generating `android/`. Plugin manifests already merge their own basic permissions (e.g. `RECORD_AUDIO`, `VIBRATE`).
- So: write code carefully, push, then check the run's result and annotations (warnings included) via the GitHub API, and fix anything that fails before reporting success.
- Build logs are not readable without auth, but annotations are: `tool/annotate_tests.py` turns each failing test into an annotation with its full error. Read them via `GET /repos/NaoB/this-app-exists/check-runs/<id>/annotations`.
- The owner installs the APK by downloading the artifact zip from the Actions run on their phone.

## Conventions

- Flutter stable, Dart 3, Material 3, light and dark themes.
- Package name: `android_hello`; Android org: `com.naob`.
- Keep the UI simple and thumb-friendly: it is used on a phone, one-handed.
- Play Store publishing is **not** set up yet. Don't add signing or release config unless asked.
