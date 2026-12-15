# System & API Contract: `Habit Skip Today`

- **Feature Slug:** `habit-skip-today`
- **Status:** `Implemented (Merged to main)`
- **Impacted Components:** `apps/mobile/` *(strictly single-app local-only topology; zero new top-level workspace packages, services, agents, or Firebase directories)*
- **Companion UX Spec:** [`ux.md`](./ux.md)
- **Companion Schema:** `N/A` *(strictly local-only Flutter client; all domain models live inside `apps/mobile/lib/domain/models/`)*
- **Baseline Contracts:** [`docs/specs/daily-habits-mvp/contract.md`](../daily-habits-mvp/contract.md), [`docs/specs/habit-icons-colors/contract.md`](../habit-icons-colors/contract.md)

---

## 1. Architecture & Boundary Decision Record (ADR)

### 1.1 Compute & Persistence Split
- **Local-Only On-Device Persistence (`apps/mobile/`):**
  - Reaffirms strictly **Local-Only On-Device** persistence via `LocalStorageService` (`SharedPreferencesAsync` + versioned `StorageEnvelope` JSON documents) inside `apps/mobile/`.
  - Introduces a single lightweight, date-scoped storage key **`dh_v1_skips`** inside the existing **`schemaVersion: 1` (`kHabitSchemaVersion = 1`)** contract, storing `{ "date": "YYYY-MM-DD", "habitIds": [...] }` exclusively for today's explicitly skipped habits.
  - **Why Dedicated `dh_v1_skips` Instead of Monthly Shards (`dh_v1_completions_YYYY_MM`):**
    1. **Domain Semantics:** `"Skipped"` exists strictly for `today`. Once local midnight passes, a skipped habit is indistinguishable from a missed habit across streaks, History, and Habit Detail. Storing historical skips in monthly shards would leak dead state that has zero product meaning after midnight.
    2. **Zero-Loss M1–M5 Upgrades:** `dh_v1_habits`, `dh_v1_completions_YYYY_MM`, and `dh_v1_settings` remain 100% unchanged on disk. Existing devices without `dh_v1_skips` hydrate cleanly as an empty skip set with zero migration dialogs.
    3. **Zero-Write Auto-Expiry:** If `dh_v1_skips` carries a `date != today` (e.g., yesterday after midnight rollover or future date after clock skew/timezone travel), readers treat the active skip set for `today` as empty immediately in memory with **zero eager disk write on read**, and the next skip write on `today` cleanly replaces the key.
    4. **Tiny Footprint & Background Isolate Safety:** Even at hard maximum capacity (`200` habits skipped today), `dh_v1_skips` serializes to ~`5.0 KiB` (over `100x` below the `512 KiB` per-key cap) and works atomically inside both `LocalHabitRepository`'s FIFO mutex and the background notification isolate (`handleBackgroundNotificationResponse`).
  - **Zero New Third-Party Dependencies:** Uses existing `flutter_local_notifications`, `shared_preferences`, `material_ui`, and pure Dart standard libraries. Zero additions to `apps/mobile/pubspec.yaml`.
  - **Future Migration Path:** All UI ViewModels and notification action handlers depend solely on the abstract `HabitRepository` interface (`HabitStoreSnapshot`, `setHabitDayStatus`, `setCompletion`, `toggleCompletion`). Adding optional JSON export/import or cloud sync later requires zero domain or UI contract changes.
- **Firebase Client Essentials:** `N/A` *(zero Firebase Auth, App Check, Firestore, Storage, Hosting, or Firebase AI Logic)*.
- **Serverless Backend (`services/<name>/`):** `N/A` *(zero Cloud Run services or remote endpoints)*.
- **AI Agent (`agents/<name>/`):** `N/A` *(zero Google ADK agents)*.

### 1.2 Layered MVVM File Map (`apps/mobile/lib/`)
```text
apps/mobile/lib/
├── app.dart                                   # UPDATED: Wires onSkipHabitToday foreground callback & shared _performNotificationAction
├── domain/
│   ├── errors/
│   │   └── domain_error.dart                  # UPDATED: Adds validationSkipDateNotToday & habitUnscheduledSkipDisallowed
│   ├── logic/
│   │   └── streak_calculator.dart             # UPDATED: Optional isSkippedToday on classifyDay, computeCurrentStreak, summarizeHabit
│   └── models/
│       └── habit_today_status.dart            # NEW: Pure-Dart HabitTodayStatus { pending, completed, skipped } (ZERO Flutter imports)
├── data/
│   ├── repositories/
│   │   ├── habit_repository.dart              # UPDATED: HabitStoreSnapshot skip fields/helpers + HabitRepository.setHabitDayStatus
│   │   ├── local_habit_repository.dart        # UPDATED: kSkipsStorageKey ('dh_v1_skips'), atomic mutual exclusivity, scrub on archive/delete/unscheduled edit, corruption quarantine
│   │   └── fake_habit_repository.dart         # UPDATED: Mirrors LocalHabitRepository skip state, mutual exclusivity, and validation
│   └── services/
│       ├── reminder_notification_service.dart             # UPDATED: kNotificationActionSkipToday = 'skip_today' + initialize(..., onSkipHabitToday)
│       ├── flutter_local_notification_service.dart        # UPDATED: Android & iOS 'Skip' action + unified applyHabitNotificationAction + background FIFO queue
│       ├── unsupported_reminder_notification_service.dart # UPDATED: Accepts optional onSkipHabitToday in initialize()
│       ├── fake_reminder_notification_service.dart        # UPDATED: Accepts onSkipHabitToday & routes simulateNotificationAction(actionId: kNotificationActionSkipToday)
│       └── notification_action_bridge_*.dart              # DOCS UPDATED: Existing habitId port triggers foreground reload for both completions and skips
└── ui/
    ├── shared/
    │   ├── habit_skip_toggle.dart             # NEW: 48x48dp circular HabitSkipToggle widget paired beside HabitCheckInToggle
    │   └── habit_calendar_widgets.dart        # UPDATED: Optional skippedTodayHabitIds on HabitSevenDayStripCard & HabitMonthCalendarCard (single-habit & aggregate missed parity)
    ├── today/
    │   ├── view_models/today_view_model.dart  # UPDATED: TodayHabitItem.todayStatus, toggleSkipToday, restoreHabitStatusOnDate, passes isSkippedToday to StreakCalculator
    │   └── widgets/today_screen.dart          # UPDATED: Inline HabitSkipToggle on scheduled cards, muted skipped styling + 'Skipped' badge, narrow reflow, atomic Undo
    ├── history/
    │   ├── view_models/history_view_model.dart # UPDATED: Adds restoreHabitStatusOnDate for faithful Undo on previously-skipped today
    │   └── widgets/history_screen.dart        # UPDATED: Passes skippedTodayHabitIds to calendars & restores previousStatus on Undo (zero 'Skipped' UI copy)
    └── habit_detail/
        ├── view_models/habit_detail_view_model.dart # UPDATED: Passes isSkippedToday to StreakCalculator.summarizeHabit + adds restoreHabitStatusOnDate
        └── widgets/habit_detail_screen.dart   # UPDATED: Passes skippedTodayHabitIds to calendars & restores previousStatus on Undo (zero 'Skipped' UI copy)
```

