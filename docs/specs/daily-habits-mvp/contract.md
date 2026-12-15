# System & API Contract: `Daily Habits (MVP)`

- **Feature Slug:** `daily-habits-mvp`
- **Status:** `Implemented (main)`
- **Impacted Components:** `apps/mobile/` *(strictly single-app local-only topology; no new top-level workspace packages, services, agents, or Firebase directories)*
- **Companion UX Spec:** [`ux.md`](./ux.md)
- **Companion Schema:** `N/A` *(strictly local-only Flutter client; all domain models live inside `apps/mobile/lib/domain/models/`)*

---

## 1. Architecture & Boundary Decision Record (ADR)

### 1.1 Compute & Persistence Split
- **Local-Only On-Device Persistence (`apps/mobile/`):**
  - All habits, multi-year completion logs, and local app metadata persist strictly on-device via `LocalStorageService` (`SharedPreferencesAsync` + versioned `StorageEnvelope` JSON documents) inside `apps/mobile/`.
  - Completion history is partitioned into **monthly storage shards** (`dh_v1_completions_YYYY_MM`) separate from the habit catalog (`dh_v1_habits`) and metadata (`dh_v1_settings`). This supports unbounded multi-year history (`>= 365` days and across calendar years) while remaining well below the `512 KiB` per-key safety ceiling even at worst-case capacity (`200` habits completed daily).
  - **Future Migration Path:** All UI ViewModels depend exclusively on the abstract `HabitRepository` interface returning `Result<T>` domain models. Adding optional on-device JSON export/import or cloud sync later requires adding a repository implementation or sync coordinator without changing UI or domain contracts.
- **Firebase Client Essentials:** `N/A` *(zero Firebase Auth, App Check, Firestore, Storage, Hosting, or Firebase AI Logic in MVP)*.
- **Serverless Backend (`services/<name>/`):** `N/A` *(zero remote backend or third-party server secrets required)*.
- **AI Agent (`agents/<name>/`):** `N/A` *(zero LLM or multi-turn agent workflows in MVP)*.

### 1.2 Layered MVVM & Explicit Dependency Wiring (`apps/mobile/lib/`)
Daily Habits follows strict Flutter layered MVVM using SDK primitives (`ChangeNotifier`, `ValueListenable`, `Command0`/`Command1`, `Result<T>`, `InheritedWidget`) with **zero** third-party state-management, DI, or codegen packages (`riverpod`, `bloc`, `provider`, `get_it`, `freezed`, `json_serializable`, `build_runner`, `mockito`):

```text
apps/mobile/lib/
├── config/
│   ├── app_dependencies.dart          # InheritedWidget exposing LocalStorageService, HabitRepository, ReminderNotificationService
│   └── app_env.dart                   # --dart-define-from-file=config/<env>.json
├── domain/
│   ├── errors/
│   │   └── domain_error.dart          # DomainErrorCode enum + AppException
│   ├── models/
│   │   ├── daily_progress_summary.dart
│   │   ├── habit.dart                 # Habit, HabitDraft, HabitFrequency, HabitSchedule, HabitReminder
│   │   ├── habit_settings.dart        # HabitSettings
│   │   ├── habit_streak_summary.dart  # HabitStreakSummary, HabitDayStatus, HabitDayState
│   │   └── local_date.dart            # Calendar-validated, DST-safe YYYY-MM-DD value type
│   └── logic/
│       ├── habit_validator.dart       # Pure validation rules returning Result<void>
│       └── streak_calculator.dart     # Pure deterministic streak & progress calculations
├── data/
│   ├── repositories/
│   │   ├── habit_repository.dart      # Abstract interface + HabitStoreSnapshot + StorageHealthState
│   │   ├── local_habit_repository.dart # Single-source-of-truth in-memory cache + partitioned persistence
│   │   └── fake_habit_repository.dart # Deterministic in-memory test double
│   └── services/
│       ├── local_storage_service.dart # Hardened SharedPreferencesAsync wrapper + FakeLocalStorageService
│       ├── reminder_notification_service.dart # Abstract interface + NotificationPermissionStatus + NotificationSyncOutcome + deterministic ID hash
│       ├── flutter_local_notification_service.dart # iOS/Android implementation (zero dart:io)
│       ├── unsupported_reminder_notification_service.dart # Web/macOS no-op returning NOTIFICATION_UNSUPPORTED_PLATFORM
│       └── fake_reminder_notification_service.dart # Stateful test double recording scheduled/cancelled IDs
├── routing/
│   ├── app_router.dart                # StatefulShellRoute.indexedStack + push routes + kDebugMode workbench
│   └── routes.dart                    # Canonical route constants & URI builders
└── ui/
    ├── core/                          # Existing locked Nordic Calm theme + reusable component catalog + AppAdaptiveScaffold
    ├── today/                         # TodayScreen + TodayViewModel (replaces placeholder home/)
    ├── history/                       # HistoryScreen + HistoryViewModel
    ├── manage/                        # ManageScreen + ManageViewModel
    └── habit_detail/                  # HabitDetailScreen + HabitDetailViewModel + HabitFormScreen + HabitFormViewModel
```

- **Unified Repository Decision:** `HabitRepository` is the **single source of truth** owning both the habit catalog (`dh_v1_habits`), monthly completion shards (`dh_v1_completions_YYYY_MM`), and metadata (`dh_v1_settings`) behind one `Listenable` / `ValueListenable<HabitStoreSnapshot>`. Splitting `CompletionRepository` into a second store would risk split-brain caches during permanent habit deletion (which scrubs completions across shards) and corruption-recovery locking.
- **Decoupled Notification Coordination:** `HabitRepository` owns strictly on-device persistence and domain invariants. `ReminderNotificationService` owns OS permission checks, timezone resolution, and scheduled local notifications. Mutating ViewModels and app startup/resume lifecycle hooks persist to `HabitRepository` **first** and invoke `ReminderNotificationService` **second** so notification permission denial or scheduling failure never blocks saving a habit.

### 1.3 Local Development, Emulator & Upgrade Strategy
- **Zero Cloud Emulators Needed:** Runs 100% locally on iOS Simulator, Android Emulator, physical iOS/Android devices, macOS desktop, and Chrome Web via:
  ```bash
  flutter run --dart-define-from-file=config/dev.json
  ```
- **Platform Notification Parity:**
  - **iOS & Android:** Full `FlutterLocalNotificationService` scheduling via `flutter_local_notifications` + `timezone` + `flutter_timezone`.
  - **Web & macOS:** `UnsupportedReminderNotificationService` (selected via `kIsWeb` and `defaultTargetPlatform`—strictly **zero `dart:io` imports** anywhere in `lib/` so `flutter build web --no-pub` always compiles cleanly).
- **Physical Android In-Place Upgrade Rule:** Never use `flutter install` against an existing physical Android install (it uninstalls first and wipes `SharedPreferences`). Always upgrade in-place with `flutter build apk --release --dart-define-from-file=config/dev.json` followed by `adb -s <device-id> install -r build/app/outputs/flutter-apk/app-release.apk`.
- **Unit & Widget Testing Doubles:** All tests inject `FakeLocalStorageService`, `FakeHabitRepository`, and `FakeReminderNotificationService` with deterministic injected clocks (`DateTime Function()`) and assert with `package:checks` `^0.4.0`.

---

## 2. Authentication, Authorization & Trust Boundary

- **Required Client Headers (HTTP / SSE):** `N/A` *(no network transport or cloud endpoints)*.
- **Identity & Tenant Scoping:** `N/A` *(single-device, local-only personal app; no user accounts or multi-tenant isolation)*.
- **On-Device Trust Boundary (Untrusted Persistence Assumption):**
  - Treat all bytes read from `SharedPreferencesAsync` (`NSUserDefaults`, Android `DataStore`/XML preferences, browser `localStorage`) as **untrusted external input** (e.g., partial crash writes, browser devtools edits, restored backups, or future schema versions).
  - **Pre-`jsonDecode` Size Guard:** `LocalStorageService.readJson` MUST verify raw UTF-8 byte length is `<= maxEntryBytes` (`512 KiB`) **before** invoking `jsonDecode(raw)` to prevent parser memory/CPU exhaustion on corrupted entries.
  - **Strict Schema & Type Validation:** Every field decoded from `StorageEnvelope.payload` is validated via Dart 3 pattern matching (`case` + `when`), rejecting wrong runtime types, unknown enum strings, invalid calendar dates (e.g., `2026-02-30`), out-of-range times, duplicate habit IDs, or unsupported `schemaVersion != 1`.
  - **Non-Destructive Corruption Isolation:** Any unreadable or invalid storage entry transitions `HabitRepository` into `StorageHealthState.corrupted` without deleting or overwriting the underlying key. All mutating repository operations are rejected with `DomainErrorCode.storageCorrupted` while in this state so user data can never be silently clobbered.
  - **Human-Safe Error Surface:** UI surfaces strictly human-safe copy mapped from `DomainErrorCode`. Raw JSON fragments, storage keys, exception types, and stack traces are never displayed to end users.

