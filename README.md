# Daily Habits

[![CI](https://github.com/redbrogdon/daily_habits/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/redbrogdon/daily_habits/actions/workflows/ci.yml?query=branch%3Amain)

**Daily Habits** is an offline-first, multi-platform Flutter application for tracking daily routines (such as eating a healthy breakfast or taking daily medication). All habit definitions, completion history, skip records, and reminder schedules stay strictly on-device with zero remote backend or account required.

## Features

- **Fast Daily Check-Ins & Skip Today:** One-tap completion and skip toggles on the Today screen with atomic undo, calm muted styling for skipped habits, and automatic midnight rollover.
- **Persistent Vibrating Reminders & 30-Minute Snooze (Android & iOS):**
  - **Android:** Native Kotlin self-chaining `AlarmManager` engine using a high-importance double-pulse vibrating channel (`daily_habits_reminders_v2`) with at most 1 pending alarm per habit. Re-nudges every 5 minutes until marked **Done**, **Skipped**, **Snooze**d (30-minute pause before resuming), or local midnight (`00:00`). Supports Android exact alarms with graceful inexact fallback (`setAndAllowWhileIdle`).
  - **iOS:** Bounded 64-notification scheduler with `"Done"`, `"Skipped"`, and `"Snooze"` notification actions.
  - **Web & macOS:** Reminder UI is automatically hidden on unsupported desktop/web platforms.
- **Custom Icons & Nordic Calm Colors:** 12 curated icons and 10 WCAG 2.1 AA-verified Light/Dark palettes built on the **Nordic Calm** design system.
- **Streaks & Editable History:** Current and longest streaks, 7-day rolling strips, and Monday-first monthly calendars supporting past-day edits.
- **Hardened Local Persistence:** Versioned JSON envelopes (`SharedPreferencesAsync`) with monthly completion shards, size bounds, and fail-closed corruption recovery.

## Repository Layout

```text
.
├── .firebaserc          # Firebase project alias (daily-habits-97f8b)
├── firebase.json        # Firebase Hosting config (SPA rewrites & cache headers)
├── apps/
│   └── mobile/          # Flutter client (Android, iOS, macOS, Web)
├── docs/
│   ├── ci-and-deployment.md # GCP WIF, IAM roles, secrets & provisioning guide
│   ├── design-system.md # Nordic Calm tokens, WCAG contrast & widget catalog
│   ├── PROGRESS.md      # Completed milestones and roadmap
│   └── specs/           # UX and technical specs for each feature
└── scripts/
    └── provision-firebase-ci.sh # Idempotent GCP WIF/IAM & GitHub Actions setup
```

## Getting Started

### Prerequisites

- Flutter SDK (Dart `^3.14.0`, `material_ui ^1.12.0`)
- Xcode (for iOS / macOS builds) and/or Android SDK + `adb` (for Android builds)

### Setup & Run Locally

```bash
cd apps/mobile
cp config/dev.example.json config/dev.json
flutter pub get

# Run on a connected device or simulator
flutter run --dart-define-from-file=config/dev.json

# Or run on desktop / web
flutter run -d macos --dart-define-from-file=config/dev.json
flutter run -d chrome --dart-define-from-file=config/dev.json
```

> **iOS Physical Devices:** The Xcode project intentionally omits a hardcoded `DEVELOPMENT_TEAM`. Select your own Apple Developer Team in Xcode (*Runner → Signing & Capabilities → Team*) before running on a physical iPhone (iOS Simulator works without signing).

### Installing an In-Place Android Release Build

To upgrade an existing Android install without wiping local habit data, build a release APK and install with `adb install -r` (avoid `flutter install`, which uninstalls first):

```bash
cd apps/mobile
flutter build apk --release --dart-define-from-file=config/dev.json
adb -s <device-id> install -r build/app/outputs/flutter-apk/app-release.apk
```

### Distributing Builds via Firebase App Distribution

The repository is linked to Firebase project `daily-habits-97f8b` with Android and iOS apps registered under `dev.redbrogdon.dailyhabits` (config files only; no runtime Firebase SDKs are bundled):

- **Android:** `apps/mobile/android/app/google-services.json` (`1:313570217363:android:2804a98c49943c0716ec66`)
- **iOS:** `apps/mobile/ios/Runner/GoogleService-Info.plist` (`1:313570217363:ios:8fb70432ffd6935516ec66`)

From `apps/mobile/`:

```bash
# Android APK
flutter build apk --release --dart-define-from-file=config/dev.json
npx -y firebase-tools@latest appdistribution:distribute \
  build/app/outputs/flutter-apk/app-release.apk \
  --app 1:313570217363:android:2804a98c49943c0716ec66 \
  --release-notes "Release notes" \
  --testers "tester@example.com"

# iOS IPA (requires Ad Hoc or Enterprise signing in Xcode)
flutter build ipa --release --dart-define-from-file=config/dev.json
npx -y firebase-tools@latest appdistribution:distribute \
  build/ios/ipa/daily_habits.ipa \
  --app 1:313570217363:ios:8fb70432ffd6935516ec66 \
  --release-notes "Release notes" \
  --testers "tester@example.com"
```

**Automated Android CI Distribution:** The `distribute-android` job in `.github/workflows/deploy.yml` automatically builds a signed release APK and uploads it to Firebase App Distribution when code is pushed to `deploy` (and can also be triggered manually on `deploy` via *Run workflow*). It authenticates to Google Cloud using Workload Identity Federation (`GCP_WORKLOAD_IDENTITY_PROVIDER`, `GCP_SERVICE_ACCOUNT`, `FIREBASE_ANDROID_APP_ID` repository variables) and signs the APK using the `ANDROID_KEYSTORE_*` repository secrets. Optionally set the `FIREBASE_TESTER_GROUPS` repository variable (e.g., `testers`) to automatically notify a Firebase tester group on every upload.

### Hosting the Web Version on Firebase Hosting

`firebase.json` configures Firebase Hosting to serve `apps/mobile/build/web` on the linked project (`daily-habits-97f8b` / `https://daily-habits-97f8b.web.app`), with SPA rewrites to `/index.html` for `go_router` routes and `no-cache` headers on HTML/JS entrypoints (while caching static assets under `assets/`, `canvaskit/`, and `icons/`).

To build and deploy the web app manually:

```bash
# Build the release web bundle from apps/mobile/
cd apps/mobile
flutter build web --release --dart-define="APP_DISPLAY_NAME=Daily Habits" --dart-define="APP_ENV=prod"

# Deploy from the repository root (where firebase.json and .firebaserc live)
cd ../..
npx -y firebase-tools@latest deploy --only hosting
```

**Automated Web CI Deployment:** The `deploy-web` job in `.github/workflows/deploy.yml` automatically builds the Flutter web release bundle and deploys it to Firebase Hosting when code is pushed to `deploy` (and can also be triggered manually on `deploy` via *Run workflow*). It authenticates using the same Google Cloud Workload Identity Federation variables (`GCP_WORKLOAD_IDENTITY_PROVIDER`, `GCP_SERVICE_ACCOUNT`, with the service account granted `roles/firebasehosting.admin` and `roles/firebaseappdistro.admin` on `daily-habits-97f8b`).

See [docs/ci-and-deployment.md](docs/ci-and-deployment.md) for the full GCP WIF/IAM architecture, troubleshooting, and usage of the idempotent provisioning script (`./scripts/provision-firebase-ci.sh`).

## Verification & Testing

From `apps/mobile/`:

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-warnings
flutter test
flutter build web --no-pub
flutter build apk --release --no-pub
flutter build ios --no-codesign --no-pub
```

GitHub Actions (`.github/workflows/ci.yml`) runs formatting, static analysis, Flutter tests, and Web, Android, and iOS builds automatically on pushes to `main` and pull requests.

## Architecture & Documentation

Daily Habits uses a layered MVVM architecture (`ChangeNotifier` / `ValueNotifier`, `Command0` / `Command1`, `Result<T>`, `go_router`) with pure-Dart domain logic (`StreakCalculator`, `ReminderScheduleEngine`, `HabitValidator`) and stateful `Fake*` + `package:checks` tests.

- [CI/CD & Firebase Deployment Infrastructure](docs/ci-and-deployment.md) — GitHub Actions workflows, GCP Workload Identity Federation (WIF), IAM roles, Android signing secrets, and the [`scripts/provision-firebase-ci.sh`](scripts/provision-firebase-ci.sh) provisioning script.
- [Design System & Component Catalog](docs/design-system.md) — `Nordic Calm` tokens, Light/Dark WCAG 2.1 AA contrast table, reusable `lib/ui/core/ui/` widgets, and launcher/notification icons.
- [Project Progress Ledger](docs/PROGRESS.md) — Milestone history (`M0`–`M7`) and future roadmap.
- **Feature Specifications:**
  - [Daily Habits MVP](docs/specs/daily-habits-mvp/ux.md) ([Technical Contract](docs/specs/daily-habits-mvp/contract.md))
  - [Habit Icons & Colors](docs/specs/habit-icons-colors/ux.md) ([Technical Contract](docs/specs/habit-icons-colors/contract.md))
  - [Habit Skip Today](docs/specs/habit-skip-today/ux.md) ([Technical Contract](docs/specs/habit-skip-today/contract.md))
  - [Smart Reminder Nudges](docs/specs/smart-reminder-nudges/ux.md) ([Technical Contract](docs/specs/smart-reminder-nudges/contract.md))