- **Strict Domain Purity Rule:** `apps/mobile/lib/domain/models/habit_today_status.dart`, `domain/logic/streak_calculator.dart`, and `domain/errors/domain_error.dart` MUST NOT import `dart:ui`, `package:flutter/*`, or `package:material_ui/*`.
- **Zero `dart:io` Rule:** All modified and new files under `apps/mobile/lib/` remain free of `dart:io` imports so `flutter build web --no-pub` always compiles cleanly.

### 1.3 Local Development, Background Isolate & Upgrade Strategy
- **Local Runs:** Identical to MVP (`flutter run --dart-define-from-file=config/dev.json` on iOS, Android, macOS, and Web).
- **Physical Android In-Place Upgrades:** Continue using `flutter build apk --release --dart-define-from-file=config/dev.json` followed by `adb -s <device-id> install -r build/app/outputs/flutter-apk/app-release.apk` so existing `SharedPreferences` keys (`dh_v1_habits`, `dh_v1_completions_*`, `dh_v1_settings`) are preserved intact.
- **Automatic Post-Upgrade Notification Action Rollout:**
  - **iOS:** `buildHabitReminderInitializationSettings()` re-registers `kHabitReminderCategoryId` with both `'Mark done'` and `'Skip'` on every app launch (`_reminderService.initialize`), so existing scheduled reminders immediately display both actions.
  - **Android:** `app.dart` runs `_reconcileRemindersAndTimezone()` (`reconcileAll`) on startup whenever notification permission is granted, rescheduling active reminders with the updated `AndroidNotificationDetails.actions` containing both `'Mark done'` and `'Skip'`.
- **Background Isolate Reload Safety:** Every background notification action (`mark_done` or `skip_today`) executes inside the serialized non-poisoning `_backgroundActionQueueTail` FIFO queue, instantiates a fresh `LocalHabitRepository(storage: SharedPreferencesLocalStorageService())`, loads all persisted keys (`dh_v1_habits`, `dh_v1_settings`, `dh_v1_skips`, `dh_v1_completions_*`), applies the atomic mutation, disposes the repository in `finally`, and signals any open foreground isolate over `kNotificationActionSyncPortName` so `app.dart` coalesced-reloads all keys immediately.

---

## 2. Authentication, Authorization & Trust Boundary

- **Required Client Headers (HTTP / SSE):** `N/A` *(strictly local-only; zero network transport)*.
- **Identity & Tenant Scoping:** `N/A` *(single-device personal app)*.
- **On-Device Trust Boundary (Untrusted Persistence & Notification Payload Hardening):**
  - Treat all bytes stored in `dh_v1_skips` as **untrusted external input**, enforced by `LocalStorageService`'s pre-`jsonDecode` `512 KiB` UTF-8 byte cap and `assertAllowedJsonKeys` prototype-pollution guard (`__proto__`, `constructor`, `prototype`).
  - **Fail-Closed Corruption Isolation:** Malformed JSON, oversized bytes, `schemaVersion != 1`, unknown/prototype keys, invalid calendar date (e.g., `"2026-02-30"`), year `< 2000`, non-list or empty `habitIds`, length `> 200`, duplicate IDs, or invalid habit ID strings in `dh_v1_skips` MUST transition `LocalHabitRepository` into `StorageHealthCorrupted(corruptedKeys: [..., 'dh_v1_skips'])` without overwriting raw bytes.
  - **Quarantine-Safe Recovery:** On user-confirmed `resetCorruptedStorage()`, `dh_v1_skips` is quarantined via `LocalStorageService.quarantineRawEntry` into `dh_corrupt_backup_<paddedEpoch>_<index>_dh_v1_skips` (subject to the `kMaxCorruptBackups = 3` FIFO cap) and deleted, leaving intact `dh_v1_habits`, `dh_v1_settings`, and `dh_v1_completions_*` shards completely untouched.
  - **Untrusted Notification Action Payloads:** Both foreground (`_handleNotificationResponse`) and background (`handleBackgroundNotificationResponse`, `enqueueBackgroundNotificationAction`, `applyHabitNotificationAction`) MUST validate `responseType == NotificationResponseType.selectedNotificationAction`, `actionId` in `{kNotificationActionMarkDone, kNotificationActionSkipToday}`, and `HabitValidator.isValidHabitId(payload)` before touching storage, and MUST fail closed (`Ok(false)`) when storage is corrupted/unreadable, the habit is missing/archived, or a skip targets a habit not scheduled for `today`.
  - **Human-Safe Error Surface:** UI surfaces strictly human-safe copy mapped from `DomainErrorCode`; raw storage keys (`dh_v1_skips`), JSON payloads, and stack traces are never shown to users.

---

## 3A. Cloud Firestore & Storage Schema (For `firebase-rules-specialist`)

`N/A` — Strictly local-only on-device persistence (see **Section 3B**). No `firebase/` rules or indexes are created.

---

## 3B. On-Device Local Persistence Schema (`dh_v1_skips` Addition)

### 3B.1 Key Partitioning & Updated Capacity Budget
All existing keys (`dh_v1_habits`, `dh_v1_completions_YYYY_MM`, `dh_v1_settings`, `dh_corrupt_backup_*`) and `kHabitSchemaVersion = 1` remain **unchanged**. One new date-scoped key is added:

| Storage Key / Constant | Schema Version | Retention | Worst-Case Payload Math (`200` Habits) | Safety Cap |
| :--- | :--- | :--- | :--- | :--- |
| `dh_v1_skips` (`kSkipsStorageKey`) | `1` *(unchanged)* | Single local calendar day (auto-expires on read when `date != today`; deleted when empty) | `200` habits × ~`24` B ID + ~`100` B envelope ≈ **`5.0 KiB`** | `512 KiB` (~**`102x` headroom**) |
| `dh_v1_habits` | `1` *(unchanged)* | Persistent | ~`93 KiB` | `512 KiB` |
| `dh_v1_completions_YYYY_MM` | `1` *(unchanged)* | Unlimited multi-year | ~`149 KiB` per month | `512 KiB` |
| `dh_v1_settings` | `1` *(unchanged)* | Persistent | `< 512 B` | `512 KiB` |

### 3B.2 Key `dh_v1_skips` — Daily Skips Payload Shape
```json
{
  "schemaVersion": 1,
  "updatedAtIso": "2026-12-06T14:30:00.000Z",
  "payload": {
    "date": "2026-12-06",
    "habitIds": [
      "hab_m4k2p8q1_a7f3c9b2",
      "hab_m4k2p9z0_19e4b2a1"
    ]
  }
}
```

### 3B.3 Field Validation Matrix (`dh_v1_skips`)
`_skipsPayloadAllowedKeys = <String>{'date', 'habitIds'}` (validated first via `assertAllowedJsonKeys(envelope.payload, _skipsPayloadAllowedKeys, objectName: 'daily skips')`).

| Field | JSON Type | Required | Mutable on Update? | Validation & Bounds | On Violation (Read) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `schemaVersion` | `int` | Yes | **No** | Must equal `kHabitSchemaVersion` (`1`) | `STORAGE_CORRUPTED` |
| `updatedAtIso` | `string` | Yes | Yes | Strict ISO-8601 UTC timestamp | `STORAGE_CORRUPTED` |
| `payload.date` | `string` | Yes | Yes | Strictly validated `YYYY-MM-DD` via `LocalDate.tryParse(raw)` with `date.year >= kMinCompletionYear` (`2000`) | `STORAGE_CORRUPTED` |
| `payload.habitIds` | `array<string>` | Yes | Yes | Non-empty (`1..200`) deduplicated list of strings passing `HabitValidator.isValidHabitId`; sorted lexicographically on write | `STORAGE_CORRUPTED` |

### 3B.4 Lifecycle, Rollover, Mutual Exclusivity & Scrubbing Invariants
1. **Empty Key Pruning:** Whenever the skipped set for `today` becomes empty (via un-skip, marking Done, archiving, deleting, or schedule edit), `LocalHabitRepository` deletes `dh_v1_skips` via `_storage.delete(key: kSkipsStorageKey)` rather than writing an empty array (mirroring empty completion shard pruning).
2. **Midnight Rollover & Clock-Skew Auto-Expiry (Read-Only):**
   - `_loadSkipsKey` ALWAYS validates the schema of `dh_v1_skips` even if `payload.date != today` so tampered bytes are never silently masked.
   - `HabitStoreSnapshot` retains `(skippedDate, skippedHabitIds)`. Readers query `snapshot.isSkippedOn(habitId, date)` / `snapshot.skippedHabitIdsOn(date)` which check `skippedDate == date`.
   - At local midnight (`today` advances) or backward clock skew (`skippedDate > today`), stale skips immediately evaluate to empty without requiring a disk write on read.
   - The next skip write on the new `today` replaces `dh_v1_skips` with `{ "date": today.toIsoDate(), "habitIds": [habitId] }`, automatically dropping stale prior-day IDs.
3. **Strict Mutual Exclusivity (`completed` vs. `skipped` on `today`):**
   - A habit can **never** be both `completed` and `skipped` on `today`.
   - **Transitioning to `completed` (from `setCompletion(..., isCompleted: true)`, `toggleCompletion`, or `setHabitDayStatus(..., completed)`):**
     1. Write `dh_v1_completions_YYYY_MM` first; if write fails, abort without modifying `dh_v1_skips` or emitting a snapshot.
     2. If `current.skippedDate == date && current.skippedHabitIds.contains(habitId)`, remove `habitId` from `dh_v1_skips` (deleting the key if empty).
     3. Emit a single atomic `HabitStoreSnapshot`.
   - **Transitioning to `skipped` (via `setHabitDayStatus(..., skipped)`):**
     1. Validate `habit != null`, `!habit.isArchived`, `date == today`, and `habit.schedule.isScheduledOn(date)`.
     2. Write `dh_v1_skips` for `today` first; if write fails, abort without modifying `dh_v1_completions_YYYY_MM` or emitting a snapshot.
     3. If `current.isCompleted(habitId, date)`, remove `habitId` from `date` in `dh_v1_completions_YYYY_MM` (pruning empty day/shard).
     4. Emit a single atomic `HabitStoreSnapshot`.
   - **Defensive Read Precedence:** Even if an external crash occurred mid-write between the two keys, `HabitStoreSnapshot.isSkippedOn` and `skippedHabitIdsOn` return `false` / exclude any `habitId` present in `completionsByDate[date]`, guaranteeing `completed` always wins over `skipped` on read so no user completion is ever hidden.
4. **Catalog Mutation Scrubbing:**
   - **`deleteHabit(habitId)`:** Scrubs `habitId` from `dh_v1_skips` (if present) alongside `dh_v1_habits` and all affected `dh_v1_completions_*` shards.
   - **`archiveHabit(habitId)`:** Scrubs `habitId` from `dh_v1_skips` (if present) so restoring the habit later the same day returns it cleanly as `pending`.
   - **`updateHabit(habitId, draft)`:** If `current.skippedDate == today && current.skippedHabitIds.contains(habitId)` AND `!updated.schedule.isScheduledOn(today)`, scrubs `habitId` from `dh_v1_skips` so an unscheduled habit never remains skipped.
   - **Orphan ID Tolerance on Read:** If `dh_v1_skips` ever contains an unknown `habitId` (e.g., interrupted delete), readers ignore unknown IDs rather than crashing.

---

## 4. HTTP / Streaming API Contract (`services/<name>/`)

`N/A` — Strictly local-only Flutter client; zero HTTP/SSE endpoints.

---

## 5. ADK Agent Contract (`agents/<name>/`)

`N/A` — No AI agent in scope.

---

## 6. Dart 3.14 Domain Models, Streak Engine, Repository, Notification & UI Contracts

All new and updated public classes MUST use Dart 3.14 immutable `final class` / `final class const` primary constructors (with `///` doc comments on every public declaring parameter and documented `this;` constructor body), exhaustive `switch` expressions, explicit public types, and zero code generation.

