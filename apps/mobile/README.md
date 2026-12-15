# Daily Habits (`apps/mobile`)

Offline-first multi-platform Flutter client for **Daily Habits** (Android, iOS, macOS, and Web). See the repository root [README.md](../../README.md) and [docs/](../../docs/) for full architecture, design system, and feature specifications.

## Quick Start

```bash
cp config/dev.example.json config/dev.json
flutter pub get
flutter run --dart-define-from-file=config/dev.json
```

## Verification

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-warnings
flutter test
flutter build web --no-pub
```
