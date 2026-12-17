# System & API Contract: `Smart Reminder Nudges`

- **Feature Slug:** `smart-reminder-nudges`
- **Status:** `Implemented & Merged (main)`
- **Impacted Components:** `apps/mobile/` *(strictly single-app local-only topology: Dart `lib/` + native Android Kotlin under `apps/mobile/android/app/src/main/kotlin/dev/redbrogdon/dailyhabits/` + `AndroidManifest.xml`; zero new top-level workspace packages, Cloud Run services, ADK agents, or Firebase directories)*
- **Companion UX Spec:** [`ux.md`](./ux.md)
- **Companion Schema:** `N/A` *(strictly local-only Flutter client; all domain models and pure scheduling math live inside `apps/mobile/lib/domain/`)*
- **Baseline Contracts:** [`docs/specs/daily-habits-mvp/contract.md`](../daily-habits-mvp/contract.md), [`docs/specs/habit-skip-today/contract.md`](../habit-skip-today/contract.md)

---

## 1. Architecture & Boundary Decision Record (ADR)

### 1.1 Compute, Scheduling & Persistence Split
- **Local-Only On-Device Persistence (`apps/mobile/`):**
  - Preserves 100% of existing `HabitRepository` persistence keys (`dh_v1_habits`, `dh_v1_completions_YYYY_MM`, `dh_v1_settings`, `dh_v1_skips`) at **`kHabitSchemaVersion = 1`** with **zero schema migration**, **zero new `HabitRepository` keys**, and **zero new `DomainErrorCode` values**.
  - **Zero New Third-Party Dependencies:** Uses existing `flutter_local_notifications`, `shared_preferences`, `timezone`, `flutter_timezone`, `material_ui`, Android Jetpack `androidx.core` (bundled via Flutter embedding), and pure Dart/Kotlin standard libraries. Zero additions to `apps/mobile/pubspec.yaml` or `apps/mobile/android/app/build.gradle.kts`.
- **Why Native Android Self-Chaining `AlarmManager` Engine Instead of Pre-Scheduled `flutter_local_notifications`:**
  1. **Android 500-Alarm System Cap:** Pre-scheduling every-5-minute nudges until `23:59` produces up to `192` pending alarms per habit per day, breaching Android's hard `500`-alarm per-UID ceiling with as few as `3` habits.
  2. **Live State Awareness & Instant Cancellation:** Pre-scheduled repeating alarms cannot inspect whether a habit was completed, skipped, or snoozed before firing, and swiping a notification away must still allow subsequent 5-minute nudges to re-alert with heads-up + vibration (`onlyAlertOnce = false`).
  3. **Single Alarm Per Habit Invariant:** Under the native Kotlin engine, Android `AlarmManager` holds **at most 1 pending exact (or inexact fallback) alarm per active reminder-enabled habit** (`PendingIntent` keyed by deterministic `habitId` request code). At `200` max habits, the app uses at most `200` alarms total (strictly `< 500`).
  4. **Zero Headless FlutterEngine Cold-Start Crashes & Single Writer Guarantee:** Handling `"Done"`, `"Skipped"`, and `"Snooze"` directly inside native `HabitReminderActionReceiver.kt` runs in **`< 10ms`** with zero ANR risk and zero fragile background FlutterEngine cold-starts on Android 14/15/16+:
     - `"Snooze"` updates `snoozedUntilEpochMs = now + 30 min`, cancels the notification, and schedules the single next alarm natively without ever waking Dart.
     - `"Done"` and `"Skipped"` immediately mark `resolvedDateIso = today` in native prefs, cancel the notification, reschedule the single alarm for the **next scheduled day**, enqueue a durable `{id, habitId, action, dateIso, recordedAtEpochMs}` pending action, and signal any live `MainActivity` engine via `MethodChannel`. Dart's `LocalHabitRepository` remains the **100% single writer** of `dh_v1_completions_YYYY_MM` and `dh_v1_skips` (zero Dart/Kotlin JSON envelope duplication), replaying queued actions with exact `dateIso` accuracy even if the user does not reopen the app for days.
- **iOS Platform Strategy (Honest OS Capability Bounds):**
  - iOS `UNUserNotificationCenter` enforces a hard **64 pending local notifications per app** cap and does not permit silent background code execution when a local notification fires or is dismissed.
  - On iOS, `FlutterLocalNotificationService` continues using `flutter_local_notifications`, registers all 3 `DarwinNotificationAction`s (`'Done'`, `'Skipped'`, `'Snooze'`), and runs a deterministic pure-Dart 64-slot budget allocator (`ReminderScheduleEngine.computeIosNotificationPlan`):
    - Reserves baseline triggers across all active reminder habits first (suppressing today's base trigger via one-shot next-day scheduling when already resolved before today's base time).
    - Divides remaining slots fairly across unresolved habits scheduled today to pre-schedule `initial`/`postSnooze` + 5-minute follow-up `nudge` notifications up to `23:59`, refreshed on every app launch, app resume, in-app status change, and `"Snooze"` tap (handled in the iOS background/foreground action handler using a lightweight non-critical snooze cache `dh_v1_ios_reminder_snoozes`).
- **Firebase Client Essentials:** `N/A` *(zero Firebase SDKs)*.
- **Serverless Backend (`services/<name>/`):** `N/A` *(zero Cloud Run services)*.
- **AI Agent (`agents/<name>/`):** `N/A` *(zero Google ADK agents)*.

### 1.2 Layered MVVM & Native Android File Map

```text
apps/mobile/
├── lib/
│   ├── app.dart                                         # UPDATED: Drains native pending actions on bootstrap/resume/live signal; passes resolvedTodayHabitIds to reconcileAll; rechecks exact alarms on resume
│   ├── domain/
│   │   └── logic/
│   │       └── reminder_schedule_engine.dart            # NEW: Pure-Dart schedule/nudge/snooze/midnight/DST/iOS-64-slot engine & body copy formatters (ZERO Flutter/dart:io imports)
│   ├── data/
│   │   └── services/
│   │       ├── reminder_notification_service.dart       # UPDATED: Channel v2 constants, ExactAlarmPermissionStatus, PendingNativeReminderAction, kNotificationActionSnooze ('snooze_30m'), exact-alarm & pending-action APIs
│   │       ├── android_reminder_bridge.dart             # NEW: Injectable MethodChannel bridge ('dev.redbrogdon.dailyhabits/reminders') + FakeAndroidReminderBridge (ZERO dart:io imports)
│   │       ├── flutter_local_notification_service.dart  # UPDATED: Routes Android via AndroidReminderBridge (+ legacy plugin cancelAll once); routes iOS via 64-slot allocator + 3 Darwin actions + dh_v1_ios_reminder_snoozes
│   │       ├── unsupported_reminder_notification_service.dart # UPDATED: Implements new exact-alarm/snooze/pending-action no-op methods
│   │       └── fake_reminder_notification_service.dart  # UPDATED: Stateful exactAlarmStatus, resolvedToday tracking, snoozed habits, pending native actions simulation
│   └── ui/
│       ├── today/
│       │   └── view_models/today_view_model.dart        # UPDATED: Syncs reminder resolution (including rearmIfPastToday on uncheck/unskip/Undo) on today's mutations (ZERO TodayScreen UI changes)
│       ├── history/
│       │   └── view_models/history_view_model.dart      # UPDATED: Syncs reminder resolution when toggling/restoring today's date
│       ├── manage/
│       │   └── view_models/manage_view_model.dart       # UPDATED: Passes isResolvedToday on restoreHabit & resolvedTodayHabitIds on resetCorruptedStorage
│       └── habit_detail/
│           ├── view_models/
│           │   ├── habit_form_view_model.dart           # UPDATED: ExactAlarmPermissionStatus state, requestExactAlarmPermission(), dismissExactAlarmBanner(), resume recheck, isResolvedToday on save
│           │   └── habit_detail_view_model.dart         # UPDATED: ExactAlarmPermissionStatus state, requestExactAlarmPermission(), syncs reminder resolution on today taps & restoreHabit
│           └── widgets/
│               ├── habit_form_screen.dart               # UPDATED: Exact-alarm inline warning card, platform-accurate helper copy, WidgetsBindingObserver resume recheck
│               └── habit_detail_screen.dart             # UPDATED: 'Flexible timing' badge + inline 'Allow exact alarms' CTA on _HabitOverviewCard, WidgetsBindingObserver resume recheck
└── android/app/src/main/
    ├── AndroidManifest.xml                              # UPDATED: Adds VIBRATE + SCHEDULE_EXACT_ALARM permissions and 3 exported="false" native BroadcastReceivers
    └── kotlin/dev/redbrogdon/dailyhabits/
        ├── MainActivity.kt                              # UPDATED: Registers MethodChannel, handles launch & onNewIntent notification tap extras, attaches HabitReminderBridge
        ├── HabitReminderChannelHandler.kt               # NEW: MethodChannel dispatcher with strict input validation
        ├── HabitReminderStore.kt                        # NEW: @Synchronized SharedPreferences ('daily_habits_native_reminders') store for habits & pending_actions queue
        ├── HabitReminderScheduleMath.kt                 # NEW: Pure Kotlin scheduling math mirroring ReminderScheduleEngine 1:1
        ├── HabitReminderIds.kt                          # NEW: Deterministic FNV-1a 32-bit hash & PendingIntent bit-packed request codes (baseId | 0..4)
        ├── HabitReminderNotifier.kt                     # NEW: Creates channel 'daily_habits_reminders_v2' (IMPORTANCE_HIGH, vibration), deletes legacy channel, builds/posts/cancels notifications
        ├── HabitReminderAlarmScheduler.kt               # NEW: Single-alarm-per-habit AlarmManager scheduler (setExactAndAllowWhileIdle + setAndAllowWhileIdle fallback)
        ├── HabitReminderAlarmReceiver.kt                # NEW: Fires heads-up notification when due & chains single next alarm (+5m or next scheduled day)
        ├── HabitReminderActionReceiver.kt               # NEW: Handles 'Done', 'Skipped', 'Snooze' natively in <10ms & enqueues durable pending action
        └── HabitReminderBootReceiver.kt                 # NEW: Re-arms all alarms after BOOT_COMPLETED, MY_PACKAGE_REPLACED, TIMEZONE_CHANGED, TIME_SET, ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED
```