### 6.1 Pure-Dart `HabitTodayStatus` (`apps/mobile/lib/domain/models/habit_today_status.dart`)

> **Import Constraint:** Zero `dart:ui`, `package:flutter/*`, or `package:material_ui/*` imports permitted in this file.

```dart
/// Mutually exclusive check-in status for a habit on today's local calendar date.
///
/// Only scheduled active habits may enter [skipped]; unscheduled active habits
/// transition strictly between [pending] and [completed] (bonus check-in).
enum HabitTodayStatus {
  /// Habit has neither been completed nor skipped today.
  pending,

  /// Habit has been marked completed today.
  completed,

  /// Scheduled habit has been explicitly skipped for today.
  ///
  /// Treated immediately as missed by streak and history calculations, and
  /// expires automatically at local midnight rollover.
  skipped,
}
```

### 6.2 Updated `DomainErrorCode` (`apps/mobile/lib/domain/errors/domain_error.dart`)
Add two deterministic error codes to `DomainErrorCode` and `defaultMessageForDomainError(...)`:

| `DomainErrorCode` | Wire String Code | Trigger Condition | Blocking? | Canonical Human-Safe UI Copy |
| :--- | :--- | :--- | :--- | :--- |
| `validationSkipDateNotToday` | `VALIDATION_SKIP_DATE_NOT_TODAY` | `setHabitDayStatus(..., status: HabitTodayStatus.skipped)` called with `date != LocalDate.today(clock)` | Blocks mutation | `"Habits can only be skipped for today."` |
| `habitUnscheduledSkipDisallowed` | `HABIT_UNSCHEDULED_SKIP_DISALLOWED` | `setHabitDayStatus(..., status: HabitTodayStatus.skipped)` called for an active habit where `!habit.schedule.isScheduledOn(date)` | Blocks mutation | `"Only habits scheduled for today can be skipped."` |

*(Existing codes reused without change: `habitNotFound`, `habitArchivedCompletionDisallowed`, `validationFutureDateNotAllowed`, `storageCorrupted`, `storageWriteFailed`, `storageReadFailed`.)*

### 6.3 Updated `StreakCalculator` (`apps/mobile/lib/domain/logic/streak_calculator.dart`)
All existing signatures remain **100% backward-compatible** via optional `bool isSkippedToday = false`:

1. **`classifyDay`:**
   ```dart
   static HabitDayState classifyDay({
     required Habit habit,
     required LocalDate date,
     required Set<LocalDate> completedDates,
     required LocalDate today,
     bool isSkippedToday = false,
   })
   ```
   - `date.isAfter(today)` → `HabitDayState.future`
   - `completedDates.contains(date)` → `HabitDayState.completed` *(takes precedence over `isSkippedToday`)*
   - `date == today && habit.schedule.isScheduledOn(date)` → `isSkippedToday ? HabitDayState.missed : HabitDayState.pending`
   - `date.isBefore(habit.createdLocalDate)` → `HabitDayState.beforeCreated`
   - `habit.schedule.isScheduledOn(date)` → `HabitDayState.missed`
   - Else → `HabitDayState.notScheduled`

2. **`computeCurrentStreak`:**
   ```dart
   static int computeCurrentStreak({
     required Habit habit,
     required Set<LocalDate> completedDates,
     required LocalDate today,
     bool isSkippedToday = false,
   })
   ```
   - After filtering `validCompleted = _filterNonFuture(completedDates, today)`:
     - If `validCompleted.isEmpty` → return `0`.
     - **Immediate Grace Forfeiture:** If `isSkippedToday && habit.schedule.isScheduledOn(today) && !validCompleted.contains(today)` → return `0`.
     - Otherwise, existing today-pending grace + unscheduled-day skip walk runs unchanged.
   - **Seamless Restoration & Rollover Guarantee:**
     - If un-skipped later today (`isSkippedToday == false`), `currentStreak` immediately restores to the prior consecutive run from `today - 1`.
     - If completed later today (`validCompleted.contains(today)`), `currentStreak` advances to `priorRun + 1`.
     - At local midnight rollover (yesterday was skipped, so yesterday is missing from `validCompleted` and scheduled), `currentStreak` remains `0` with zero discontinuity.

3. **`summarizeHabit`:**
   ```dart
   static HabitStreakSummary summarizeHabit({
     required Habit habit,
     required Set<LocalDate> completedDates,
     required LocalDate today,
     bool isSkippedToday = false,
   })
   ```
   - Forwards `isSkippedToday: isSkippedToday` to both `computeCurrentStreak(...)` and `classifyDay(...)` for all 7 days (`classifyDay` applies it strictly when `day == today`).
   - `bestStreak` and `totalCompletions` remain pure functions of `validCompleted` (historical `bestStreak` is preserved when today is skipped; `bestStreak >= currentStreak` invariant continues to hold).

4. **`summarizeDay` (`DailyProgressSummary`) & `computeWindowCompletionRate`:**
   - **UNCHANGED.** `DailyProgressSummary` remains strictly `(date, scheduledCount, completedScheduledCount, bonusCompletedCount)` with zero `skippedCount` or denominator change.
   - `computeWindowCompletionRate` already counts scheduled uncompleted occurrences on `today` in `totalScheduled` and not `completedScheduled`, matching missed-today semantics automatically.

### 6.4 Updated `HabitStoreSnapshot` & `HabitRepository` (`apps/mobile/lib/data/repositories/habit_repository.dart`)