### 2.1 Hardening of `LocalStorageService`
Existing `apps/mobile/lib/data/services/local_storage_service.dart` must be extended cleanly (preserving backward compatibility with existing tests) with three invariants:

1. **Typed Failure Kind on `StorageException`:**
   ```dart
   /// Categorizes low-level storage errors without brittle string matching.
   enum StorageFailureKind {
     /// Raw bytes exceeded read cap, JSON failed to parse, or envelope was invalid.
     corrupted,

     /// Encoded payload exceeded [kDefaultMaxStorageEntryBytes] on write.
     capacityExceeded,

     /// Underlying platform storage read, write, delete, or key-list failure.
     ioFailure,
   }

   final class StorageException implements Exception {
     const StorageException(
       this.message, {
       this.kind = StorageFailureKind.ioFailure,
     });

     final String message;
     final StorageFailureKind kind;
   }
   ```
2. **Pre-`jsonDecode` Byte Cap in `readJson`:**
   - Before calling `jsonDecode(raw)`, compute `utf8.encode(raw).length`. If `> maxEntryBytes`, return `Result.error(StorageException(..., kind: StorageFailureKind.corrupted))`.
   - `FormatException`, non-object root JSON, non-string keys, and `StorageEnvelope.fromJson` failures MUST emit `StorageFailureKind.corrupted`.
   - Write-side byte-cap violations MUST emit `StorageFailureKind.capacityExceeded`.
3. **Quarantine Copy Primitive (`quarantineRawEntry`):**
   ```dart
   /// Copies the raw string currently stored at [sourceKey] into [backupKey]
   /// (if present) and deletes [sourceKey] atomically inside the FIFO write
   /// queue. Returns `true` if a raw entry existed and was quarantined.
   Future<Result<bool>> quarantineRawEntry({
     required String sourceKey,
     required String backupKey,
   });
   ```
   - `quarantineRawEntry` copies the raw string verbatim without `jsonDecode`, truncating the backup copy to `maxEntryBytes` UTF-8 bytes if the corrupted raw string itself exceeded `maxEntryBytes`, writes `backupKey`, then removes `sourceKey`. Both `SharedPreferencesLocalStorageService` and `FakeLocalStorageService` must implement it identically.

---

## 3A. Cloud Firestore & Storage Schema (For `firebase-rules-specialist`)

`N/A` — Daily Habits MVP uses strictly local-only on-device persistence (see **Section 3B**). No `firebase/` directory, `firestore.rules`, `storage.rules`, or `firestore.indexes.json` files are created.

---

## 3B. On-Device Local Persistence Schema

### 3B.1 Key Partitioning & Capacity Budget
All entries are stored through `LocalStorageService` inside `StorageEnvelope` (`schemaVersion: 1`, `updatedAtIso`, `payload`). Internal safety caps are engineering rails and MUST NOT be surfaced as nagging `"Local-Only"` or quota banners in normal UI.

| Storage Key / Pattern | Purpose | Retention | Worst-Case Payload Math | Safety Cap |
| :--- | :--- | :--- | :--- | :--- |
| `dh_v1_habits` | Catalog of all active & archived `Habit` records | Persistent | `200` habits × ~`420` B (max 80-char title + 240-char note) ≈ `84 KiB` | `512 KiB` (~`6x` headroom) |
| `dh_v1_completions_YYYY_MM` | Monthly completion shard (e.g., `dh_v1_completions_2026_12`) | Unlimited multi-year (`>= 365` days; zero automatic pruning) | `200` habits × `31` days × `24` B ID ≈ `149 KiB` per month | `512 KiB` (~`3.4x` headroom) |
| `dh_v1_settings` | Lightweight device-local metadata (`lastKnownTimezone`, prompt flag) | Persistent | `< 512 B` | `512 KiB` |
| `dh_corrupt_backup_<epochMs>_<sourceKey>` | Forensic quarantine copy created ONLY on user-confirmed reset | Latest `3` backups retained (oldest deleted FIFO) | Bounded to `<= 512 KiB` each | `512 KiB` |

> **Why Monthly Shards Instead of Yearly Shards?** With `kDefaultMaxStorageEntryBytes = 512 KiB`, a yearly shard (`366` days) would breach `512 KiB` at ~`60` habits completed daily (~`527 KiB`). Partitioning by calendar month (`dh_v1_completions_YYYY_MM`) keeps even the hard maximum of `200` daily habits well below `150 KiB`, makes each daily check-in rewrite a single tiny (~`2–12 KiB`) key, and supports arbitrary multi-year history (`2024`, `2025`, `2026`, `2027`, ...).

### 3B.2 Envelope Schema (All `dh_v1_*` Keys)
```json
{
  "schemaVersion": 1,
  "updatedAtIso": "2026-12-03T18:20:00.000Z",
  "payload": {}
}
```

| Field | JSON Type | Required | Mutable on Update? | Validation & Bounds | On Violation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `schemaVersion` | `int` | Yes | **No** | Must equal `1` | `STORAGE_CORRUPTED` |
| `updatedAtIso` | `string` | Yes | Yes | Non-empty ISO-8601 UTC timestamp (`DateTime.tryParse != null`) | `STORAGE_CORRUPTED` |
| `payload` | `object` | Yes | Yes | JSON object with `String` keys | `STORAGE_CORRUPTED` |

### 3B.3 Key `dh_v1_habits` — Habit Catalog Payload
```json
{
  "schemaVersion": 1,
  "updatedAtIso": "2026-12-03T18:20:00.000Z",
  "payload": {
    "habits": [
      {
        "id": "hab_m4k2p8q1_a7f3c9b2",
        "title": "Eat a healthy breakfast",
        "note": "Oatmeal, fruit, and water before coffee.",
        "schedule": {
          "frequency": "daily",
          "weekdays": []
        },
        "reminder": {
          "hour": 8,
          "minute": 0
        },
        "sortOrder": 0,
        "isArchived": false,
        "createdAtIso": "2026-11-01T13:00:00.000Z",
        "updatedAtIso": "2026-12-03T18:20:00.000Z",
        "archivedAtIso": null
      }
    ]
  }
}
```

| Field | JSON Type | Required | Mutable on Update? | Validation & Bounds | On Violation (Read / Write) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `habits` | `array<object>` | Yes | Yes | Length `0..200`; all `id` values unique | `STORAGE_CORRUPTED` / `STORAGE_CAPACITY_EXCEEDED` |
| `habits[].id` | `string` | Yes | **No (Immutable)** | Matches `^[a-zA-Z0-9_-]{1,64}$`, not `'new'`, unique across catalog | `STORAGE_CORRUPTED` |
| `habits[].title` | `string` | Yes | Yes | Trimmed length `1..80`; single-line (CR/LF collapsed to space on write) | `STORAGE_CORRUPTED` / `VALIDATION_TITLE_EMPTY` or `VALIDATION_TITLE_TOO_LONG` |
| `habits[].note` | `string` | Yes | Yes | Trimmed length `0..240` (`""` when empty) | `STORAGE_CORRUPTED` / `VALIDATION_NOTE_TOO_LONG` |
| `habits[].timeOfDay` *(legacy, omitted on write)* | `string` (optional on read) | **No** | N/A (dropped on write) | Ignored if present as a `string` in legacy `v1` payloads so in-place device upgrades never fail; omitted by `toJson()` | `STORAGE_CORRUPTED` if present and non-`string` |
| `habits[].schedule` | `object` | Yes | Yes | Must contain `frequency` and `weekdays` | `STORAGE_CORRUPTED` |
| `habits[].schedule.frequency` | `string` | Yes | Yes | Enum: `"daily" \| "specific_weekdays"` | `STORAGE_CORRUPTED` |
| `habits[].schedule.weekdays` | `array<int>` | Yes | Yes | When `"daily"`: must be `[]`. When `"specific_weekdays"`: length `1..7`, distinct ints in `1..7` (ISO Mon..Sun), sorted ascending on write | `STORAGE_CORRUPTED` / `VALIDATION_WEEKDAYS_EMPTY` or `VALIDATION_WEEKDAYS_INVALID` |
| `habits[].reminder` | `object \| null` | Yes | Yes | `null` when disabled, or `{hour, minute}` object | `STORAGE_CORRUPTED` |
| `habits[].reminder.hour` | `int` | If non-null | Yes | Integer `0..23` (local wall-clock hour) | `STORAGE_CORRUPTED` / `VALIDATION_REMINDER_TIME_INVALID` |
| `habits[].reminder.minute` | `int` | If non-null | Yes | Integer `0..59` (local wall-clock minute) | `STORAGE_CORRUPTED` / `VALIDATION_REMINDER_TIME_INVALID` |
| `habits[].sortOrder` | `int` | Yes | Yes | Integer `>= 0` | `STORAGE_CORRUPTED` |
| `habits[].isArchived` | `bool` | Yes | Yes | Boolean | `STORAGE_CORRUPTED` |
| `habits[].createdAtIso` | `string` | Yes | **No (Immutable)** | Valid ISO-8601 UTC timestamp | `STORAGE_CORRUPTED` |
| `habits[].updatedAtIso` | `string` | Yes | Yes | Valid ISO-8601 UTC timestamp | `STORAGE_CORRUPTED` |
| `habits[].archivedAtIso` | `string \| null` | Yes | Yes | Must be valid ISO-8601 UTC string when `isArchived == true`; must be `null` when `isArchived == false` | `STORAGE_CORRUPTED` |