- **Strict Domain Purity Rule:** `apps/mobile/lib/domain/logic/reminder_schedule_engine.dart` MUST NOT import `dart:ui`, `package:flutter/*`, `package:material_ui/*`, or `dart:io`.
- **Zero `dart:io` Rule:** All new and modified files under `apps/mobile/lib/` MUST remain free of `dart:io` imports so `flutter build web --no-pub` always compiles cleanly.

### 1.3 Local Development, Upgrade & Migration Strategy
- **Local Runs:** Identical to MVP (`flutter run --dart-define-from-file=config/dev.json` on Android, iOS, macOS, and Web).
- **Physical Android In-Place Upgrades (`adb install -r`):**
  1. Preserves all existing `dh_v1_*` keys in `SharedPreferencesAsync` with zero data loss.
  2. On first launch after upgrade, Android `HabitReminderNotifier.ensureChannel()` **deletes** the legacy immutable channel `daily_habits_reminders` and creates **`daily_habits_reminders_v2`** (`IMPORTANCE_HIGH`, vibration `[0, 250, 150, 250]` ms, sound enabled).
  3. On Android `initialize()`, `FlutterLocalNotificationService` executes `_plugin.cancelAll()` once to purge any pre-upgrade repeating alarms previously registered by `flutter_local_notifications`, then `app.dart._bootstrap()` calls `reconcileAll(...)` to hydrate `daily_habits_native_reminders` and arm single self-chaining alarms.
  4. The legacy `flutter_local_notifications` receiver entries in `AndroidManifest.xml` remain safe or may be retained strictly for `cancelAll()` cleanup during in-place upgrade (zero new triggers are scheduled through them on Android).
- **iOS Upgrades:** `buildHabitReminderInitializationSettings()` re-registers `kHabitReminderCategoryId` with `'Done'`, `'Skipped'`, and `'Snooze'` on every launch, and `reconcileAll(...)` replaces prior pending triggers with the fresh 64-slot budget plan.

---

## 2. Authentication, Authorization & Trust Boundary

- **Required Client Headers (HTTP / SSE):** `N/A` *(strictly local-only; zero network transport)*.
- **Identity & Tenant Scoping:** `N/A` *(single-device personal app)*.
- **On-Device Trust Boundary (IPC, BroadcastReceiver & Untrusted Local Cache Hardening):**
  1. **Zero Exported Native Receivers:** `HabitReminderAlarmReceiver`, `HabitReminderActionReceiver`, and `HabitReminderBootReceiver` MUST all declare `android:exported="false"` in `AndroidManifest.xml`. System broadcasts (`BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`, `TIMEZONE_CHANGED`, `TIME_SET`, `ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED`) are delivered by `system_server` (UID 1000) even when `exported="false"`, blocking third-party apps from spoofing alarm/action intents.
  2. **Strict Action & Intent Extra Whitelisting:**
     - `HabitReminderBootReceiver` ignores any `intent.action` not in the explicit 7-action allowlist (`BOOT_COMPLETED`, `QUICKBOOT_POWERON`, `com.htc.intent.action.QUICKBOOT_POWERON`, `MY_PACKAGE_REPLACED`, `TIMEZONE_CHANGED`, `TIME_SET`, `AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED`).
     - `HabitReminderAlarmReceiver` verifies `intent.action == ACTION_FIRE_REMINDER` and validates `extra_habit_id` against `^[a-zA-Z0-9_-]{1,64}$` (`!= "new"`).
     - `HabitReminderActionReceiver` verifies `intent.action == ACTION_NOTIFICATION_ACTION`, validates `extra_habit_id`, validates `extra_action_id` in `{"mark_done", "skip_today", "snooze_30m"}`, and verifies the habit exists in `HabitReminderStore` (and is scheduled on `today` for `"skip_today"`).
     - `MainActivity` validates `extra_habit_id` against `^[a-zA-Z0-9_-]{1,64}$` (`!= "new"`) before storing `pendingLaunchHabitId` or invoking `onNotificationTap` on Dart.
  3. **Self-Healing Ephemeral Scheduler Caches (Zero Corruption Contamination):**
     - `daily_habits_native_reminders` (Android `Context.MODE_PRIVATE`, excluded from backup via existing `android:allowBackup="false"`) and `dh_v1_ios_reminder_snoozes` (iOS) are strictly **ephemeral scheduler caches** owned by the notification service layer—NEVER part of `HabitRepository`.
     - Both stores enforce a **`512 KiB` pre-parse byte cap**, strict JSON field/type/range validation (`title` `1..80`, `note` `0..240`, `hour` `0..23`, `minute` `0..59`, `weekdays` distinct in `1..7`, max `200` habits, max `400` pending actions with FIFO drop-oldest).
     - If bytes are malformed or oversized, ephemeral scheduler stores fail-safe to empty (clearing only the ephemeral cache) and automatically re-hydrate on the next `reconcileAll(...)` without ever triggering `StorageHealthCorrupted` or risking user habit/completion history.
  4. **Fail-Closed Two-Phase Pending Action Replay (`app.dart`):**
     - Dart reads pending actions via `getPendingNativeActions()` (peek) and acknowledges only processed IDs via `acknowledgePendingNativeActions(ids)`.
     - If `HabitRepository.snapshot.value.health` is `StorageHealthCorrupted`, pending native actions are **not acknowledged and not applied**, remaining safely queued until the user retries or resets storage.
     - Replaying `skip_today` validates `habit != null`, `!habit.isArchived`, and `habit.schedule.isScheduledOn(action.date)` before calling `HabitRepository`.
  5. **Human-Safe Error Surface:** Raw `PlatformException` messages, channel names, storage keys, and stack traces are never shown to users.

---

## 3A. Cloud Firestore & Storage Schema (For `firebase-rules-specialist`)

`N/A` — Strictly local-only on-device persistence (see **Section 3B**). No `firebase/` rules or indexes are created.

---

## 3B. On-Device Local Persistence Schema (Ephemeral Scheduler Caches)

### 3B.1 Core `HabitRepository` Keys — 100% Unchanged
`dh_v1_habits`, `dh_v1_completions_YYYY_MM`, `dh_v1_settings`, `dh_v1_skips`, and `dh_corrupt_backup_*` (`kHabitSchemaVersion = 1`) remain **100% unmodified**.

### 3B.2 Android Native Store (`SharedPreferences` File: `daily_habits_native_reminders`)
Stored under `Context.MODE_PRIVATE` with `@Synchronized` single-lock access in `HabitReminderStore.kt`.