#### `HabitStoreSnapshot` Additions (Backward-Compatible Optional Parameters)
```dart
final class const HabitStoreSnapshot({
  required final StorageHealthState health,
  required final List<Habit> habits,
  required final Map<LocalDate, Set<String>> completionsByDate,
  required final HabitSettings settings,

  /// Local calendar date for which [skippedHabitIds] applies, or `null` when
  /// no daily skips are stored.
  final LocalDate? skippedDate,

  /// Unmodifiable set of habit IDs explicitly skipped on [skippedDate].
  final Set<String> skippedHabitIds = const <String>{},

  final AppException? loadError,
}) {
  /// Creates a [HabitStoreSnapshot].
  this;

  /// Whether [habitId] is explicitly skipped on [date] (and not completed).
  ///
  /// Automatically returns `false` when `skippedDate != date` (midnight
  /// rollover / timezone skew) or when [habitId] is completed on [date].
  bool isSkippedOn(String habitId, LocalDate date) =>
      skippedDate == date &&
      skippedHabitIds.contains(habitId) &&
      !isCompleted(habitId, date);

  /// Unmodifiable set of habit IDs effectively skipped on [date].
  ///
  /// Returns an empty set whenever `skippedDate != date` and excludes any ID
  /// that also has a recorded completion on [date].
  Set<String> skippedHabitIdsOn(LocalDate date) {
    if (skippedDate != date || skippedHabitIds.isEmpty) {
      return const <String>{};
    }
    final Set<String>? completed = completionsByDate[date];
    if (completed == null || completed.isEmpty) {
      return skippedHabitIds;
    }
    return Set<String>.unmodifiable(<String>{
      for (final String id in skippedHabitIds)
        if (!completed.contains(id)) id,
    });
  }

  /// Mutually exclusive status for [habitId] on [date] (`completed` > `skipped` > `pending`).
  HabitTodayStatus statusOn(String habitId, LocalDate date) {
    if (isCompleted(habitId, date)) {
      return HabitTodayStatus.completed;
    }
    if (isSkippedOn(habitId, date)) {
      return HabitTodayStatus.skipped;
    }
    return HabitTodayStatus.pending;
  }
}
```

#### `HabitRepository` Method Addition
Keep all existing methods and signatures (`load`, `reload`, `retryLoad`, `resetCorruptedStorage`, `createHabit`, `updateHabit`, `archiveHabit`, `unarchiveHabit`, `deleteHabit`, `reorderActiveHabits`, `toggleCompletion`, `setCompletion`, `updateSettings`, `dispose`) verbatim, upgrading `setCompletion(..., isCompleted: true)` to clear any skip on `date`, and add one atomic tri-state method:

```dart
/// Atomically transitions [habitId] on [date] to mutually exclusive [status].
///
/// - [HabitTodayStatus.completed]: records completion on [date] and clears any
///   skip for [habitId] on [date]. Permitted on any non-future date
///   (`date <= today`, `year >= 2000`) for active habits (including bonus
///   unscheduled check-ins).
/// - [HabitTodayStatus.pending]: removes both completion and skip for
///   [habitId] on [date]. Permitted on any non-future date for active habits.
/// - [HabitTodayStatus.skipped]: records skip for [habitId] on [date] in
///   `dh_v1_skips` and removes any completion for [habitId] on [date].
///   Strictly restricted to `date == today` and active habits scheduled on
///   [date]; rejects past/future dates with
///   [DomainErrorCode.validationSkipDateNotToday] and unscheduled habits with
///   [DomainErrorCode.habitUnscheduledSkipDisallowed].
///
/// Idempotent: requesting the current effective status returns `Ok(status)`
/// without unnecessary disk writes.
Future<Result<HabitTodayStatus>> setHabitDayStatus({
  required String habitId,
  required LocalDate date,
  required HabitTodayStatus status,
});
```

- **`FakeHabitRepository` Constructor Update:** Adds optional `LocalDate? initialSkippedDate` and `Set<String> initialSkippedHabitIds = const <String>{}` (defaulting to `null` / empty) and mirrors `LocalHabitRepository`'s exact validation, mutual exclusivity, idempotency, scrubbing on `archiveHabit`/`deleteHabit`/`updateHabit`, and `resetCorruptedStorage` reset behavior.
- **`LocalHabitRepository` Constant:** Exports `const String kSkipsStorageKey = 'dh_v1_skips';`.

### 6.5 Interactive Notification Action Contract (`lib/data/services/` & `lib/app.dart`)

#### Constants & Service Interface (`reminder_notification_service.dart`)
```dart
/// Notification action identifier for marking a habit done directly from a
/// delivered reminder notification without opening the app.
const String kNotificationActionMarkDone = 'mark_done';

/// Notification action identifier for skipping a scheduled habit for today
/// directly from a delivered reminder notification without opening the app.
const String kNotificationActionSkipToday = 'skip_today';
```
- Update `ReminderNotificationService.initialize` with backward-compatible optional callback:
  ```dart
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
  });
  ```
- Update `UnsupportedReminderNotificationService.initialize`, `FakeReminderNotificationService.initialize`, `FakeReminderNotificationService.simulateNotificationAction` (routing `kNotificationActionSkipToday` to `_onSkipHabitToday?.call(habitId)`), and test doubles implementing `ReminderNotificationService` (e.g., `_ConcurrentTimezoneReminderService` in `test/data/services/reminder_notification_service_test.dart`).

#### Platform Action Definitions (`flutter_local_notification_service.dart`)
- **iOS (`buildHabitReminderInitializationSettings`):** Inside `DarwinNotificationCategory(kHabitReminderCategoryId, actions: [...])`:
  1. `DarwinNotificationAction.plain(kNotificationActionMarkDone, 'Mark done')`
  2. `DarwinNotificationAction.plain(kNotificationActionSkipToday, 'Skip')`
- **Android (`buildHabitReminderNotificationDetails`):** Inside `AndroidNotificationDetails(..., actions: [...])`:
  1. `AndroidNotificationAction(kNotificationActionMarkDone, 'Mark done', showsUserInterface: false, cancelNotification: true)`
  2. `AndroidNotificationAction(kNotificationActionSkipToday, 'Skip', showsUserInterface: false, cancelNotification: true)`

#### Unified Action Handler & Background Isolate Queue (`flutter_local_notification_service.dart`)
1. **New Generalized Helper (`applyHabitNotificationAction`):**
   ```dart
   /// Applies a supported interactive notification action
   /// ([kNotificationActionMarkDone] or [kNotificationActionSkipToday]) for
   /// today against [repository].
   ///
   /// Returns:
   /// - `Ok(true)` if an active habit was idempotently updated;
   /// - `Ok(false)` if [responseType], [actionId], or [payload] is ignored,
   ///   storage is corrupted or unreadable, the habit is missing or archived,
   ///   or `skip_today` targets a habit not scheduled for today;
   /// - `Error(...)` if persisting the status transition failed.
   Future<Result<bool>> applyHabitNotificationAction({
     required String? payload,
     required String? actionId,
     required NotificationResponseType responseType,
     required HabitRepository repository,
     DateTime Function()? clock,
     void Function(String habitId)? onActionApplied,
   });
   ```
   - `kNotificationActionMarkDone` → `repository.setHabitDayStatus(habitId: payload, date: today, status: HabitTodayStatus.completed)` (atomically marks done and clears any skip for `today`).
   - `kNotificationActionSkipToday` → checks `habit.schedule.isScheduledOn(today)` first (returning `Ok(false)` if unscheduled today), then calls `repository.setHabitDayStatus(habitId: payload, date: today, status: HabitTodayStatus.skipped)` (atomically marks skipped and clears any completion for `today`).