### 3B.4 Key `dh_v1_completions_YYYY_MM` — Monthly Completion Shard Payload
Key regex: `^dh_v1_completions_\d{4}_(0[1-9]|1[0-2])$` (e.g., `dh_v1_completions_2026_12`).

```json
{
  "schemaVersion": 1,
  "updatedAtIso": "2026-12-03T18:22:15.000Z",
  "payload": {
    "month": "2026-12",
    "days": {
      "2026-12-01": ["hab_m4k2p8q1_a7f3c9b2", "hab_m4k2p9z0_19e4b2a1"],
      "2026-12-03": ["hab_m4k2p8q1_a7f3c9b2"]
    }
  }
}
```

| Field | JSON Type | Required | Mutable on Update? | Validation & Bounds | On Violation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `month` | `string` | Yes | **No** | Matches `^\d{4}-(0[1-9]\|1[0-2])$` AND matches the shard key's `YYYY_MM` suffix | `STORAGE_CORRUPTED` |
| `days` | `object` | Yes | Yes | `0..31` entries; each key is a valid calendar `YYYY-MM-DD` date starting with `month + "-"` | `STORAGE_CORRUPTED` |
| `days[YYYY-MM-DD]` | `array<string>` | Yes | Yes | Non-empty deduplicated list of `habitId` strings matching `^[a-zA-Z0-9_-]{1,64}$`, sorted lexicographically on write (max `200` per day) | `STORAGE_CORRUPTED` |

- **Empty Day / Empty Shard Pruning:** When the last completion on a date is toggled off, remove that date key from `days`. When `days` becomes empty, delete the `dh_v1_completions_YYYY_MM` shard key via `LocalStorageService.delete(key: ...)`.
- **Orphan Habit ID Tolerance on Read:** If a completion shard references a `habitId` no longer present in `dh_v1_habits` (e.g., interrupted crash mid-delete), readers ignore unknown `habitId`s in UI/metrics rather than crashing, and `deleteHabit()` always cleans up all shards referencing the deleted `habitId`.

### 3B.5 Key `dh_v1_settings` — Local Metadata Payload
```json
{
  "schemaVersion": 1,
  "updatedAtIso": "2026-12-03T18:20:00.000Z",
  "payload": {
    "lastKnownTimezone": "America/New_York",
    "notificationsPermissionPrompted": false
  }
}
```

| Field | JSON Type | Required | Mutable on Update? | Validation & Bounds | On Violation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `lastKnownTimezone` | `string \| null` | Yes | Yes | `null` or trimmed non-empty string (`1..120` chars) | `STORAGE_CORRUPTED` |
| `notificationsPermissionPrompted` | `bool` | Yes | Yes | Boolean (`false` default when key absent) | `STORAGE_CORRUPTED` |