| Pref Key | JSON Type | Max Capacity | Safety Cap | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| `habits_json` | JSON Object (`schemaVersion: 1`, `habits: [...]`) | `<= 200` habits | `512 KiB` (~`105 KiB` worst case) | Active reminder-enabled habit rules + native trigger/snooze state |
| `pending_actions_json` | JSON Object (`schemaVersion: 1`, `actions: [...]`) | `<= 400` actions (FIFO drop oldest) | `512 KiB` (~`48 KiB` worst case) | Durable queue of `"Done"` / `"Skipped"` taps awaiting Dart `HabitRepository` replay |

#### `habits_json` Payload Shape
```json
{
  "schemaVersion": 1,
  "habits": [
    {
      "id": "hab_m4k2p8q1_a7f3c9b2",
      "title": "Take morning medication",
      "note": "With a full glass of water.",
      "hour": 8,
      "minute": 0,
      "weekdays": [1, 2, 3, 4, 5],
      "resolvedDateIso": null,
      "baseTriggeredDateIso": "2026-12-07",
      "snoozedDateIso": "2026-12-07",
      "snoozedUntilEpochMs": 1796650200000
    }
  ]
}
```

| Field | JSON Type | Required | Validation & Bounds | On Violation (Read) |
| :--- | :--- | :--- | :--- | :--- |
| `schemaVersion` | `int` | Yes | Must equal `1` | Discard ephemeral cache (re-hydrates on `reconcileAll`) |
| `habits[].id` | `string` | Yes | `^[a-zA-Z0-9_-]{1,64}$`, `!= "new"`, unique | Drop invalid entry |
| `habits[].title` | `string` | Yes | Trimmed `1..80` chars | Drop invalid entry |
| `habits[].note` | `string` | Yes | Trimmed `0..240` chars (`""` allowed) | Truncate/drop invalid entry |
| `habits[].hour` | `int` | Yes | `0..23` | Drop invalid entry |
| `habits[].minute` | `int` | Yes | `0..59` | Drop invalid entry |
| `habits[].weekdays` | `array<int>` | Yes | `[]` (daily) or `1..7` distinct ints in `1..7` | Drop invalid entry |
| `habits[].resolvedDateIso` | `string \| null` | No | `null` or valid `YYYY-MM-DD` | Treat as `null` |
| `habits[].baseTriggeredDateIso` | `string \| null` | No | `null` or valid `YYYY-MM-DD` | Treat as `null` |
| `habits[].snoozedDateIso` | `string \| null` | No | `null` or valid `YYYY-MM-DD` | Treat as `null` |
| `habits[].snoozedUntilEpochMs` | `int \| null` | No | `null` or positive epoch ms (`> 0`) | Treat as `null` |

#### `pending_actions_json` Payload Shape
```json
{
  "schemaVersion": 1,
  "actions": [
    {
      "id": "1796648400123_1",
      "habitId": "hab_m4k2p8q1_a7f3c9b2",
      "action": "mark_done",
      "dateIso": "2026-12-07",
      "recordedAtEpochMs": 1796648400123
    }
  ]
}
```
- **Supersede-by-Key Deduplication:** When enqueuing `(habitId, dateIso)`, remove any older unacknowledged entry with the same `(habitId, dateIso)` before appending the newer action so the queue stays minimal and latest-tap wins.
- **Validation:** `id` non-empty `<= 64` chars; `habitId` matches `^[a-zA-Z0-9_-]{1,64}$` (`!= "new"`); `action` strictly in `{"mark_done", "skip_today"}`; `dateIso` valid `YYYY-MM-DD` with `year >= 2000`; `recordedAtEpochMs > 0`.

### 3B.3 iOS Ephemeral Snooze Store (`SharedPreferencesAsync` Key: `dh_v1_ios_reminder_snoozes`)
Owned strictly by `FlutterLocalNotificationService` (never scanned by `LocalHabitRepository.load()`).

```json
{
  "schemaVersion": 1,
  "snoozes": {
    "hab_m4k2p8q1_a7f3c9b2": {
      "dateIso": "2026-12-07",
      "snoozedUntilEpochMs": 1796650200000
    }
  }
}
```
- **Bounds & Self-Healing:** Pre-parse UTF-8 byte cap `512 KiB`, max `200` entries, `assertAllowedJsonKeys` prototype-pollution guard (`__proto__`, `constructor`, `prototype`), strict `HabitValidator.isValidHabitId` and `LocalDate.tryParse` checks. Malformed or expired entries (`dateIso != today` or `snoozedUntilEpochMs <= now`) are ignored on read and pruned on write; corrupted key resets to `{}` without surfacing errors.

---

## 4. HTTP / Streaming API Contract (`services/<name>/`)

`N/A` — Strictly local-only Flutter client; zero HTTP/SSE endpoints.

---

## 5. ADK Agent Contract (`agents/<name>/`)

`N/A` — No AI agent in scope.

---

## 6. Dart 3.14, Native Android & iOS Contracts

All new and updated public Dart classes MUST use Dart 3.14 immutable `final class` / `final class const` primary constructors (with `///` doc comments on every public declaring parameter and documented `this;` constructor body), exhaustive `switch` expressions, explicit public types, and zero code generation.

### 6.1 Pure-Dart `ReminderScheduleEngine` (`apps/mobile/lib/domain/logic/reminder_schedule_engine.dart`)

> **Import Constraint:** Zero `dart:ui`, `package:flutter/*`, `package:material_ui/*`, or `dart:io` imports permitted. Pure Dart + `domain/models/*` only.

#### Shared Timing & Copy Constants
```dart
/// Follow-up nudge cadence in minutes after a reminder fires unresolved.
const int kNudgeIntervalMinutes = 5;

/// Snooze pause duration in minutes when the user taps `"Snooze"`.
const int kSnoozeDurationMinutes = 30;

/// Early-fire tolerance window in milliseconds (`15s`) so RTC/alarm jitter a
/// few seconds before the target timestamp still delivers cleanly.
const int kTriggerEarlyToleranceMs = 15 * 1000;

/// Hard Apple OS limit on pending local notifications per iOS app.
const int kIosMaxPendingNotifications = 64;

/// Default body copy for an initial scheduled reminder when a habit has no note.
const String kDefaultReminderBody = 'Time for your habit check-in.';

/// Default body copy for a 5-minute follow-up nudge when a habit has no note.
const String kDefaultNudgeReminderBody =
    'Still due — mark done, skip, or snooze 30 min.';

/// Default body copy when a 30-minute snooze expires and a habit has no note.
const String kDefaultPostSnoozeReminderBody =
    'Snooze ended — time for your habit check-in.';
```

#### `ReminderTriggerKind` & Body Formatter
```dart
/// Semantic trigger stage for a delivered habit reminder notification.
enum ReminderTriggerKind {
  /// First scheduled trigger for the habit's configured wall-clock time today.
  initial('initial'),

  /// Repeated 5-minute follow-up nudge while unresolved and unsnoozed.
  nudge('nudge'),

  /// First trigger firing when a 30-minute snooze expires.
  postSnooze('post_snooze');

  const ReminderTriggerKind(this.wireValue);

  /// Stable wire identifier shared across Dart and native Android Kotlin.
  final String wireValue;

  /// Parses [wireValue], returning `null` for unknown values.
  static ReminderTriggerKind? tryFromWire(String? wireValue) =>
      switch (wireValue) {
        'initial' => ReminderTriggerKind.initial,
        'nudge' => ReminderTriggerKind.nudge,
        'post_snooze' => ReminderTriggerKind.postSnooze,
        _ => null,
      };
}

/// Formats the notification body for [kind] using optional trimmed habit [note].
String formatReminderNotificationBody({
  required String note,
  required ReminderTriggerKind kind,
}) {
  final String trimmed = note.trim();
  return switch (kind) {
    ReminderTriggerKind.initial =>
      trimmed.isNotEmpty ? trimmed : kDefaultReminderBody,
    ReminderTriggerKind.nudge =>
      trimmed.isNotEmpty ? 'Still due · $trimmed' : kDefaultNudgeReminderBody,
    ReminderTriggerKind.postSnooze =>
      trimmed.isNotEmpty
          ? 'Snooze ended · $trimmed'
          : kDefaultPostSnoozeReminderBody,
  };
}
```
*(Mirrored 1-to-1 in Kotlin `HabitReminderNotifier.formatBody(note, triggerKind)` with exact identical strings!)*

#### Deterministic State Machine & Edge-Case Truth Table
Let `LocalDateTimeBuilder = DateTime Function(LocalDate date, int hour, int minute)` (injectable so both UTC/local Dart tests and `tz.TZDateTime` callers resolve wall-clock times identically across DST spring-forward gaps and fall-back folds), and `LocalDateExtractor = LocalDate Function(int epochMs)`.