2. **Backward-Compatible Wrapper (`completeHabitFromNotificationAction`):**
   - Preserves its exact existing signature and `actionId == kNotificationActionMarkDone` guard, delegating internally to `applyHabitNotificationAction` so all existing M3–M5 tests remain 100% unbroken.
3. **Background Queue & Entrypoint (`enqueueBackgroundNotificationAction` & `handleBackgroundNotificationResponse`):**
   - Accept BOTH `kNotificationActionMarkDone` and `kNotificationActionSkipToday`!
   - Chain all turns through `_backgroundActionQueueTail` with a fresh `LocalHabitRepository` created and disposed per turn so rapid taps on `"Mark done"` and `"Skip today"` across multiple notifications never race on `dh_v1_completions_YYYY_MM` or `dh_v1_skips`.
   - On success, signal the active foreground isolate via `notifyForegroundHabitCompleted(payload)` (reusing `kNotificationActionSyncPortName` and `String habitId` wire format so `NotificationActionBridge` triggers coalesced `_habitRepository.reload()` in `app.dart`, picking up both completion and skip mutations immediately).
4. **Foreground Dispatch (`FlutterLocalNotificationService._handleNotificationResponse` & `app.dart`):**
   - `FlutterLocalNotificationService._handleNotificationResponse` routes `kNotificationActionMarkDone` → `_dispatchMarkHabitDone(payload)` and `kNotificationActionSkipToday` → `_dispatchSkipHabitToday(payload)`.
   - `app.dart` passes `onSkipHabitToday: _handleNotificationSkipToday` to `_reminderService.initialize(...)` and unifies `_performNotificationMarkDone` + `_performNotificationSkipToday` into `_performNotificationAction(String habitId, HabitTodayStatus targetStatus)`:
     1. Rejects when `!mounted`, invalid ID, or `StorageHealthCorrupted`.
     2. Reloads coalesced storage first (`_reloadRepositoryCoalesced()` if ready, else `load()`) so out-of-band background isolate writes are never clobbered.
     3. Verifies `StorageHealthReady`, active non-archived habit, and (for `skipped`) `habit.schedule.isScheduledOn(today)`.
     4. Calls `_habitRepository.setHabitDayStatus(habitId: habitId, date: today, status: targetStatus)`.
     5. Calls `_todayViewModel.refreshDate()` and `_historyViewModel.refreshDate()`.

### 6.6 ViewModel & UI Widget Contracts

#### 6.6.1 `TodayHabitItem` & `TodayViewModel` (`apps/mobile/lib/ui/today/view_models/today_view_model.dart`)
```dart
/// Immutable UI presentation model for a single habit row on Today (`/`).
final class const TodayHabitItem({
  /// Underlying habit entity.
  required final Habit habit,

  /// Mutually exclusive status for [habit] on today's local calendar date.
  required final HabitTodayStatus todayStatus,

  /// Whether [habit] is scheduled for today's ISO weekday.
  required final bool isScheduledToday,

  /// Deterministic streak and 7-day status summary ending today.
  required final HabitStreakSummary streakSummary,
}) {
  /// Creates a [TodayHabitItem].
  this;

  /// Whether [habit] is marked completed on today's local calendar date.
  bool get isCompletedToday => todayStatus == HabitTodayStatus.completed;

  /// Whether [habit] is explicitly skipped on today's local calendar date.
  bool get isSkippedToday => todayStatus == HabitTodayStatus.skipped;
}
```
- **`TodayViewModel._toItem`:** Reads `final HabitTodayStatus status = snapshot.statusOn(habit.id, _today);` and passes `isSkippedToday: status == HabitTodayStatus.skipped` to `StreakCalculator.summarizeHabit(...)`.
- **`TodayViewModel` Methods:**
  - `Future<Result<bool>> toggleHabitToday(String habitId)`: unchanged return type; calling `toggleCompletion` atomically marks Done (clearing skip) or unchecks Done (to `pending`).
  - `Future<Result<HabitTodayStatus>> toggleSkipToday(String habitId)`: reads `snapshot.statusOn(habitId, _today)`; if `HabitTodayStatus.skipped`, calls `setHabitDayStatus(habitId: habitId, date: _today, status: HabitTodayStatus.pending)`; otherwise calls `setHabitDayStatus(habitId: habitId, date: _today, status: HabitTodayStatus.skipped)`.
  - `Future<Result<HabitTodayStatus>> restoreHabitStatusOnDate({required String habitId, required LocalDate date, required HabitTodayStatus previousStatus})`: atomic Undo helper. If `previousStatus == HabitTodayStatus.skipped && date != LocalDate.today(_clock)` (local midnight passed before Undo was tapped), maps target status cleanly to `HabitTodayStatus.pending` so Undo clears any accidental completion on yesterday without failing with `VALIDATION_SKIP_DATE_NOT_TODAY`.
  - Keeps existing `setHabitToday` / `setHabitOnDate` intact for backward compatibility.

#### 6.6.2 `HistoryViewModel` & `HabitDetailViewModel`
- **`HabitDetailViewModel.streakSummary`:** Passes `isSkippedToday: snapshot.isSkippedOn(target.id, _today)` to `StreakCalculator.summarizeHabit(...)`.
- **Both `HistoryViewModel` and `HabitDetailViewModel`:** Add `restoreHabitStatusOnDate({required String habitId, required LocalDate date, required HabitTodayStatus previousStatus})` (or on `HabitDetailViewModel`: `restoreDateStatus({required LocalDate date, required HabitTodayStatus previousStatus})`) using the identical midnight-safe Undo rule so History and Habit Detail can restore a previously-skipped `today` back to `skipped` (visually `missed`) on Undo without ever surfacing `"Skipped"` copy.