### 3B.6 Concurrency, Migration, Corruption & Calendar/DST Invariants
1. **FIFO Write Serialization:** Every mutating method on `LocalHabitRepository` chains through an internal non-poisoning FIFO mutex (on top of `LocalStorageService`'s FIFO write queue) so rapid double-taps on checkboxes or Undo snackbars never experience read-modify-write lost updates.
2. **Schema Versioning & Migration Strategy:**
   - Current schema version constant: `kHabitSchemaVersion = 1`.
   - Missing keys on first launch initialize cleanly in memory (`habits: []`, `completions: {}`, `settings: HabitSettings.defaults()`) without forcing eager empty disk writes until the user creates a habit or updates settings.
   - Any key with `schemaVersion > 1` or `< 1` is treated as `STORAGE_CORRUPTED` (preventing silent downgrade data loss). Future `v2` migrations will run an explicit `migrateV1ToV2()` transform inside `LocalHabitRepository.load()` before writing `schemaVersion: 2`.
3. **Non-Destructive Corruption Recovery Protocol:**
   - During `load()`, `LocalHabitRepository` scans `dh_v1_habits`, `dh_v1_settings`, and all keys returned by `listKeys(prefix: 'dh_v1_completions_')`.
   - If **any** key returns `StorageFailureKind.corrupted` or fails domain schema validation:
     - **Do NOT delete or overwrite any stored key.**
     - Record all failing key names in `StorageHealthState.corrupted(corruptedKeys: ...)` and return `Result.error(AppException(code: DomainErrorCode.storageCorrupted, ...))`.
     - While `healthState` is `corrupted`, every write method immediately returns `Result.error(AppException(code: DomainErrorCode.storageCorrupted))`.
   - Recovery options exposed to UI:
     - **`retryLoad()`:** Re-runs full storage load (transient read/decode retry).
     - **`resetCorruptedStorage()`:** Invoked **only** after explicit user confirmation via `showAppConfirmDialog`. For each corrupted key, calls `LocalStorageService.quarantineRawEntry(sourceKey: key, backupKey: 'dh_corrupt_backup_${epochMs}_$key')`, prunes old `dh_corrupt_backup_*` entries beyond the latest `3`, reloads remaining intact keys (or starts clean empty if `dh_v1_habits` was corrupted), and resets health to `ready`. If `dh_v1_habits` was reset, the caller also calls `reminderService.reconcileAll(const [])` so orphaned OS notifications are cleared.
4. **Calendar & DST Safety:**
   - All completion dates are canonical local calendar dates (`LocalDate`, `"YYYY-MM-DD"`), never UTC timestamps—preventing evening check-ins from shifting to tomorrow in UTC.
   - All day arithmetic (`addDays(delta)`) uses `DateTime.utc(year, month, day + delta)` so 23-hour spring-forward and 25-hour fall-back DST transitions never skip or duplicate a calendar day.
   - **Timezone Travel / Clock Skew:** If the device clock moves backward leaving previously recorded completion dates `> today`, read/streak calculations ignore future dates (`date > today`) without crashing or corrupting stored shards.

---

## 4. HTTP / Streaming API Contract (`services/<name>/`)

`N/A` — Strictly local-only Flutter client; zero HTTP/SSE endpoints.

---

## 5. ADK Agent Contract (`agents/<name>/`)

`N/A` — No AI agent in MVP scope.

---

## 6. Dart 3.14 Domain Models, Route Contract & Deterministic Rules

All public model classes MUST use Dart 3.14 immutable `final class` / `final class const` primary constructors (with `///` docs on every public declaring parameter and documented `this;` constructor body), pattern-matching `fromJson`, `toJson`, `copyWith`, value equality (`==`/`hashCode`), and zero code generation.

### 6.1 Core Value Types & Enums

#### `LocalDate` (`lib/domain/models/local_date.dart`)
```dart
/// Immutable local calendar date (`YYYY-MM-DD`) decoupled from time-of-day
/// and UTC offsets.
final class const LocalDate({
  /// Four-digit Gregorian calendar year (e.g., `2026`).
  required final int year,

  /// Month of the year (`1` = January .. `12` = December).
  required final int month,

  /// Day of the month (`1..31`).
  required final int day,
}) implements Comparable<LocalDate> {
  /// Creates a [LocalDate].
  this;

  factory LocalDate.fromDateTime(DateTime localDateTime);
  factory LocalDate.today([DateTime Function()? clock]);
  static LocalDate? tryParse(String raw); // Strictly validates YYYY-MM-DD + calendar round-trip
  factory LocalDate.parse(String raw);    // Throws FormatException on invalid date

  /// ISO-8601 weekday (`1` = Monday .. `7` = Sunday).
  int get weekday => DateTime.utc(year, month, day).weekday;

  /// Canonical `"YYYY-MM-DD"` string representation.
  String toIsoDate();

  /// Canonical `"YYYY-MM"` month key used for completion sharding.
  String toYearMonth();

  /// DST-safe date addition using UTC calendar arithmetic.
  LocalDate addDays(int delta);

  bool isBefore(LocalDate other);
  bool isAfter(LocalDate other);
  @override
  int compareTo(LocalDate other);
}
```
- **Validation invariant:** `LocalDate.tryParse` verifies `^\d{4}-\d{2}-\d{2}$` AND confirms `DateTime.utc(y, m, d)` round-trips to the exact same `(y, m, d)` (rejecting `2026-02-30`, `2026-13-01`, etc.).

#### `HabitFrequency` (`lib/domain/models/habit.dart`)
```dart
/// Repetition cadence for a [Habit].
enum HabitFrequency {
  daily(jsonValue: 'daily'),
  specificWeekdays(jsonValue: 'specific_weekdays');

  const HabitFrequency({required this.jsonValue});

  final String jsonValue;

  static HabitFrequency? tryFromJson(String value);
}
```

#### `HabitSchedule` & `HabitReminder` (`lib/domain/models/habit.dart`)
```dart
/// Schedule defining which local calendar days a [Habit] is expected.
final class HabitSchedule {
  const HabitSchedule.daily()
      : frequency = HabitFrequency.daily,
        weekdays = const <int>{};

  HabitSchedule.specificWeekdays(Iterable<int> weekdays)
      : frequency = HabitFrequency.specificWeekdays,
        weekdays = Set<int>.unmodifiable(weekdays);

  final HabitFrequency frequency;

  /// ISO-8601 weekdays (`1` = Monday .. `7` = Sunday). Always empty for [HabitFrequency.daily].
  final Set<int> weekdays;

  bool isScheduledOn(LocalDate date) => isScheduledOnWeekday(date.weekday);
  bool isScheduledOnWeekday(int isoWeekday) =>
      frequency == HabitFrequency.daily || weekdays.contains(isoWeekday);

  Map<String, Object?> toJson(); // Emits sorted List<int> for weekdays
  factory HabitSchedule.fromJson(Map<String, Object?> json);
}

/// Local wall-clock reminder time (`hour: 0..23`, `minute: 0..59`).
final class const HabitReminder({
  /// Local hour in 24-hour clock (`0..23`).
  required final int hour,

  /// Local minute (`0..59`).
  required final int minute,
}) {
  /// Creates a [HabitReminder].
  this;

  Map<String, Object?> toJson();
  factory HabitReminder.fromJson(Map<String, Object?> json);
}
```

#### `Habit` & `HabitDraft` (`lib/domain/models/habit.dart`)
```dart
/// Persisted daily habit entity.
final class const Habit({
  /// Immutable opaque URL-safe identifier (`^[a-zA-Z0-9_-]{1,64}$`, not `'new'`).
  required final String id,

  /// Trimmed human-readable habit title (`1..80` chars).
  required final String title,

  /// Trimmed optional habit note (`0..240` chars; `""` when omitted).
  required final String note,

  /// Daily or specific-weekday recurrence schedule.
  required final HabitSchedule schedule,

  /// Optional local wall-clock reminder (`null` when disabled).
  required final HabitReminder? reminder,

  /// Non-negative manual ordering index (`0..1000000`).
  required final int sortOrder,

  /// Whether the habit is archived (hidden from Today; read-only history).
  required final bool isArchived,

  /// Immutable UTC creation timestamp.
  required final DateTime createdAt,

  /// UTC timestamp of the latest mutation.
  required final DateTime updatedAt,

  /// UTC archive timestamp (`null` when active; non-null when archived).
  required final DateTime? archivedAt,
}) {
  /// Creates a [Habit].
  this;

  /// Local calendar date on which this habit was created.
  LocalDate get createdLocalDate => LocalDate.fromDateTime(createdAt.toLocal());

  Habit copyWith(...);
  Map<String, Object?> toJson();
  factory Habit.fromJson(Map<String, Object?> json); // Accepts & ignores optional legacy `timeOfDay` String
}

/// Mutable-free create/update input payload validated by [HabitValidator].
final class const HabitDraft({
  required final String title,
  final String note = '',
  final HabitSchedule schedule = const HabitSchedule.daily(),
  final HabitReminder? reminder,
}) {
  /// Creates a [HabitDraft].
  this;
}

/// Device-local metadata persisted under `dh_v1_settings`.
final class const HabitSettings({
  /// Most recently observed IANA timezone identifier (e.g., `"America/New_York"`).
  final String? lastKnownTimezone,

  /// Whether the user has already been prompted for OS notification permission.
  final bool notificationsPermissionPrompted = false,
}) {
  /// Creates a [HabitSettings] instance.
  this;

  /// Default metadata used when `dh_v1_settings` does not exist yet.
  const HabitSettings.defaults() : this();

  HabitSettings copyWith(...);
  Map<String, Object?> toJson();
  factory HabitSettings.fromJson(Map<String, Object?> json);
}
```
- **ID Generation Strategy (`LocalHabitRepository`):** Generates URL-safe IDs formatted as `hab_<base36UtcMillis>_<8RandomHexChars>` via `Random.secure()` (guaranteed `<= 25` chars, matches `^[a-zA-Z0-9_-]{1,64}$`, zero third-party UUID dependency).
- **Form Draft Reminder UX Rule:** Persisted `Habit.reminder` is nullable (`null` = off). Inside `HabitFormViewModel`, maintain local draft state `reminderEnabled: bool`, `reminderHour: int`, and `reminderMinute: int` (defaulting `reminderHour` to `8` (`08:00`) and `reminderMinute` to `0` when initially off) so toggling the reminder switch off and back on while editing preserves the user's chosen time without persisting dead disabled objects.

### 6.2 Streak Engine, Day States & Daily Progress Summary

#### `HabitDayState`, `HabitDayStatus`, `HabitStreakSummary` (`lib/domain/models/habit_streak_summary.dart`)
```dart
/// Per-day visual and semantic completion status for a single habit.
enum HabitDayState {
  /// Habit was completed on this date (includes bonus unscheduled completions).
  completed,

  /// Date is `today`, habit is scheduled, and not yet completed.
  pending,

  /// Date is `< today`, `>= habit.createdLocalDate`, scheduled, and not completed.
  missed,

  /// Date is `<= today`, `>= habit.createdLocalDate`, not scheduled, and not completed.
  notScheduled,

  /// Date is `< habit.createdLocalDate` and not completed (avoids false missed dots on new habits).
  beforeCreated,

  /// Date is `> today` (future calendar cells; non-interactive).
  future,
}

final class const HabitDayStatus({
  required final LocalDate date,
  required final HabitDayState state,
}) {
  /// Creates a [HabitDayStatus].
  this;
}

final class const HabitStreakSummary({
  /// Active consecutive completion run (`>= 0`).
  required final int currentStreak,

  /// Longest historical consecutive completion run (`>= currentStreak`).
  required final int bestStreak,

  /// Total logged completions for this habit on dates `<= today`.
  required final int totalCompletions,

  /// Ordered 7-day window `[today - 6, ..., today]` (oldest to newest).
  required final List<HabitDayStatus> last7Days,
}) {
  /// Creates a [HabitStreakSummary].
  this;
}
```

#### Deterministic `StreakCalculator` Algorithms (`lib/domain/logic/streak_calculator.dart`)
Let `validCompleted = completedDates.where((d) => !d.isAfter(today)).toSet()`.

1. **Per-Day Classification (`classifyDay(habit, date, completedDates, today)`):**
   - If `date.isAfter(today)` → `HabitDayState.future`
   - Else if `completedDates.contains(date)` → `HabitDayState.completed` *(takes precedence even on unscheduled rest days or backfilled dates before `createdLocalDate`)*
   - Else if `date == today && habit.schedule.isScheduledOn(date)` → `HabitDayState.pending`
   - Else if `date.isBefore(habit.createdLocalDate)` → `HabitDayState.beforeCreated`
   - Else if `habit.schedule.isScheduledOn(date)` → `HabitDayState.missed`
   - Else → `HabitDayState.notScheduled`

2. **`currentStreak` Algorithm (Today-Pending Grace + Unscheduled-Day Skip):**
   - If `validCompleted.isEmpty` → return `0`.
   - Let `earliest = validCompleted.reduce((a, b) => a.isBefore(b) ? a : b)`.
   - Anchor selection: `LocalDate cursor = validCompleted.contains(today) ? today : today.addDays(-1);`
     *(If today is scheduled and not yet checked off, walking from `today - 1` preserves the active streak from yesterday until midnight!)*
   - `int streak = 0;`
   - Loop while `!cursor.isBefore(earliest)`:
     - If `validCompleted.contains(cursor)`: `streak += 1; cursor = cursor.addDays(-1);`
     - Else if `!habit.schedule.isScheduledOn(cursor)`: `cursor = cursor.addDays(-1);` *(unscheduled rest day does not break streak)*
     - Else: `break;` *(first missed scheduled day terminates the active run)*
   - Return `streak`.

3. **`bestStreak` Algorithm (Guaranteed `bestStreak >= currentStreak`):**
   - If `validCompleted.isEmpty` → return `0`.
   - Sort `List<LocalDate> sorted = validCompleted.toList()..sort();`.
   - `int best = 1; int run = 1;`
   - For `int i = 1; i < sorted.length; i++`:
     - Check whether any date `d` strictly between `sorted[i - 1]` and `sorted[i]` satisfies `habit.schedule.isScheduledOn(d)`.
     - If **no** scheduled day was missed strictly between them: `run += 1;`
     - Else: `run = 1;`
     - If `run > best`: `best = run;`
   - Return `best`.

4. **`DailyProgressSummary` (`lib/domain/models/daily_progress_summary.dart`):**
   - Computed over **active** (`!isArchived`) habits for any target `date`:
     - `scheduledCount`: count of active habits where `schedule.isScheduledOn(date)` is `true`.
     - `completedScheduledCount`: count of active habits scheduled on `date` AND completed on `date`.
     - `bonusCompletedCount`: count of active habits NOT scheduled on `date` AND completed on `date`.
     - `totalCompletedCount`: `completedScheduledCount + bonusCompletedCount`.
     - `completionPercent`: `scheduledCount == 0 ? 0 : ((completedScheduledCount * 100) / scheduledCount).round().clamp(0, 100)` — drives `LinearProgressIndicator.value` (`scheduledCount == 0 ? 0.0 : completedScheduledCount / scheduledCount`) and `semanticsValue: '$completionPercent'` (`"0"`–`"100"` numeric string required by Flutter 3.50).
     - `isRestDay`: `scheduledCount == 0`.

### 6.3 Past-Day Editing & Calendar Scope Rules
- **Toggleable Date Range:** Active habits may be toggled on **any non-future date** (`date <= today` and `date.year >= 2000`) from Today, History Day Summary, and Habit Detail Calendar.
- **Future Dates:** Disallowed in UI (`HabitDayState.future`, non-interactive) and rejected by `HabitRepository.setCompletion` / `toggleCompletion` with `DomainErrorCode.validationFutureDateNotAllowed`.
- **Unscheduled Habits on Today:** Rendered in a collapsible `"Not scheduled today"` section and **bonus-toggleable** (logging a completion for `today` with Undo toast and updating `bonusCompletedCount`).
- **Archived Habits:** Hidden from Today checklist; viewable in Manage (`?filter=archived`) and Habit Detail (`/habits/:habitId`) as **read-only history**. Attempting to toggle completions on an archived habit returns `DomainErrorCode.habitArchivedCompletionDisallowed` (user must Unarchive first).
- **Monthly Calendar Navigation:** Users can browse backward across all recorded monthly shards (and at least 12+ months prior to `today`, down to `2000-01`) and cannot advance past `today`'s current month.

### 6.4 Declarative `go_router` Route Contract (`lib/routing/routes.dart`)
Primary tabs live inside a 3-branch `StatefulShellRoute.indexedStack` hosted by a full-screen `AppAdaptiveScaffold` (`NavigationBar` `< 600dp`, `NavigationRail` `>= 600dp`) added to `lib/ui/core/ui/app_navigation_shell.dart`:

| Constant / Helper | Path Pattern | Presentation | Parameters / Query Params | Guard / Fallback |
| :--- | :--- | :--- | :--- | :--- |
| `Routes.home` | `'/'` | Shell Branch 0 (Today) | None | Default initial route |
| `Routes.history` | `'/history'` | Shell Branch 1 (History) | None | Preserves shell index |
| `Routes.manage` | `'/manage'` | Shell Branch 2 (Manage) | Optional `?filter=active\|archived` (default `active`) | Unknown `filter` defaults to `active` |
| `Routes.habitNew` | `'/habits/new'` | Top-level push route | None | Always opens a blank create-habit form |
| `Routes.habitDetailPattern` / `Routes.habitDetail(id)` | `'/habits/:habitId'` | Top-level push route | Path param `habitId` | Missing/unknown ID renders `HABIT_NOT_FOUND` state with `"Back to Today"` CTA |
| `Routes.habitEditPattern` / `Routes.habitEdit(id)` | `'/habits/:habitId/edit'` | Top-level push route | Path param `habitId` | Missing/unknown ID renders `HABIT_NOT_FOUND` state with `"Back to Today"` CTA |
| `Routes.designSystem` | `'/dev/design-system'` | Top-level push route | None | Registered strictly behind `if (kDebugMode)` |

- **Router Error Fallback:** `GoRouter.errorBuilder` renders a safe recovery screen routing back to `Routes.home`.
- **Modal Route Safety:** All confirmation dialogs (Delete, Archive, Reset Corrupted Data) and optional quick-action sheets MUST open via `showAppConfirmDialog` / `showAppModalSheet` and dismiss strictly via `popOwnModalRoute` (`lib/ui/core/ui/app_feedback_states.dart`).

### 6.5 Deterministic Validation Bounds & Error Code Catalog (`lib/domain/errors/domain_error.dart`)
```dart
/// Deterministic domain and infrastructure error codes shared across
/// repositories, services, ViewModels, and UI error mappers.
enum DomainErrorCode {
  validationTitleEmpty('VALIDATION_TITLE_EMPTY'),
  validationTitleTooLong('VALIDATION_TITLE_TOO_LONG'),
  validationNoteTooLong('VALIDATION_NOTE_TOO_LONG'),
  validationWeekdaysEmpty('VALIDATION_WEEKDAYS_EMPTY'),
  validationWeekdaysInvalid('VALIDATION_WEEKDAYS_INVALID'),
  validationReminderTimeInvalid('VALIDATION_REMINDER_TIME_INVALID'),
  validationFutureDateNotAllowed('VALIDATION_FUTURE_DATE_NOT_ALLOWED'),
  validationReorderInvalid('VALIDATION_REORDER_INVALID'),
  habitNotFound('HABIT_NOT_FOUND'),
  habitArchivedCompletionDisallowed('HABIT_ARCHIVED_COMPLETION_DISALLOWED'),
  storageCorrupted('STORAGE_CORRUPTED'),
  storageCapacityExceeded('STORAGE_CAPACITY_EXCEEDED'),
  storageReadFailed('STORAGE_READ_FAILED'),
  storageWriteFailed('STORAGE_WRITE_FAILED'),
  notificationPermissionDenied('NOTIFICATION_PERMISSION_DENIED'),
  notificationUnsupportedPlatform('NOTIFICATION_UNSUPPORTED_PLATFORM'),
  notificationScheduleFailed('NOTIFICATION_SCHEDULE_FAILED');

  const DomainErrorCode(this.code);
  final String code;
}

/// Typed exception carried inside `Result.error(...)` across all app layers.
final class const AppException({
  /// Machine-readable deterministic error code.
  required final DomainErrorCode code,

  /// Human-safe message suitable for display (never raw JSON or stack traces).
  required final String userMessage,

  /// Optional non-sensitive diagnostic metadata for tests/logs (never rendered raw).
  final Map<String, Object?> details = const <String, Object?>{},
}) implements Exception {
  /// Creates an [AppException].
  this;
}
```

| `DomainErrorCode` | String Code | Trigger Condition | Blocking? | Default Human-Safe UI Copy |
| :--- | :--- | :--- | :--- | :--- |
| `validationTitleEmpty` | `VALIDATION_TITLE_EMPTY` | `title.trim().isEmpty` | Blocks save | `"Enter a habit name."` |
| `validationTitleTooLong` | `VALIDATION_TITLE_TOO_LONG` | `title.trim().length > 80` | Blocks save | `"Habit name must be 80 characters or fewer."` |
| `validationNoteTooLong` | `VALIDATION_NOTE_TOO_LONG` | `note.trim().length > 240` | Blocks save | `"Note must be 240 characters or fewer."` |
| `validationWeekdaysEmpty` | `VALIDATION_WEEKDAYS_EMPTY` | `specificWeekdays` with `weekdays.isEmpty` | Blocks save | `"Choose at least one day of the week."` |
| `validationWeekdaysInvalid` | `VALIDATION_WEEKDAYS_INVALID` | Any weekday `< 1` or `> 7` | Blocks save | `"Choose valid days of the week."` |
| `validationReminderTimeInvalid` | `VALIDATION_REMINDER_TIME_INVALID` | `hour` not `0..23` or `minute` not `0..59` | Blocks save | `"Choose a valid reminder time."` |
| `validationFutureDateNotAllowed` | `VALIDATION_FUTURE_DATE_NOT_ALLOWED` | Completion toggle for `date > today` or `date.year < 2000` | Blocks toggle | `"You can only log habits for today or past days."` |
| `validationReorderInvalid` | `VALIDATION_REORDER_INVALID` | Reorder list missing, duplicating, or containing unknown/archived IDs | Blocks reorder | `"Unable to save the new order. Please try again."` |
| `habitNotFound` | `HABIT_NOT_FOUND` | Unknown `habitId` on get/update/archive/delete/toggle | Blocks op | `"This habit could not be found."` |
| `habitArchivedCompletionDisallowed` | `HABIT_ARCHIVED_COMPLETION_DISALLOWED` | Attempt to toggle completion on an archived habit | Blocks toggle | `"Unarchive this habit to update its check-ins."` |
| `storageCorrupted` | `STORAGE_CORRUPTED` | Corrupt JSON, oversized read, bad `schemaVersion`, or invalid record schema | Blocks writes until Retry or confirmed Reset | `"Saved habit data could not be read. Retry or reset to start fresh."` |
| `storageCapacityExceeded` | `STORAGE_CAPACITY_EXCEEDED` | Total habits `> 200` or encoded key `> 512 KiB` | Blocks write | `"You have reached the maximum number of habits stored on this device."` |
| `storageReadFailed` | `STORAGE_READ_FAILED` | Platform storage read or `listKeys` IO failure | Retryable load | `"Could not load your habits right now. Please try again."` |
| `storageWriteFailed` | `STORAGE_WRITE_FAILED` | Platform storage write or delete IO failure | Retryable write | `"Could not save your changes right now. Please try again."` |
| `notificationPermissionDenied` | `NOTIFICATION_PERMISSION_DENIED` | OS notification permission denied on iOS/Android | **Non-blocking** (habit still saved) | `"Habit saved, but notifications are turned off. Enable notifications in device Settings, then check again."` |
| `notificationUnsupportedPlatform` | `NOTIFICATION_UNSUPPORTED_PLATFORM` | Reminder scheduled on Web or macOS | **Non-blocking** (habit still saved) | `"Habit saved. Daily reminders fire on iOS and Android devices."` |
| `notificationScheduleFailed` | `NOTIFICATION_SCHEDULE_FAILED` | Native plugin init, timezone lookup, or `zonedSchedule` threw | **Non-blocking** (habit still saved) | `"Habit saved, but the reminder could not be scheduled. Try saving again later."` |

---

## 7. Typed Repository & Service Contracts

### 7.1 `HabitRepository` (`lib/data/repositories/habit_repository.dart`)
```dart
/// Persistence health status for non-destructive corruption handling.
sealed class StorageHealthState {
  const StorageHealthState();
}

final class const StorageHealthLoading() extends StorageHealthState {
  /// Creates a loading health state.
  this;
}

final class const StorageHealthReady() extends StorageHealthState {
  /// Creates a ready health state.
  this;
}

final class const StorageHealthCorrupted({
  /// Internal list of storage keys that failed validation (never shown raw to users).
  required final List<String> corruptedKeys,
}) extends StorageHealthState {
  /// Creates a corrupted health state.
  this;
}

/// Immutable atomic snapshot exposed reactively by [HabitRepository].
final class const HabitStoreSnapshot({
  /// Current storage health status.
  required final StorageHealthState health,

  /// All habits ordered by `sortOrder` ascending, then `createdAt` ascending.
  required final List<Habit> habits,

  /// Map from local calendar date to unmodifiable set of completed habit IDs.
  required final Map<LocalDate, Set<String>> completionsByDate,

  /// Persisted device-local settings metadata.
  required final HabitSettings settings,
}) {
  /// Creates a [HabitStoreSnapshot].
  this;

  List<Habit> get activeHabits;
  List<Habit> get archivedHabits;
  Habit? habitById(String habitId);
  bool isCompleted(String habitId, LocalDate date);
  Set<LocalDate> completedDatesForHabit(String habitId);
}

/// Single-source-of-truth on-device repository for habits, monthly completion
/// shards, and settings metadata.
abstract interface class HabitRepository {
  /// Observable reactive snapshot updated atomically on every load/mutation.
  ValueListenable<HabitStoreSnapshot> get snapshot;

  /// Loads `dh_v1_habits`, `dh_v1_settings`, and all `dh_v1_completions_*` shards.
  /// Idempotent; never overwrites corrupted keys.
  Future<Result<HabitStoreSnapshot>> load();

  /// Silently re-reads storage without emitting [StorageHealthLoading] (used on
  /// app resume and background notification-action sync). Preserves an existing
  /// [StorageHealthReady] snapshot on transient read failures.
  Future<Result<HabitStoreSnapshot>> reload();

  /// Explicitly retries loading storage after [StorageHealthCorrupted] or read failure.
  Future<Result<HabitStoreSnapshot>> retryLoad();

  /// Quarantines corrupted raw entries into `dh_corrupt_backup_*` keys (retaining
  /// latest 3 backups), clears corrupted primary keys, and restores ready state.
  /// MUST only be invoked after explicit user confirmation.
  Future<Result<HabitStoreSnapshot>> resetCorruptedStorage();

  /// Validates and persists a new active [Habit] appended at the end of `sortOrder`.
  Future<Result<Habit>> createHabit(HabitDraft draft);

  /// Validates and persists updates to an existing habit (`title`, `note`,
  /// `schedule`, `reminder`). Preserves `id`, `sortOrder`, `createdAt`.
  Future<Result<Habit>> updateHabit({
    required String habitId,
    required HabitDraft draft,
  });

  /// Sets `isArchived = true` and records `archivedAt = clock().toUtc()`.
  Future<Result<Habit>> archiveHabit(String habitId);

  /// Sets `isArchived = false`, clears `archivedAt`, and appends to active `sortOrder`.
  Future<Result<Habit>> unarchiveHabit(String habitId);

  /// Permanently removes [habitId] from `dh_v1_habits` AND scrubs [habitId] from
  /// every monthly completion shard containing it.
  Future<Result<void>> deleteHabit(String habitId);

  /// Reassigns contiguous `0..n-1` `sortOrder` values for all active habits matching
  /// [orderedActiveHabitIds]. Validates exact set equality with current active IDs.
  Future<Result<List<Habit>>> reorderActiveHabits(
    List<String> orderedActiveHabitIds,
  );

  /// Toggles completion for [habitId] on [date] and returns the new `isCompleted`
  /// boolean (`true` = now completed, `false` = now unchecked).
  Future<Result<bool>> toggleCompletion({
    required String habitId,
    required LocalDate date,
  });

  /// Explicitly sets completion state for [habitId] on [date] (used for idempotent
  /// Undo actions after check-in/uncheck).
  Future<Result<bool>> setCompletion({
    required String habitId,
    required LocalDate date,
    required bool isCompleted,
  });

  /// Persists updated device-local settings (`lastKnownTimezone`, permission prompt flag).
  Future<Result<HabitSettings>> updateSettings(HabitSettings settings);

  /// Releases internal [ValueNotifier] resources.
  void dispose();
}
```
- **Implementations:**
  - `LocalHabitRepository({required LocalStorageService storage, DateTime Function()? clock, String Function()? idGenerator})` — production repository backed by `LocalStorageService` with FIFO mutation serialization, in-memory cache consistency, and rollback on storage write error (never mutates `snapshot` until `LocalStorageService.writeJson` succeeds!).
  - `FakeHabitRepository` — deterministic in-memory test double supporting initial seed habits/completions, simulated failure injection (`nextErrorCode`), and simulated `corrupted` health state for widget/unit tests.

### 7.2 `ReminderNotificationService` (`lib/data/services/reminder_notification_service.dart`)
```dart
/// Runtime OS notification authorization state.
enum NotificationPermissionStatus {
  /// Notifications are authorized by the OS.
  granted,

  /// Notifications were denied or disabled in OS settings.
  denied,

  /// User has not yet been prompted (or OS status cannot be determined before request).
  notDetermined,

  /// Target platform does not support MVP local scheduling (Web, macOS).
  unsupported,
}

/// Non-throwing outcome returned when syncing reminders for one or more habits.
final class const NotificationSyncOutcome({
  /// Effective permission status observed during sync.
  required final NotificationPermissionStatus permissionStatus,

  /// Number of individual OS reminder triggers scheduled (1 per daily habit,
  /// 1 per selected weekday for specific-weekday habits).
  required final int scheduledTriggerCount,

  /// Optional non-blocking warning error (`NOTIFICATION_PERMISSION_DENIED`,
  /// `NOTIFICATION_UNSUPPORTED_PLATFORM`, or `NOTIFICATION_SCHEDULE_FAILED`).
  final AppException? warning,
}) {
  /// Creates a [NotificationSyncOutcome].
  this;

  bool get hasWarning => warning != null;
}

/// Platform-agnostic local reminder scheduling service.
///
/// Must contain ZERO `dart:io` imports so Web targets compile cleanly.
abstract interface class ReminderNotificationService {
  /// Initializes the local notification plugin, Android notification channel,
  /// and timezone database without triggering an OS permission dialog.
  /// [onNotificationTap] receives the habit ID payload when a user taps a reminder;
  /// [onMarkHabitDone] receives the habit ID when the `"Mark done"` action is tapped
  /// in the foreground or on cold launch.
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function(String habitId)? onMarkHabitDone,
  });

  /// Reads the current OS notification permission state without prompting.
  Future<NotificationPermissionStatus> getPermissionStatus();

  /// Requests OS notification permission on iOS/Android.
  /// Returns [NotificationPermissionStatus.unsupported] on Web/macOS.
  Future<NotificationPermissionStatus> requestPermission();

  /// Cancels all 8 possible notification slots for [habit.id] and, if
  /// `!habit.isArchived && habit.reminder != null`, schedules fresh repeating
  /// trigger(s) in the current local IANA timezone.
  Future<NotificationSyncOutcome> syncHabit(Habit habit);

  /// Cancels all 8 possible notification slots (`0..7`) for [habitId].
  Future<Result<void>> cancelHabit(String habitId);

  /// Reconciles all OS scheduled notifications against [habits]: refreshes the
  /// device's local IANA timezone, cancels any pending notifications not belonging
  /// to active reminder-enabled habits, and ensures every active habit with a
  /// non-null reminder is scheduled accurately.
  Future<NotificationSyncOutcome> reconcileAll(List<Habit> habits);

  /// Returns the current device IANA timezone identifier (e.g., `"America/New_York"`),
  /// or `null` on unsupported platforms.
  Future<String?> currentTimezoneIdentifier();
}
```
- **Implementations:**
  - `FlutterLocalNotificationService` — used when `!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)`.
  - `UnsupportedReminderNotificationService` — used on Web (`kIsWeb`), macOS, Linux, and Windows; returns `NotificationPermissionStatus.unsupported` and `AppException(code: DomainErrorCode.notificationUnsupportedPlatform)` cleanly without throwing.
  - `FakeReminderNotificationService` — in-memory test double recording `scheduledTriggers` (`Map<int, ScheduledTriggerRecord>`), `cancelledIds`, and configurable `permissionStatus` / `shouldFailSchedule` flags.
- **No Extra Native Plugins:** Deliberately omits `app_settings` or URL launcher plugins. When `NOTIFICATION_PERMISSION_DENIED` occurs, UI surfaces a calm warning banner with `"Check again"` (calling `getPermissionStatus()` + `reconcileAll()`) and `"Dismiss"` plus Settings guidance copy.

---

## 8. Local Reminder Notifications & Android/iOS Platform Configuration Contract

### 8.1 Notification `pubspec.yaml` Dependencies (`apps/mobile/pubspec.yaml`)
Add these three dependencies (verified compatible with Dart `^3.14.0` and Flutter `3.50+`):
```yaml
dependencies:
  flutter_local_notifications: ^21.0.0
  timezone: ^0.11.0
  flutter_timezone: ^5.0.0
```
- **Critical API Invariants:**
  1. **`flutter_local_notifications` `^21.0.0` (v20+ named-parameter API):** Use named parameters on `initialize(settings: ..., onDidReceiveNotificationResponse: ...)`, `zonedSchedule(id: ..., title: ..., body: ..., scheduledDate: ..., notificationDetails: ..., androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, matchDateTimeComponents: ..., payload: ...)`, and `cancel(id: ...)`. Do **not** pass the removed `uiLocalNotificationDateInterpretation` parameter.
  2. **`flutter_timezone` `^5.0.0`:** `await FlutterTimezone.getLocalTimezone()` returns `TimezoneInfo`; read `timezoneInfo.identifier` (e.g., `"America/New_York"`), NOT a raw `String`. Wrap `tz.getLocation(identifier)` in a fallback to `tz.UTC` if an unfamiliar platform alias appears, logging/returning `NOTIFICATION_SCHEDULE_FAILED` only if scheduling itself fails.
  3. **Zero `dart:io` Imports:** Select `FlutterLocalNotificationService` vs. `UnsupportedReminderNotificationService` strictly via `package:flutter/foundation.dart` (`kIsWeb`, `defaultTargetPlatform`).

### 8.2 Deterministic 32-Bit Positive Notification ID Mapping
Both Android (`AlarmManager`) and iOS (`UNNotificationRequest`) identify scheduled notifications by a positive 32-bit signed integer (`1..2147483647`). Define a pure top-level helper in `reminder_notification_service.dart`:

- **Slot Convention per `habitId`:**
  - `slot = 0`: Daily repeating trigger (`DateTimeComponents.time`).
  - `slot = 1..7`: Weekly repeating trigger (`DateTimeComponents.dayOfWeekAndTime`) for ISO weekday `1` (Mon) .. `7` (Sun).
- **FNV-1a 32-bit Hash -> Slot-Partitioned ID:**
  ```dart
  /// Computes a deterministic positive 32-bit signed notification ID for
  /// [habitId] and [slot] (`0` for daily, `1..7` for ISO weekdays Mon..Sun).
  int notificationIdForHabitSlot(String habitId, int slot) {
    RangeError.checkValueInInterval(slot, 0, 7, 'slot');
    int hash = 0x811c9dc5;
    for (final int byte in utf8.encode(habitId)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    int base = (hash & 0x0FFFFFFF) << 3; // 28 hash bits << 3 => <= 0x7FFFFFF8
    if (base == 0) {
      base = 8; // Guarantee strictly positive ID >= 8
    }
    return base | (slot & 0x07);
  }
  ```
- **Guarantees:**
  - Every returned ID lies strictly in `[8, 2147483647]` (`0x7FFFFFFF`).
  - All 8 slots (`0..7`) for any `habitId` are mathematically disjoint, so `cancelHabit(habitId)` deterministically cancels every slot `0..7` even if the user switches a habit from `daily` to `specificWeekdays` or changes weekdays.
  - Across `200` habits in `268,435,455` buckets, birthday-paradox collision probability is `< 0.008%`.

### 8.3 Scheduling Content, Channel & Trigger Computation
- **Android Notification Channel:**
  - `channelId`: `'daily_habits_reminders'`
  - `channelName`: `'Habit Reminders'`
  - `channelDescription`: `'Daily and weekly reminders for your active habits.'`
  - `importance`: `Importance.defaultImportance`, `priority`: `Priority.defaultPriority`
- **Notification Copy, Tap Payload & "Mark done" Action Button:**
  - `title`: `habit.title`
  - `body`: If `habit.note.isNotEmpty`, use `habit.note`; otherwise `'Time for your habit check-in.'`
  - `payload`: `habit.id` *(validated via `HabitValidator.isValidHabitId` before acting; tapping the notification body routes to `Routes.habitDetail(habitId)` if the habit exists, else `Routes.home`)*.
  - **Action Constants (`reminder_notification_service.dart`):**
    - `kHabitReminderCategoryId = 'daily_habits_reminder'`
    - `kNotificationActionMarkDone = 'mark_done'`
  - **Android Action (`AndroidNotificationDetails.actions`):** `AndroidNotificationAction(kNotificationActionMarkDone, 'Mark done', showsUserInterface: false, cancelNotification: true)` — dismisses the notification and executes in the background without foregrounding the app.
  - **iOS Action (`DarwinInitializationSettings.notificationCategories` & `DarwinNotificationDetails.categoryIdentifier`):** Register `DarwinNotificationCategory(kHabitReminderCategoryId, actions: [DarwinNotificationAction.plain(kNotificationActionMarkDone, 'Mark done')])` (non-foreground background action) and attach `categoryIdentifier: kHabitReminderCategoryId` to scheduled `DarwinNotificationDetails`.
  - **Background Action Entrypoint & Live Foreground Sync:**
    - Pass a top-level `@pragma('vm:entry-point')` `handleBackgroundNotificationResponse(NotificationResponse response)` to `_plugin.initialize(..., onDidReceiveBackgroundNotificationResponse: ...)`.
    - When `response.notificationResponseType == NotificationResponseType.selectedNotificationAction && response.actionId == kNotificationActionMarkDone` and `HabitValidator.isValidHabitId(payload)` is true: call `WidgetsFlutterBinding.ensureInitialized()`, load `LocalHabitRepository(storageService: SharedPreferencesLocalStorageService())`, verify `StorageHealthReady` + active (non-archived) habit, call idempotent `setCompletion(habitId: payload, date: LocalDate.today(), isCompleted: true)`, and notify any active UI isolate via a Web-safe conditional-import `NotificationActionBridge` (`IsolateNameServer` when `dart.library.isolate`, no-op stub on Web; zero `dart:io`).
    - When `selectedNotificationAction` + `kNotificationActionMarkDone` is delivered to `onDidReceiveNotificationResponse` (e.g., foreground iOS or cold launch action), invoke `onMarkHabitDone(habitId)` to call idempotent `setCompletion(..., isCompleted: true)` directly on the active repository without navigating away.
    - `HabitRepository.reload()` re-reads storage silently (without emitting `StorageHealthLoading`) on both `NotificationActionBridge` signals and `AppLifecycleState.resumed` so completions performed in the background appear immediately in Today, History, Manage, and Habit Detail.
- **Next Fire Time (`TZDateTime`) Computation:**
  - **Daily (`slot = 0`, `matchDateTimeComponents: DateTimeComponents.time`):** Compute today at `(hour, minute)` in `tz.local`; if `<= now`, add 1 calendar day (`TZDateTime(tz.local, now.year, now.month, now.day + 1, hour, minute)`).
  - **Specific Weekdays (`slot = weekday`, `matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime`):** For each `weekday` in `habit.schedule.weekdays`, compute the next local calendar occurrence matching `date.weekday == weekday` at `(hour, minute)` strictly after `now` (rolling forward `0..7` days).
- **Android Schedule Mode:** MUST use **`AndroidScheduleMode.inexactAllowWhileIdle`**. Do **not** declare `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM`—routine daily habit reminders do not qualify for Play Store exact-alarm exemptions and should never force Android 14+ users into Special App Access settings.

### 8.4 Exact Android Configuration (`apps/mobile/android/`)
1. **`apps/mobile/android/app/build.gradle.kts`:**
   - Keep `JavaVersion.VERSION_17` and `JvmTarget.JVM_17`.
   - Ensure `compileSdk` meets `flutter_local_notifications` AAR minimum (`>= 35`):
     ```kotlin
     android {
         compileSdk = maxOf(flutter.compileSdkVersion, 35)
         ...
         compileOptions {
             isCoreLibraryDesugaringEnabled = true
             sourceCompatibility = JavaVersion.VERSION_17
             targetCompatibility = JavaVersion.VERSION_17
         }
     }

     dependencies {
         coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
     }
     ```
2. **`apps/mobile/android/app/src/main/AndroidManifest.xml`:**
   - Inside `<manifest>` (top-level permissions — **NO** `SCHEDULE_EXACT_ALARM`):
     ```xml
     <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
     <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
     ```
   - Inside `<application>` (`android:allowBackup="false"`, plus action, scheduled, and boot delivery receivers):
     ```xml
     <receiver
         android:exported="false"
         android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" />
     <receiver
         android:exported="false"
         android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
     <receiver
         android:exported="false"
         android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
         <intent-filter>
             <action android:name="android.intent.action.BOOT_COMPLETED" />
             <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
             <action android:name="android.intent.action.QUICKBOOT_POWERON" />
             <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
         </intent-filter>
     </receiver>
     ```
   - Verify release AAR metadata via `flutter build apk --release --dart-define-from-file=config/dev.json`.

### 8.5 Exact iOS Configuration (`apps/mobile/ios/Runner/AppDelegate.swift`)
Daily Habits uses Flutter 3.50's `FlutterImplicitEngineDelegate` + `UIScene` (`SceneDelegate`). Preserve `didInitializeImplicitFlutterEngine` intact and configure `UNUserNotificationCenter.current().delegate = self` for foreground notification presentation:

```swift
import Flutter
import UIKit
import UserNotifications
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
      GeneratedPluginRegistrant.register(with: registry)
    }
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
```
- **Permission Request Timing:** Pass `DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false)` during `initialize()`. Request iOS permissions (`IOSFlutterLocalNotificationsPlugin.requestPermissions(alert: true, badge: true, sound: true)`) ONLY when the user explicitly toggles on a habit reminder or taps `"Check again"` in the denied-permission banner.

### 8.6 Reschedule Reconciliation Lifecycle
`ReminderNotificationService` triggers must stay in sync across every lifecycle transition:

| Trigger Event | Required Behavior |
| :--- | :--- |
| **App Cold Start** (after `HabitRepository.load()` succeeds) | Call `initialize()`, check `currentTimezoneIdentifier()`, and if permission is `granted`, call `reconcileAll(snapshot.activeHabits)`. Update `dh_v1_settings.lastKnownTimezone` if changed. |
| **App Resume (`AppLifecycleState.resumed`)** | Compare `currentTimezoneIdentifier()` with `settings.lastKnownTimezone` AND check if local calendar date rolled past midnight (`today` refresh for Today/History ViewModels). If timezone changed (or permission transitioned from denied -> granted), call `reconcileAll(snapshot.activeHabits)` and update `lastKnownTimezone`. |
| **Create / Edit Habit** | Persist habit first. If `habit.reminder != null && !habit.isArchived`: check/request permission, then call `syncHabit(habit)`. If `habit.reminder == null`: call `cancelHabit(habit.id)`. |
| **Archive / Delete Habit** | Persist change first, then call `cancelHabit(habitId)`. |
| **Unarchive Habit** | Persist change first, then if `habit.reminder != null`, call `syncHabit(habit)`. |
| **Confirmed `resetCorruptedStorage()`** | After repository resets cleanly, call `reconcileAll(snapshot.activeHabits)` to purge orphaned OS triggers. |

---

## 9. Verification & Test Matrix

Automated tests verify all contract invariants with `package:checks` `^0.4.0`:
1. **`LocalDate` & DST Safety:** Parsing rejects malformed & nonexistent dates (`2026-02-30`), `addDays` handles leap years (`2024-02-29`) and DST transitions without skipping/repeating dates.
2. **`StreakCalculator` Edge Cases:** Today-pending grace (active streak from yesterday stays non-zero before midnight), midnight rollover after missed day resets to `0`, specific-weekday skipping (Mon/Wed/Fri), bonus completions on unscheduled days, `bestStreak >= currentStreak`, `beforeCreated` vs. `missed`, and backward clock skew (`date > today` ignored safely).
3. **Monthly Shard Persistence & `LocalStorageService` Hardening:** Multi-year completions span `dh_v1_completions_2025_12` -> `dh_v1_completions_2026_01` seamlessly, empty shards are deleted when last check-in is undone, `deleteHabit` scrubs completions across all shards, concurrent rapid toggles preserve all updates via FIFO queue, pre-`jsonDecode` oversized read returns `STORAGE_CORRUPTED`, and `STORAGE_CORRUPTED` blocks writes until confirmed `resetCorruptedStorage()` quarantines raw bytes into `dh_corrupt_backup_*` (capped at 3).
4. **Notification ID Determinism & Reconciliation:** `notificationIdForHabitSlot` produces strictly positive 32-bit signed integers with zero collisions across slots `0..7`, daily vs. specific-weekday scheduling & cancellation clears stale slots, habit save succeeds even under `NOTIFICATION_PERMISSION_DENIED` / `NOTIFICATION_UNSUPPORTED_PLATFORM` / `NOTIFICATION_SCHEDULE_FAILED`, and timezone change on resume triggers `reconcileAll`.
5. **Cross-Platform Build Gates:** `dart format .`, `flutter analyze --fatal-warnings`, `flutter test`, `flutter build web --no-pub` (verifying zero `dart:io`), and `flutter build apk --release --dart-define-from-file=config/dev.json` (verifying Android Gradle desugaring + `compileSdk >= 35` AAR metadata).

---

## 10. Amendment Log

| Date | Summary of Change |
| :--- | :--- |
| `2026-12-03` | Initial technical & data contract aligned with `docs/specs/daily-habits-mvp/ux.md`. |
| `2026-12-03` | Confirmed editable past days (`date <= today`), Monday-first calendars (`Mon–Sun`), and removed `HabitStarterTemplate` / `?template=` pre-fill so `/habits/new` always opens a blank form. |
| `2026-12-03` | Post-M1 polish: removed `HabitTimeOfDay` from `Habit`/`HabitDraft` and UI (while accepting & ignoring optional legacy `timeOfDay` String in `v1` JSON for zero-loss device upgrades), set default reminder draft time to `08:00`, added Today reordering, removed Today `"Done"` chip, and set `SnackBar(persist: false, duration: 4s)` app-wide. |
| `2026-12-03` | Post-M2 addition: added interactive `"Mark done"` action button on Android and iOS, background isolate handler, `HabitRepository.reload()`, and Web-safe `NotificationActionBridge` foreground sync. |