Given a `ReminderHabitRule` (`habitId`, `hour`, `minute`, `schedule`, `resolvedDateIso`, `baseTriggeredDateIso`, `snoozedDateIso`, `snoozedUntilEpochMs`), current time `nowEpochMs`, and `today = localDateOf(nowEpochMs)`:

1. **Helper — `nextScheduledDateAfter(schedule, fromDate)`:**
   - Walks `delta = 1..7` using `fromDate.addDays(delta)` (UTC calendar math, DST-safe) and returns the first `LocalDate` where `schedule.isScheduledOn(candidate)` is `true` (guaranteed found within `1..7` days for valid schedules).
   - Helper `nextScheduledBaseTrigger(afterDate)` returns `PlannedReminderTrigger(triggerAtEpochMs: wallClockEpochMs(nextDate, hour, minute), kind: ReminderTriggerKind.initial)`.

2. **`computeNextAlarmTrigger(rule, nowEpochMs, rearmIfPastToday: false)`** *(used on `syncHabit`, `reconcileAll`, boot, timezone/time change)*:

   | Condition | Resulting Next Alarm (`PlannedReminderTrigger`) |
   | :--- | :--- |
   | `!schedule.isScheduledOn(today)` | `nextScheduledBaseTrigger(afterDate: today)` (`initial`) |
   | `resolvedDateIso == today.toIsoDate()` *(completed or skipped today — even BEFORE base time!)* | `nextScheduledBaseTrigger(afterDate: today)` (`initial`) — **suppresses today completely** |
   | Active snooze today: `snoozedDateIso == today.toIsoDate() && snoozedUntilEpochMs != null && snoozedUntilEpochMs > nowEpochMs && localDateOf(snoozedUntilEpochMs) == today` | `snoozedUntilEpochMs` (`postSnooze`) |
   | `nowEpochMs < baseTodayEpochMs` *(today's reminder hasn't arrived yet)* | `baseTodayEpochMs` (`initial`) |
   | `nowEpochMs >= baseTodayEpochMs` AND (`baseTriggeredDateIso == today.toIsoDate()` OR `rearmIfPastToday == true` OR expired same-day snooze `snoozedDateIso == today.toIsoDate()`) | Candidate `nextNudge = nowEpochMs + 5 min`. If `localDateOf(nextNudge) == today`: `nextNudge` (`nudge`). Else (`nextNudge` crosses `00:00` midnight!): `nextScheduledBaseTrigger(afterDate: today)` (`initial`). |
   | `nowEpochMs >= baseTodayEpochMs` AND `baseTriggeredDateIso != today.toIsoDate()` AND `!rearmIfPastToday` *(brand-new habit or reminder edited to an already-passed time today)* | `nextScheduledBaseTrigger(afterDate: today)` (`initial`) — zero surprise buzz 5 min after creating a morning habit at night |

3. **`evaluateAlarmFire(rule, nowEpochMs, scheduledKind)`** *(used inside `HabitReminderAlarmReceiver.onReceive`)*:
   - Check 1 (`!schedule.isScheduledOn(today)` OR `resolvedDateIso == today.toIsoDate()`):
     - `shouldNotify = false`; clear snooze; `nextTrigger = nextScheduledBaseTrigger(afterDate: today)`.
   - Check 2 (Active future snooze today: `snoozedDateIso == today.toIsoDate() && snoozedUntilEpochMs != null && nowEpochMs + kTriggerEarlyToleranceMs < snoozedUntilEpochMs`):
     - `shouldNotify = false`; preserve snooze; `nextTrigger = PlannedReminderTrigger(snoozedUntilEpochMs, postSnooze)` (if still today, else next scheduled day).
   - Check 3 (Not yet reached base time today, e.g. delayed yesterday `23:55` alarm firing at `00:01` tomorrow, or clock moved backward!):
     - If `nowEpochMs + kTriggerEarlyToleranceMs < baseTodayEpochMs`:
       - `shouldNotify = false`; clear stale snooze; `nextTrigger = PlannedReminderTrigger(baseTodayEpochMs, initial)` (**zero phantom midnight notifications!**).
   - Check 4 (**DUE NOW — DELIVER NOTIFICATION!**):
     - Determine `notificationKind`:
       - If `snoozedDateIso == today.toIsoDate() && snoozedUntilEpochMs != null`: `ReminderTriggerKind.postSnooze`
       - Else if `baseTriggeredDateIso != today.toIsoDate()` AND `scheduledKind == ReminderTriggerKind.initial`: `ReminderTriggerKind.initial`
       - Else: `ReminderTriggerKind.nudge`
     - State updates: `nextBaseTriggeredDateIso = today.toIsoDate()`, `nextSnoozedDateIso = null`, `nextSnoozedUntilEpochMs = null`.
     - Chain single next alarm:
       - `candidateEpochMs = nowEpochMs + kNudgeIntervalMinutes * 60_000`
       - If `localDateOf(candidateEpochMs) == today`: `nextTrigger = PlannedReminderTrigger(candidateEpochMs, ReminderTriggerKind.nudge)`
       - Else (`candidateEpochMs` crosses `00:00` midnight!): `nextTrigger = nextScheduledBaseTrigger(afterDate: today)` (`initial`).

4. **`evaluateSnoozeAction(rule, nowEpochMs)`** *(used when user taps `"Snooze"`)*:
   - `snoozeUntilEpochMs = nowEpochMs + kSnoozeDurationMinutes * 60_000`.
   - If `localDateOf(snoozeUntilEpochMs) == today` AND `schedule.isScheduledOn(today)` AND `resolvedDateIso != today.toIsoDate()`:
     - Persist `baseTriggeredDateIso = today.toIsoDate()`, `snoozedDateIso = today.toIsoDate()`, `snoozedUntilEpochMs = snoozeUntilEpochMs`.
     - Schedule single alarm at `snoozeUntilEpochMs` with `ReminderTriggerKind.postSnooze`.
   - Else (`now + 30 min` crosses midnight into tomorrow, e.g., snoozed at `23:40` -> `00:10`, or already resolved/unscheduled today):
     - Clear `snoozedDateIso = null`, `snoozedUntilEpochMs = null`.
     - Schedule single alarm at `nextScheduledBaseTrigger(afterDate: today)` (`initial`) — cleanly ends today's nudges!

5. **`computeIosNotificationPlan(rules, nowEpochMs, maxSlots: 64)`** *(pure Dart iOS 64-slot allocator)*:
   - Input: active reminder-enabled `rules` ordered by `Habit.sortOrder` ascending (each carrying `resolvedDateIso`, `snoozedDateIso`, `snoozedUntilEpochMs`, `baseTriggeredDateIso`).
   - **Pass 1 — Base Safety Triggers (Guaranteed across habits up to `64`):**
     - For each rule `r` (while `usedSlots < maxSlots`):
       - Compute whether `r` is scheduled today and unresolved today (`activeToday`).
       - If `activeToday && now < baseToday` (and not snoozed): schedule `1` trigger at `baseToday` (`initial`), plus if `r.schedule.frequency == daily` and `usedSlots + 1 <= maxSlots` (or after Pass 1), schedule next scheduled day's base trigger as a safety net so tomorrow fires even if the user never reopens the app!
       - Specifically: reserve **`1` future-day base trigger per habit** (`nextScheduledBaseTrigger(afterDate: today)` — or `DateTimeComponents.time` ONLY when `now >= baseToday` and daily, otherwise explicit one-shot `nextScheduledBaseTrigger` so resolving before `baseToday` NEVER fires a rogue repeating iOS trigger today!).
       - Reserve **`1` today trigger** (`initial` at `baseToday` or `postSnooze` at `snoozedUntil` or first `nudge` at `now + 5m` if already active/past) for every unresolved scheduled-today habit (as long as trigger falls on `today`).
   - **Pass 2 — Fair Round-Robin 5-Minute Nudge Allocation (`remaining = maxSlots - usedSlots`):**
     - Collect all unresolved scheduled-today habits that have a valid today start trigger `T_0` on `today`.
     - Distribute remaining slots **round-robin** (`+5m`, `+10m`, `+15m`, ..., stopping strictly before `00:00` tomorrow!) across those habits until either `usedSlots == maxSlots` or every habit reaches `23:59`!
     - Every emitted `IosScheduledTrigger` carries deterministic `notificationId`:
       - Base/future trigger: `notificationIdForHabitSlot(habitId, 0)`
       - Today triggers (`index = 0..63`): `iosNudgeNotificationIdForHabit(habitId, index)` (distinct FNV-1a namespace `"ios_nudge:$habitId:$index"` returning `[8, 0x7FFFFFFF]`; guaranteed disjoint from slot `0` and cancelled via `pendingNotificationRequests().where((r) => r.payload == habitId)` + slots `0..7`).
   - **Hard Invariant:** `plan.length <= kIosMaxPendingNotifications` (`64`) ALWAYS, even with `200` reminder-enabled habits!