#### 6.6.3 `HabitSkipToggle` (`apps/mobile/lib/ui/shared/habit_skip_toggle.dart`)
```dart
/// Accessible `48x48dp` circular habit skip-for-today toggle button paired
/// beside [HabitCheckInToggle] on scheduled Today habit cards.
///
/// Wraps [InkWell] inside `Semantics(container: true, button: true, toggled: ...)`
/// with [ExcludeSemantics] strictly inside `InkWell.child` and honors
/// [MediaQuery.disableAnimationsOf].
final class const HabitSkipToggle({
  /// Whether the habit is currently skipped for today.
  required final bool isSkipped,

  /// Explicit screen-reader label (e.g., `"Skip 'Morning walk' for today"` or
  /// `"Undo skip for 'Morning walk' today"`).
  required final String semanticLabel,

  /// Callback invoked on tap; pass `null` to render disabled.
  required final VoidCallback? onTap,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitSkipToggle].
  this;
}
```
- **Visual Tokens (Locked 1-to-1 with `ux.md`):**
  - Hit target: `48x48dp` circular `InkWell`; inner visual circle: `28x28dp`.
  - Glyph: `Icons.close_rounded` (`17dp`), paired symmetrically with always-visible `Icons.check_rounded` (`17dp`) in `HabitCheckInToggle` (resting `onSurfaceVariant` on `surfaceContainerLowest` + `1.5px scheme.outline`, active `onPrimary`/`primary` vs `onSecondary`/`secondary`).
  - Unselected (`!isSkipped`): `scheme.surfaceContainerLowest` fill, `1.5px` `scheme.outline` border, `scheme.onSurfaceVariant` glyph.
  - Selected (`isSkipped`): `scheme.secondary` fill, `1.5px` `scheme.secondary` border, `scheme.onSecondary` glyph (Nordic Calm verified AA contrast: `7.12:1` Light, `9.31:1` Dark; `>= 6.19:1` against card surface).
  - Disabled (`onTap == null`): `scheme.surfaceContainerHighest` fill, `scheme.onSurface.withValues(alpha: 0.38)` border/glyph.
- **Today Card Integration (`today_screen.dart`):**
  - Rendered **only** on scheduled Today cards (`item.isScheduledToday == true`), never on `"Not scheduled today"` unscheduled cards.
  - Skipped card treatment: stays in place; `HabitIconBadge(..., muted: item.isSkippedToday)`; title in `scheme.onSurfaceVariant`; explicit `AppStatusBadge(label: 'Skipped', icon: Icons.skip_next_rounded, tone: AppStatusTone.neutral)` in metadata `Wrap`; `HabitMiniSevenDayDots` 7th dot automatically renders `HabitDayState.missed`.
  - Narrow reflow: when `item.isScheduledToday && viewportWidth < 380 && scaledFont >= 22`, render `[HabitSkipToggle] [HabitCheckInToggle]` in a right-aligned footer row beneath a `1px scheme.outlineVariant` divider (matching reorder move controls).
  - SnackBar Copy (`persist: false`, `4s`, `"Undo"`):
    - `pending/completed -> skipped`: `"Skipped '<title>' for today"`
    - `skipped -> pending`: `"Cleared skip for '<title>'"`
    - `pending/skipped -> completed`: `"Marked '<title>' done"`
    - `completed -> pending`: `"Unchecked '<title>'"`

#### 6.6.4 Calendar Widgets (`apps/mobile/lib/ui/shared/habit_calendar_widgets.dart`)
Add backward-compatible optional parameter to both `HabitSevenDayStripCard` and `HabitMonthCalendarCard`:
```dart
/// Active habit IDs explicitly skipped on [today] (treated immediately as
/// missed in single-habit and aggregate calendar visuals).
final Set<String> skippedTodayHabitIds = const <String>{};
```
- **Single-Habit Mode (`habit != null`):**
  - Passes `isSkippedToday: skippedTodayHabitIds.contains(habit!.id)` into `StreakCalculator.classifyDay(...)`.
  - `_visualForHabitState` renders `HabitDayState.missed` with `scheme.errorContainer` fill, `scheme.onErrorContainer` foreground, `1px scheme.error` border, `_CellGlyphKind.dash`, and `semanticStatus: isToday ? 'today, missed' : 'missed'` (zero `"Skipped"` terminology).
- **Aggregate `"All habits"` Mode (`habit == null`):**
  - Inside `_visualForAggregate(..., required Set<String> skippedTodayHabitIds)`:
    - When `isToday` AND `summary.completedScheduledCount == 0` AND `summary.bonusCompletedCount == 0` AND `!summary.isRestDay`:
      - Compute whether **every** active habit scheduled on `today` is in `skippedTodayHabitIds`:
        ```dart
        final bool allScheduledSkippedToday = activeHabits
            .where((Habit h) => !h.isArchived && h.schedule.isScheduledOn(date))
            .every((Habit h) => skippedTodayHabitIds.contains(h.id));
        ```
      - If `allScheduledSkippedToday` is `true` → render `missed` visual (`scheme.errorContainer`, `scheme.onErrorContainer`, `1px scheme.error` border, `_CellGlyphKind.dash`, `semanticStatus: 'today, 0 of ${summary.scheduledCount} completed, missed'`).
      - Else (at least 1 scheduled habit is still pending) → keep existing `pending` visual (`scheme.primaryContainer`, `_CellGlyphKind.ring`, `semanticStatus: 'today, 0 of ${summary.scheduledCount} completed'`).
    - When `summary.completedScheduledCount > 0 || summary.bonusCompletedCount > 0` → keeps existing `partial` / `all done` visuals unchanged.
- **Callers:** `HistoryScreen` and `HabitDetailScreen` pass `skippedTodayHabitIds: viewModel.snapshot.skippedHabitIdsOn(viewModel.today)` to both `HabitSevenDayStripCard` and `HabitMonthCalendarCard`.

---

## 7. Required Verification & Test Matrix Plan

Automated tests cover all five verification layers below and pass `dart format --output=none --set-exit-if-changed .`, `flutter analyze --fatal-warnings`, `flutter test`, and `flutter build web --no-pub`:

| Test Suite / Path | Required Assertions & Coverage |
| :--- | :--- |
| **1. `StreakCalculator` & Domain Purity** (`test/domain/logic/streak_calculator_test.dart`, `test/domain/models/habit_today_status_test.dart`) | - `classifyDay` returns `HabitDayState.missed` for `today` when scheduled + `isSkippedToday: true` + not completed; returns `completed` if completed even if `isSkippedToday: true`; ignores `isSkippedToday` for past/future/unscheduled dates.<br>- `computeCurrentStreak` immediately returns `0` when `isSkippedToday: true` on a scheduled habit with an active streak from yesterday; restores prior streak when `isSkippedToday: false`; advances by `+1` when completed; preserves `bestStreak` unchanged; handles midnight rollover seamlessly (`0 -> 0`).<br>- `summarizeHabit` propagates `isSkippedToday` to both `currentStreak` and `last7Days.last`.<br>- `DailyProgressSummary` (`summarizeDay`) remains strictly `completedScheduledCount / scheduledCount` (unaffected by skips). |
| **2. `dh_v1_skips` Persistence, Rollover, Scrubbing & Corruption Hardening** (`test/data/repositories/local_habit_repository_test.dart`, `test/security/security_hardening_test.dart`) | - Zero-loss upgrade: missing `dh_v1_skips` loads as `skippedDate == null`, `skippedHabitIds == {}` without writing disk.<br>- Mutual exclusivity: `pending -> skipped -> completed -> skipped -> pending` via `setHabitDayStatus` and `setCompletion` guarantees ID never persists in both `dh_v1_skips` and `dh_v1_completions_YYYY_MM`.<br>- Empty set deletes `dh_v1_skips`; `200` skipped IDs stay well below `512 KiB`.<br>- Date rollover & backward clock skew: stale `date != today` yields empty `skippedHabitIdsOn(today)` with zero disk write on read; next skip on new `today` replaces stale IDs.<br>- Validation errors: skipping past/future date returns `VALIDATION_SKIP_DATE_NOT_TODAY`; skipping unscheduled habit returns `HABIT_UNSCHEDULED_SKIP_DISALLOWED`; skipping archived habit returns `HABIT_ARCHIVED_COMPLETION_DISALLOWED`.<br>- Scrubbing: `archiveHabit`, `deleteHabit`, and `updateHabit` (making habit unscheduled today) remove the habit ID from `dh_v1_skips`.<br>- Corruption isolation: malformed JSON, oversized entry (`> 512 KiB`), `schemaVersion != 1`, prototype keys (`__proto__`, `constructor`), invalid date (`2026-02-30`), empty/duplicate/invalid `habitIds` in `dh_v1_skips` transition to `StorageHealthCorrupted(['dh_v1_skips'])` without wiping bytes; confirmed `resetCorruptedStorage()` quarantines `dh_v1_skips` while keeping intact `dh_v1_habits` and completions. |
| **3. Notification Actions (`Mark done` & `Skip`, Foreground & Background Isolate)** (`test/data/services/reminder_notification_service_test.dart`) | - `buildHabitReminderInitializationSettings()` registers `kNotificationActionMarkDone` (`'Mark done'`) and `kNotificationActionSkipToday` (`'Skip'`) on `kHabitReminderCategoryId`.<br>- `buildHabitReminderNotificationDetails()` registers both Android actions with `showsUserInterface: false, cancelNotification: true`.<br>- `applyHabitNotificationAction` & `enqueueBackgroundNotificationAction`: `skip_today` skips scheduled active habit idempotently, clears existing completion for today, ignores unscheduled/archived/missing/corrupted habits (`Ok(false)`), and serializes rapid concurrent `mark_done` + `skip_today` taps without lost updates.<br>- `mark_done` clears any existing skip for today.<br>- `completeHabitFromNotificationAction` preserves 100% backward compatibility.<br>- `app.dart` foreground `onSkipHabitToday` reloads out-of-band storage before mutating and updates Today/History reactively; background isolate bridge signal triggers foreground reload showing new skip state immediately. |
| **4. Today, History & Habit Detail End-to-End Flows** (`test/ui/habit_skip_today_flows_test.dart`, `test/ui/qa_adversarial_flows_test.dart`) | - Today scheduled cards show `HabitSkipToggle` beside `HabitCheckInToggle`; unscheduled cards do NOT show `HabitSkipToggle`.<br>- Skipping shows muted `HabitIconBadge`, `onSurfaceVariant` title, `'Skipped'` badge, missed 7th dot, drops streak pill, keeps `DailyProgressCard` unchanged, and emits `"Skipped '<title>' for today"` + `"Undo"`.<br>- All 4 Undo transitions (`pending -> skipped`, `completed -> skipped`, `skipped -> pending`, `skipped -> completed`) restore the exact prior state, including midnight-rollover Undo safety.<br>- History single-habit & Habit Detail show skipped today as `missed` (`errorContainer`/`dash`, `'today, missed'`, `currentStreak: 0`, zero `'Skipped'` text); tapping today marks Done and Undo restores `missed` (`skipped`).<br>- History aggregate `"All habits"` calendar shows `today` as `pending` (`ring`) when only some scheduled habits are skipped, and transitions to `missed` (`dash`) when ALL scheduled habits today are skipped with `0` completions. |
| **5. Accessibility, Semantics & Responsive Matrix** (`test/ui/accessibility_and_layout_hardening_test.dart`, `test/ui/screens_matrix_test.dart`) | - `HabitSkipToggle` meets `>= 48x48dp` hit target, exposes `Semantics(container: true, button: true, toggled: isSkipped, label: ...)`, honors `disableAnimations`, and passes WCAG AA contrast (`>= 4.5:1` icon on selected `secondary`, `>= 3.0:1` non-text borders).<br>- Narrow `320px` + `200%` text scale triggers Today action-bar footer reflow with zero `RenderFlex` overflows across `320px`–`1280px` × `1.0x`/`2.0x` × Light/Dark. |

---

## 8. Amendment Log

| Date | Summary of Change |
| :--- | :--- |
| `2026-12-06` | Initial `habit-skip-today` contract aligned with `ux.md` (`HabitTodayStatus`, `dh_v1_skips` schemaVersion 1, atomic `setHabitDayStatus`, `StreakCalculator` skip-as-missed + aggregate calendar parity, `kNotificationActionSkipToday` `'Skip'` foreground/background actions, `HabitSkipToggle`, and full verification test matrix). |
| `2026-12-06` | Shortened interactive notification action label from `'Skip today'` to `'Skip'` (keeping internal ID `kNotificationActionSkipToday = 'skip_today'`). |
| `2026-12-06` | Switched `HabitSkipToggle` icon to `Icons.close_rounded` (`17dp`) and kept `Icons.check_rounded` (`17dp`) always visible inside `HabitCheckInToggle` so both toggles use consistent icon visibility and background-fill state signaling. |
| `2026-12-07` | Removed redundant `"Skipped"` `AppStatusBadge` chip from Today habit cards since the filled `HabitSkipToggle` (`Icons.close_rounded`), muted `HabitIconBadge`, muted title, and missed 7th dot already convey skipped status cleanly. |