---

### 6.2 Updated `ReminderNotificationService` Contract (`apps/mobile/lib/data/services/reminder_notification_service.dart`)

#### Constants
```dart
/// Legacy Android notification channel ID deleted during upgrade to v2.
const String kLegacyHabitReminderChannelId = 'daily_habits_reminders';

/// Active Android notification channel ID with `IMPORTANCE_HIGH` heads-up
/// alerts and explicit vibration.
const String kHabitReminderChannelId = 'daily_habits_reminders_v2';

/// Android notification channel display name.
const String kHabitReminderChannelName = 'Habit Reminders';

/// Android notification channel description.
const String kHabitReminderChannelDescription =
    'Daily reminders and 5-minute follow-up nudges until completed, '
    'skipped, or snoozed.';

/// Explicit Android double-pulse vibration pattern in milliseconds.
const List<int> kReminderVibrationPatternMs = <int>[0, 250, 150, 250];

/// Notification action ID for marking a habit done (`'Done'`).
const String kNotificationActionMarkDone = 'mark_done';

/// Notification action ID for skipping a scheduled habit for today (`'Skipped'`).
const String kNotificationActionSkipToday = 'skip_today';

/// Notification action ID for pausing nudges for 30 minutes (`'Snooze'`).
const String kNotificationActionSnooze = 'snooze_30m';

/// Canonical notification action button labels (shared by Android & iOS).
const String kNotificationActionLabelDone = 'Done';
const String kNotificationActionLabelSkipped = 'Skipped';
const String kNotificationActionLabelSnooze = 'Snooze';
```

#### New Types
```dart
/// Runtime status of Android exact-alarm scheduling capability
/// (`SCHEDULE_EXACT_ALARM` / `AlarmManager.canScheduleExactAlarms()`).
enum ExactAlarmPermissionStatus {
  /// Exact alarms are available (Android < 12 automatically, or Android 12+
  /// when `canScheduleExactAlarms()` returns `true`).
  granted,

  /// Android 12+ where exact alarms are currently disabled in OS Settings;
  /// reminders fall back gracefully to `setAndAllowWhileIdle` flexible timing.
  denied,

  /// Platform does not use Android exact alarms (iOS, Web, macOS).
  notApplicable,
}

/// Durable notification action recorded natively on Android while the Flutter
/// engine was backgrounded or terminated, awaiting replay into [HabitRepository].
final class const PendingNativeReminderAction({
  /// Unique opaque action ID acknowledged after replay.
  required final String id,

  /// Validated target habit ID.
  required final String habitId,

  /// Action identifier (`kNotificationActionMarkDone` or `kNotificationActionSkipToday`).
  required final String actionId,

  /// Local calendar date on which the user tapped the notification action.
  required final LocalDate date,

  /// UTC epoch milliseconds when the user tapped the notification action.
  required final int recordedAtEpochMs,
}) {
  /// Creates a [PendingNativeReminderAction].
  this;
}
```

#### Updated `NotificationSyncOutcome` (100% Backward-Compatible)
```dart
final class const NotificationSyncOutcome({
  required final NotificationPermissionStatus permissionStatus,
  required final int scheduledTriggerCount,

  /// Observed Android exact-alarm status (`notApplicable` on iOS/Web/macOS).
  final ExactAlarmPermissionStatus exactAlarmStatus =
      ExactAlarmPermissionStatus.notApplicable,

  /// Optional non-blocking warning (`NOTIFICATION_PERMISSION_DENIED`,
  /// `NOTIFICATION_UNSUPPORTED_PLATFORM`, or `NOTIFICATION_SCHEDULE_FAILED`).
  ///
  /// Remains `null` when only [exactAlarmStatus] is `denied`, because flexible
  /// fallback alarms are still scheduled and guidance is shown inline.
  final AppException? warning,
}) {
  /// Creates a [NotificationSyncOutcome].
  this;

  bool get hasWarning => warning != null;
}
```

#### Updated `ReminderNotificationService` Interface
All existing signatures remain **100% backward-compatible** via optional named parameters, plus new exact-alarm, snooze, and pending-action methods:

```dart
abstract interface class ReminderNotificationService {
  /// Initializes local notifications, creates Android channel v2 (deleting v1),
  /// registers iOS `'Done'` / `'Skipped'` / `'Snooze'` category actions, and
  /// wires tap/action callbacks without prompting for OS permissions.
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  });

  /// Reads OS notification permission status without prompting.
  Future<NotificationPermissionStatus> getPermissionStatus();

  /// Requests OS notification permission on iOS/Android.
  Future<NotificationPermissionStatus> requestPermission();

  /// Reads Android exact-alarm capability without prompting.
  ///
  /// Returns [ExactAlarmPermissionStatus.notApplicable] on iOS, Web, and macOS.
  Future<ExactAlarmPermissionStatus> getExactAlarmPermissionStatus();

  /// Opens Android's `"Alarms & reminders"` settings screen on Android 12+
  /// when exact alarms are denied, returning the current observed status.
  ///
  /// Returns [ExactAlarmPermissionStatus.notApplicable] on iOS, Web, and macOS.
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission();

  /// Syncs reminders for [habit].
  ///
  /// - When [isResolvedToday] is `true` (completed or skipped today), cancels
  ///   any active notification and today's nudges/snoozes immediately and arms
  ///   only the next scheduled day's base reminder.
  /// - When [rearmIfPastToday] is `true` (user unchecked/unskipped a habit back
  ///   to pending today) and today's base time has already passed, resumes
  ///   5-minute nudging starting at `now + 5 min` until `23:59`.
  Future<NotificationSyncOutcome> syncHabit(
    Habit habit, {
    bool isResolvedToday = false,
    bool rearmIfPastToday = false,
  });

  /// Cancels all active notifications and pending alarms/nudges for [habitId].
  Future<Result<void>> cancelHabit(String habitId);

  /// Reconciles all active reminders against [habits] and
  /// [resolvedTodayHabitIds], cancelling orphaned notifications/alarms.
  Future<NotificationSyncOutcome> reconcileAll(
    List<Habit> habits, {
    Set<String> resolvedTodayHabitIds = const <String>{},
  });

  /// Snoozes [habit] for 30 minutes (`now + 30 min`, or next scheduled day if
  /// crossing midnight). Used on iOS and in test fakes; Android handles
  /// `"Snooze"` natively in `HabitReminderActionReceiver.kt`.
  Future<Result<void>> snoozeHabit(Habit habit);

  /// Peeks durable Android native notification actions awaiting replay into
  /// [HabitRepository] (always returns empty list on iOS/Web/macOS).
  Future<List<PendingNativeReminderAction>> getPendingNativeActions();

  /// Acknowledges and deletes replayed native action [actionIds].
  Future<Result<void>> acknowledgePendingNativeActions(List<String> actionIds);

  /// Returns current device IANA timezone identifier, or `null` if unsupported.
  Future<String?> currentTimezoneIdentifier();
}
```
- **Test Doubles & Implementations:** `UnsupportedReminderNotificationService`, `FakeReminderNotificationService`, and `_ConcurrentTimezoneReminderService` (in `test/data/services/reminder_notification_service_test.dart`) MUST implement the updated interface cleanly.

---

### 6.3 Injectable `AndroidReminderBridge` (`apps/mobile/lib/data/services/android_reminder_bridge.dart`)

To keep `FlutterLocalNotificationService` 100% unit-testable on macOS/Linux/CI without requiring a physical Android device or `dart:io`, encapsulate all `MethodChannel('dev.redbrogdon.dailyhabits/reminders')` calls behind `abstract interface class AndroidReminderBridge`:

- **Channel Name:** `'dev.redbrogdon.dailyhabits/reminders'`
- **Dart -> Kotlin Methods:**
  1. `initialize()` -> `({String? initialTapHabitId, bool exactAlarmGranted})`
  2. `getExactAlarmPermissionStatus()` -> `bool`
  3. `requestExactAlarmPermission()` -> `bool`
  4. `syncHabit({required Map<String, Object?> habitPayload, required bool notificationsAllowed, required bool rearmIfPastToday, int? nowEpochMs})` -> `({int scheduledCount, bool exactAlarmGranted})`
  5. `cancelHabit(String habitId)` -> `void`
  6. `reconcileAll({required List<Map<String, Object?>> habitPayloads, required bool notificationsAllowed, int? nowEpochMs})` -> `({int scheduledCount, bool exactAlarmGranted})`
  7. `getPendingActions()` -> `List<PendingNativeReminderAction>`
  8. `acknowledgePendingActions(List<String> actionIds)` -> `void`
- **Kotlin -> Dart Callbacks:**
  1. `onNotificationTap({"habitId": String})` -> invokes `onNotificationTap(habitId)`
  2. `onPendingNativeActions({})` -> invokes `onPendingNativeActions()`

---

### 6.4 Native Android Self-Chaining Reminder Engine (`apps/mobile/android/`)

#### 6.4.1 `AndroidManifest.xml` Declarations
```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
<uses-permission android:name="android.permission.VIBRATE" />
<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />
```
Inside `<application>`:
```xml
<receiver
    android:name=".HabitReminderAlarmReceiver"
    android:exported="false" />
<receiver
    android:name=".HabitReminderActionReceiver"
    android:exported="false" />
<receiver
    android:name=".HabitReminderBootReceiver"
    android:exported="false">
    <intent-filter>
        <action android:name="android.intent.action.BOOT_COMPLETED" />
        <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
        <action android:name="android.intent.action.QUICKBOOT_POWERON" />
        <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
        <action android:name="android.intent.action.TIMEZONE_CHANGED" />
        <action android:name="android.intent.action.TIME_SET" />
        <action android:name="android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED" />
    </intent-filter>
</receiver>
```

#### 6.4.2 Deterministic ID & `PendingIntent` Bit-Packing (`HabitReminderIds.kt`)
Uses the exact FNV-1a 32-bit UTF-8 hash matching Dart's `notificationIdForHabitSlot(habitId, 0)`:
```kotlin
fun baseId(habitId: String): Int {
    var hash = 0x811c9dc5L
    for (byte in habitId.toByteArray(Charsets.UTF_8)) {
        hash = hash xor (byte.toLong() and 0xFFL)
        hash = (hash * 0x01000193L) and 0xFFFFFFFFL
    }
    var base = ((hash and 0x0FFFFFFFL) shl 3).toInt()
    if (base == 0) base = 8
    return base
}
```
Disjoint `PendingIntent` request codes per habit (all `PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE`):
- `baseId | 0` -> Active `NotificationManager.notify(id, ...)` ID AND single `AlarmManager` `PendingIntent` (`HabitReminderAlarmReceiver`)
- `baseId | 1` -> Content body tap `PendingIntent` (`MainActivity`, `FLAG_ACTIVITY_SINGLE_TOP | FLAG_ACTIVITY_CLEAR_TOP`, `EXTRA_HABIT_ID = habitId`)
- `baseId | 2` -> `"Done"` action `PendingIntent` (`HabitReminderActionReceiver`, `EXTRA_ACTION_ID = "mark_done"`)
- `baseId | 3` -> `"Skipped"` action `PendingIntent` (`HabitReminderActionReceiver`, `EXTRA_ACTION_ID = "skip_today"`)
- `baseId | 4` -> `"Snooze"` action `PendingIntent` (`HabitReminderActionReceiver`, `EXTRA_ACTION_ID = "snooze_30m"`)

#### 6.4.3 Android Channel v2 & Notification Builder (`HabitReminderNotifier.kt`)
- **Channel Setup (`ensureChannel(context)`):**
  - On API >= 26:
    1. `manager.deleteNotificationChannel("daily_habits_reminders")`
    2. Create `NotificationChannel("daily_habits_reminders_v2", "Habit Reminders", NotificationManager.IMPORTANCE_HIGH)` with:
       - `description = "Daily reminders and 5-minute follow-up nudges until completed, skipped, or snoozed."`
       - `enableVibration(true)`
       - `vibrationPattern = longArrayOf(0L, 250L, 150L, 250L)`
       - `setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION), AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())`
       - `lockscreenVisibility = Notification.VISIBILITY_PUBLIC`
- **Notification Delivery (`showNotification(context, record, triggerKind)`):**
  - Guard: check `NotificationManagerCompat.from(context).areNotificationsEnabled()`; if `false`, skip posting silently.
  - `NotificationCompat.Builder(context, "daily_habits_reminders_v2")`:
    - `setSmallIcon(R.mipmap.ic_launcher)`
    - `setContentTitle(record.title)`
    - `setContentText(formatBody(record.note, triggerKind))`
    - `setStyle(NotificationCompat.BigTextStyle().bigText(formatBody(record.note, triggerKind)))`
    - `setPriority(NotificationCompat.PRIORITY_HIGH)`
    - `setCategory(NotificationCompat.CATEGORY_REMINDER)`
    - `setVibrate(longArrayOf(0L, 250L, 150L, 250L))`
    - `setDefaults(NotificationCompat.DEFAULT_SOUND or NotificationCompat.DEFAULT_LIGHTS)`
    - `setOnlyAlertOnce(false)` *(CRITICAL: re-vibrates and re-pops heads-up on every 5-minute nudge while reusing 1 shade slot per habit!)*
    - `setAutoCancel(true)` *(body tap clears notification and routes to `/habits/:habitId` without resolving habit)*
    - `setContentIntent(contentPendingIntent)`
    - 3 actions in exact order:
      1. `addAction(0, "Done", donePendingIntent)`
      2. `addAction(0, "Skipped", skippedPendingIntent)`
      3. `addAction(0, "Snooze", snoozePendingIntent)`

#### 6.4.4 Exact Alarm Scheduling & Graceful Fallback (`HabitReminderAlarmScheduler.kt`)
- `canScheduleExactAlarms(context)`: `Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmManager.canScheduleExactAlarms()`.
- `scheduleSingleAlarm(context, habitId, triggerAtEpochMs, triggerKind)`:
  - Builds explicit `Intent(context, HabitReminderAlarmReceiver::class.java)` with `action = ACTION_FIRE_REMINDER`, `EXTRA_HABIT_ID = habitId`, `EXTRA_TRIGGER_KIND = triggerKind`.
  - Creates `PendingIntent.getBroadcast(context, HabitReminderIds.baseId(habitId), intent, FLAG_UPDATE_CURRENT or FLAG_IMMUTABLE)`.
  - If `canScheduleExactAlarms(context)`:
    - Try `alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtEpochMs, pendingIntent)`.
    - Catch `SecurityException` -> fall back to `alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtEpochMs, pendingIntent)`.
  - Else:
    - Call `alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtEpochMs, pendingIntent)`.
- `cancelAlarm(context, habitId)`: cancels `PendingIntent` with `FLAG_NO_CREATE or FLAG_IMMUTABLE` if present and cancels its `PendingIntent`.

#### 6.4.5 Native State Preservation Rules on `syncHabit` & `reconcileAll`
When Dart pushes a `HabitNativeRecord` (`id, title, note, hour, minute, weekdays, resolvedDateIso`):
- Compare `(existing.hour, existing.minute, existing.weekdays)` against incoming `(hour, minute, weekdays)`.
- **Schedule/time UNCHANGED and `resolvedDateIso != today`:** Preserve `existing.baseTriggeredDateIso`, `existing.snoozedDateIso`, and `existing.snoozedUntilEpochMs` so opening the app or editing a habit's title/icon/color NEVER accidentally cancels an active 30-minute snooze or stops today's 5-minute nudge loop!
- **Schedule/time CHANGED:** Reset `baseTriggeredDateIso = null`, `snoozedDateIso = null`, `snoozedUntilEpochMs = null` so the newly chosen time is evaluated fresh.
- **`resolvedDateIso == today` (completed or skipped today):** Clear `snoozedDateIso = null`, `snoozedUntilEpochMs = null`, immediately call `HabitReminderNotifier.cancelNotification(context, id)`, and schedule the single alarm for the **next scheduled day**.
- **`rearmIfPastToday == true` and `resolvedDateIso != today`:** If `isScheduledToday && now >= baseToday`, set `baseTriggeredDateIso = today` so `computeNextAlarmTrigger` resumes 5-minute nudging at `now + 5 min` (if still today before `00:00`).

---

### 6.5 App Lifecycle, Pending-Action Replay & ViewModel / UI Contracts

#### 6.5.1 `app.dart` Startup, Resume & Live Bridge Flow
1. **`_bootstrap()` Strict Order (Eliminates Stale-Snapshot Race):**
   1. `await _habitRepository.load()`
   2. `await _reminderService.initialize(onNotificationTap: ..., onMarkHabitDone: ..., onSkipHabitToday: ..., onSnoozeHabit: ..., onPendingNativeActions: _handlePendingNativeActions)`
   3. `await _drainPendingNativeActions()` *(MUST run BEFORE `reconcileAll` so native `"Done"`/`"Skipped"` taps recorded while app was terminated update `HabitRepository` first!)*
   4. `await _reconcileRemindersAndTimezone()` *(passes `resolvedTodayHabitIds: _resolvedTodayHabitIds(snap)` into `reconcileAll`!)*
2. **`_performResumeSync()` Updates:**
   - Reloads repository coalesced -> calls `await _drainPendingNativeActions()` -> checks BOTH `NotificationPermissionStatus` AND `ExactAlarmPermissionStatus`!
   - Tracks `_lastObservedExactAlarmStatus`; if `exactAlarmBecameGranted` (transitioned `denied -> granted` after returning from Android Settings!), triggers `reconcileAll(...)` immediately alongside existing `timezoneChanged || permissionBecameGranted || recoveredToReady` triggers, AND reconciles whenever local calendar date rolled over (`_lastReconciledDate != today`) so iOS's 64-slot window refreshes every new day!
3. **`_drainPendingNativeActions()` Two-Phase Replay:**
   - Guarded by a single-flight coalesced loop (matching `_reloadRepositoryCoalesced`).
   - If `snap.health is! StorageHealthReady`, returns without acknowledging.
   - Calls `final List<PendingNativeReminderAction> actions = await _reminderService.getPendingNativeActions();`.
   - For each action in FIFO order:
     - Look up `Habit? habit = snap.habitById(action.habitId)`.
     - If `habit == null || habit.isArchived`: add `action.id` to `ackIds` (discard orphaned action).
     - If `action.actionId == kNotificationActionMarkDone`:
       - Call `await _habitRepository.setHabitDayStatus(habitId: action.habitId, date: action.date, status: HabitTodayStatus.completed)`. (Works identically whether `action.date == today` OR `action.date < today` if user opened the app days later!)
       - If `Ok` (or deterministic validation rejection): add `action.id` to `ackIds`.
     - If `action.actionId == kNotificationActionSkipToday`:
       - Let `today = LocalDate.today(_clock)`.
       - If `action.date == today && habit.schedule.isScheduledOn(today)`:
         - Call `await _habitRepository.setHabitDayStatus(habitId: action.habitId, date: today, status: HabitTodayStatus.skipped)`.
       - Else if `action.date.isBefore(today)` and `snap.isCompleted(action.habitId, action.date)`:
         - Call `await _habitRepository.setHabitDayStatus(habitId: action.habitId, date: action.date, status: HabitTodayStatus.pending)` *(so a later `"Skipped"` tap on a past day clears any earlier completion and leaves that day missed)*.
       - Add `action.id` to `ackIds`.
   - If `ackIds.isNotEmpty`, call `await _reminderService.acknowledgePendingNativeActions(ackIds)`, then refresh `_todayViewModel.refreshDate()` and `_historyViewModel.refreshDate()`.
4. **Foreground Notification Actions (iOS & Test Fakes):**
   - `_performNotificationAction` (for `mark_done` / `skip_today`): after `setHabitDayStatus`, immediately calls `_reminderService.syncHabit(habit, isResolvedToday: true)` so iOS cancels all remaining follow-up nudges for today immediately!
   - `_handleNotificationSnooze(String habitId)`: looks up active reminder-enabled habit and calls `_reminderService.snoozeHabit(habit)`.
5. **iOS Background Action Isolate (`handleBackgroundNotificationResponse`):**
   - Handles `kNotificationActionMarkDone`, `kNotificationActionSkipToday`, AND `kNotificationActionSnooze`:
     - On `mark_done` / `skip_today`: applies `setHabitDayStatus` via `LocalHabitRepository`, cancels remaining today notifications for `habitId`, reschedules next-day base trigger on iOS, and signals foreground via `NotificationActionBridge`.
     - On `snooze_30m`: validates active reminder-enabled habit, computes `evaluateSnoozeAction`, writes `dh_v1_ios_reminder_snoozes`, cancels today's remaining nudges for `habitId`, and schedules `+30m` `postSnooze` + bounded 5-min follow-up `nudge` triggers within iOS's 64-slot cap!

#### 6.5.2 In-App Resolution Sync Across All ViewModels
Every in-app mutation that changes a reminder-enabled habit's resolved status on `today` MUST immediately sync `ReminderNotificationService` (non-blocking; never throws or blocks persistence):
- **`TodayViewModel`:** `toggleHabitToday`, `toggleSkipToday`, `restoreHabitStatusOnDate` (when `date == _today`), `setHabitOnDate` (when `date == _today`):
  - If habit is active and `habit.reminder != null`:
    - `bool isResolved = snapshot.statusOn(habit.id, _today) != HabitTodayStatus.pending;`
    - `bool rearmIfPast = wasResolved && !isResolved;`
    - `await _reminderService.syncHabit(habit, isResolvedToday: isResolved, rearmIfPastToday: rearmIfPast);`
- **`HistoryViewModel`:** `toggleHabitOnSelectedDate` (when `_selectedDate == _today`), `setHabitOnDate` (when `date == _today`), `restoreHabitStatusOnDate` (when `date == _today`): identical sync when `date == _today`.
- **`HabitDetailViewModel`:** `toggleDate` (when `date == _today`), `setDate` (when `date == _today`), `restoreDateStatus` (when `date == _today`), and `restoreHabit`: identical sync.
- **`HabitFormViewModel`:** `_reconcileSavedHabitReminder(savedHabit)` passes `isResolvedToday: _habitRepository.snapshot.value.statusOn(savedHabit.id, LocalDate.today(_clock)) != HabitTodayStatus.pending` (`rearmIfPastToday: false`) and reads `exactAlarmStatus` from `NotificationSyncOutcome`.
- **`ManageViewModel`:** `restoreHabit` passes `isResolvedToday: ...`; `resetCorruptedStorage` passes `resolvedTodayHabitIds: const <String>{}`.
- **Zero Today Screen UI Changes:** `TodayScreen` (`apps/mobile/lib/ui/today/widgets/today_screen.dart`) requires **zero visual or layout modifications** (no snooze badges, pills, or buttons).

#### 6.5.3 Exact-Alarm Permission UX Contract (`HabitFormScreen` & `HabitDetailScreen` — Locked 1-to-1 with `ux.md`)
- **`HabitFormViewModel` Additions:**
  - `ExactAlarmPermissionStatus get exactAlarmStatus` (defaults to `ExactAlarmPermissionStatus.notApplicable`, hydrated in `loadPermissionStatus()`, `setReminderEnabled()`, `recheckPermission()`, and `requestExactAlarmPermission()`).
  - `bool get exactAlarmBannerDismissed` + `void dismissExactAlarmBanner()`.
  - `Future<ExactAlarmPermissionStatus> requestExactAlarmPermission()` (calls `_reminderService.requestExactAlarmPermission()`, updates state).
  - `Future<void> recheckExactAlarmPermissionAndReconcile()` (called by `HabitFormScreen` on `AppLifecycleState.resumed`; if `exactAlarmStatus` transitions to `granted`, clears banner dismissal and calls `_reminderService.reconcileAll(snap.activeHabits, resolvedTodayHabitIds: ...)`).
- **`HabitFormScreen` (`_ReminderSectionCard`) Copy & Visibility Rules:**
  - Standard `NotificationPermissionStatus.denied` takes strict priority (never stack two warning banners).
  - When `permissionStatus == granted`:
    - `exactAlarmStatus == granted`: `"Vibrates and nudges every 5 minutes until done, skipped, snoozed, or midnight."`
    - `exactAlarmStatus == denied && !exactAlarmBannerDismissed`: inline `warningContainer` card (`Icons.schedule_outlined`, `1px scheme.outline`, `liveRegion: true`): `"Reminders will still fire, but Android may delay 5-minute nudges and 30-minute snoozes unless exact alarms are allowed."` + `'Allow exact alarms'` (`AppButtonVariant.outline`) & `'Dismiss'` (`AppButtonVariant.ghost`).
    - `exactAlarmStatus == denied && exactAlarmBannerDismissed`: `"Using flexible timing — 5-minute nudges and snoozes may be delayed by Android."`
    - `exactAlarmStatus == notApplicable` (iOS): `"Alerts and nudges every 5 minutes until done, skipped, snoozed, or midnight. iOS may limit follow-up nudges when many reminders are active."`
  - When `permissionStatus == notDetermined`: `"Nudges every 5 minutes until done, skipped, snoozed, or midnight."`
  - When `permissionStatus == unsupported` or `denied`: existing copy unchanged.
- **`HabitDetailViewModel` & `HabitDetailScreen` (`_HabitOverviewCard`) Additions:**
  - Exposes `ExactAlarmPermissionStatus get exactAlarmStatus`, `Future<ExactAlarmPermissionStatus> requestExactAlarmPermission()`, and `Future<void> recheckPermissionsOnResume()` (called on `AppLifecycleState.resumed`).
  - When `!habit.isArchived && habit.reminder != null && permissionStatus == NotificationPermissionStatus.granted && exactAlarmStatus == ExactAlarmPermissionStatus.denied`:
    - Reminder row value: `'$clock daily · Flexible timing'` (or `'$clock on scheduled days · Flexible timing'`) with `trailing: const AppStatusBadge(label: 'Flexible timing', tone: AppStatusTone.warning)`.
    - Below metadata rows inside `_HabitOverviewCard`: compact inline note (`"Allow exact alarms for on-time 5-minute nudges and 30-minute snoozes."`) + `'Allow exact alarms'` (`AppButtonVariant.outline`).

---

## 7. Required Verification & Test Matrix Plan

Automated tests cover all seven verification layers below and pass `dart format --output=none --set-exit-if-changed .`, `flutter analyze --fatal-warnings`, `flutter test`, and `flutter build web --no-pub`:

| Test Suite / Path | Required Assertions & Coverage |
| :--- | :--- |
| **1. Pure-Dart `ReminderScheduleEngine`** (`test/domain/logic/reminder_schedule_engine_test.dart`) | - Initial trigger before/after base time (daily & specific weekdays); brand-new habit saved after base time waits until next scheduled day (`rearmIfPastToday: false`).<br>- Early resolve (`completed` or `skipped` before base time) completely suppresses today's reminder and schedules next scheduled day.<br>- Uncheck/unskip (`rearmIfPastToday: true`) before base time re-arms today's base; after base time resumes `+5 min` nudge.<br>- Alarm fire chains every 5 minutes (`initial` -> `nudge` -> `nudge`...) with zero count cap until `23:55` -> `00:00` crosses midnight -> switches to next scheduled day (`initial`).<br>- Delayed `23:55` alarm firing at `00:01` next day does NOT fire phantom notification and reschedules cleanly.<br>- 30-minute Snooze sets `postSnooze` at `now + 30 min`, then resumes `+5 min` `nudge` after firing; Snooze at `23:40` (`00:10` tomorrow) stops today's nudges and schedules next scheduled day.<br>- Early jitter tolerance (`15s`) fires cleanly without double-looping.<br>- DST spring-forward (`02:30` gap) & fall-back (`01:30` fold) preserve exact `+5m`/`+30m` elapsed intervals and local calendar-day boundaries.<br>- `formatReminderNotificationBody` produces all 3 exact copy variants (with and without custom note).<br>- `computeIosNotificationPlan` strictly enforces `<= 64` total slots across 1, 4, 10, and 100 habits, divides remaining slots fairly round-robin, and suppresses today's trigger when resolved before base time. |
| **2. Android Bridge & Notification Service** (`test/data/services/reminder_notification_service_test.dart`) | - Channel ID is `daily_habits_reminders_v2`, legacy `daily_habits_reminders` deleted, vibration pattern `[0, 250, 150, 250]`, action labels strictly `'Done'`, `'Skipped'`, `'Snooze'` with IDs `'mark_done'`, `'skip_today'`, `'snooze_30m'`.<br>- Android `initialize()` cancels legacy `flutter_local_notifications` pending requests once and forwards cold-start tap `habitId`.<br>- Android `syncHabit`, `cancelHabit`, `reconcileAll`, `getExactAlarmPermissionStatus`, `requestExactAlarmPermission`, `getPendingNativeActions`, `acknowledgePendingNativeActions` verified via `FakeAndroidReminderBridge`.<br>- iOS `syncHabit` / `reconcileAll` / `snoozeHabit` / background isolate (`Done`, `Skipped`, `Snooze`) persist and self-heal `dh_v1_ios_reminder_snoozes`, cancel remaining today nudges on resolve, and cap pending requests at `<= 64`. |
| **3. App Lifecycle & Two-Phase Pending Action Drain** (`test/app_test.dart`) | - On startup (`_bootstrap`), pending native actions (`mark_done` for yesterday & today, `skip_today` for today & past day) drain into `LocalHabitRepository` **before** `reconcileAll`, then acknowledge processed IDs.<br>- Live `onPendingNativeActions` callback updates Today screen immediately while foregrounded.<br>- When storage is `StorageHealthCorrupted`, pending native actions are NOT acknowledged and NOT applied.<br>- App resume transitions `exactAlarmStatus: denied -> granted` and triggers automatic `reconcileAll`. |
| **4. In-App Resolution Sync Across ViewModels** (`test/ui/today/today_view_model_test.dart`, `test/ui/history/history_view_model_test.dart`, `test/ui/habit_detail/habit_detail_view_model_test.dart`) | - Completing or skipping a reminder-enabled habit on Today, History (today), or Habit Detail (today) immediately calls `syncHabit(..., isResolvedToday: true)`.<br>- Unchecking, unskipping, or tapping Undo back to `pending` calls `syncHabit(..., isResolvedToday: false, rearmIfPastToday: true)`.<br>- Toggling past dates on History / Habit Detail does NOT disturb today's active reminder.<br>- `HabitFormViewModel` and `ManageViewModel` pass accurate `isResolvedToday`. |
| **5. Exact-Alarm UX & A11y (`HabitFormScreen` & `HabitDetailScreen`)** (`test/ui/habit_detail/habit_form_screen_test.dart`, `test/ui/habit_detail/habit_detail_screen_test.dart`) | - `HabitFormScreen` renders exact-alarm `warningContainer` card only when `permissionStatus == granted && exactAlarmStatus == denied`; never stacks with notification-denied banner; `'Allow exact alarms'` calls `requestExactAlarmPermission()`; `'Dismiss'` switches to flexible-timing helper copy; iOS (`notApplicable`) and Android exact (`granted`) show locked helper copy.<br>- `HabitDetailScreen` renders `'Flexible timing'` badge + inline `'Allow exact alarms'` button only when active + reminder enabled + `permissionStatus == granted && exactAlarmStatus == denied`.<br>- `TodayScreen` remains completely unchanged (zero Snooze UI).<br>- Passes text scaling (`1.0x`, `1.5x`, `2.0x`), Light/Dark contrast, and `Semantics` checks. |
| **6. Security & Input Hardening** (`test/security/security_hardening_test.dart`) | - Rejects invalid/oversized/prototype-polluted `dh_v1_ios_reminder_snoozes` cleanly without setting `StorageHealthCorrupted`.<br>- Rejects invalid `habitId` / unknown `actionId` / unscheduled `skip_today` in both iOS background handler and Android pending-action replay. |
| **7. Web & Android Native Build Verification** | - `flutter analyze --fatal-warnings`, `flutter test`, `flutter build web --no-pub` (verifying zero `dart:io` imports), and `flutter build apk --debug --dart-define-from-file=config/dev.json` (verifying Kotlin compilation + `AndroidManifest.xml` merge). |

---

## 8. Amendment Log

| Date | Summary of Change |
| :--- | :--- |
| `2026-12-07` | Initial contract for `smart-reminder-nudges` (native Android self-chaining `AlarmManager` engine, channel v2 + vibration, exact-alarm permission contract, two-phase pending-action replay, pure-Dart schedule engine, iOS 64-slot allocator, aligned with `ux.md`). |
| `2026-12-07` | Hid all reminder UI when `permissionStatus == NotificationPermissionStatus.unsupported` (Web & macOS) — omit `_ReminderSectionCard` on Habit Form (preserving any pre-existing `habit.reminder` untouched on Edit), omit the `Reminder` row on Habit Detail, and omit reminder time pills/suffixes on Today and Manage. |
| `2026-12-09` | Replaced Android notification small icon `R.mipmap.ic_launcher` with dedicated 24×24dp monochrome vector drawable `R.drawable.ic_stat_daily_habits` and Nordic Calm pine shade accent (`0xFF2A5D52`). |
