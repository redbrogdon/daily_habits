# UX Specification: Habit Skip Today

- **Feature Slug:** `habit-skip-today`
- **Status:** `Implemented (Merged to main)`
- **Target Clients:** `apps/mobile/` (`Flutter` — iOS & Android primary; macOS & Web for local testing)
- **Companion Contract:** [`contract.md`](./contract.md)
- **Locked Design System:** [`docs/design-system.md`](../../design-system.md) (`Nordic Calm` theme & `lib/ui/core/ui/` catalog)
- **Baseline Specs:** [`docs/specs/daily-habits-mvp/ux.md`](../daily-habits-mvp/ux.md), [`docs/specs/habit-icons-colors/ux.md`](../habit-icons-colors/ux.md)

---

## 1. Problem Statement & User Stories

### Primary User Goal
Let Daily Habits users explicitly confirm when they are **not** going to complete a scheduled habit today (`"Skipped"` status), via either a one-tap inline Skip control on Today or a `"Skip"` background action button on reminder notifications. Skipping gives honest visual closure on Today (staying in place with calm muted styling and a `"Skipped"` badge) while immediately treating today as `missed` across streaks, 7-day dots, History, and Habit Detail—without adding calendar clutter or distorting daily completion percentages.

### User Stories & Acceptance Criteria

- **US-1 (One-Tap Inline Skip & Reversible Transitions on Today):** As a user reviewing my scheduled habits on `/`, I want to tap an inline Skip button beside the checkmark to mark a habit skipped for today—and easily undo or change my mind at any time today.
  - *Given* an active scheduled habit is `pending` on `/`, *When* the user taps its `48x48dp` `HabitSkipToggle`, *Then* its status transitions to `skipped`, the Skip toggle fills with `scheme.secondary` (`onSecondary` icon), the card renders muted in place with an explicit `"Skipped"` badge, and an auto-dismissing `SnackBar` (`persist: false`, `4s`) shows `"Skipped '<title>' for today"` with an `"Undo"` action that restores `pending`.
  - *Given* a scheduled habit is `skipped` on `/`, *When* the user taps `HabitSkipToggle` again, *Then* its status returns to `pending`, muted styling and the `"Skipped"` badge disappear, and the `SnackBar` shows `"Cleared skip for '<title>'"` with `"Undo"` restoring `skipped`.
  - *Given* a scheduled habit is `skipped` on `/`, *When* the user taps `HabitCheckInToggle`, *Then* its status transitions directly to `completed` (skip clears atomically), `DailyProgressCard` updates, and the `SnackBar` shows `"Marked '<title>' done"` with `"Undo"` restoring `skipped`.
  - *Given* a scheduled habit is `completed` on `/`, *When* the user taps `HabitSkipToggle`, *Then* its status transitions directly to `skipped` (completion clears atomically), `DailyProgressCard` updates, and the `SnackBar` shows `"Skipped '<title>' for today"` with `"Undo"` restoring `completed`.
  - *Given* a scheduled habit is `completed` on `/`, *When* the user taps `HabitCheckInToggle`, *Then* its status transitions to `pending` and the `SnackBar` shows `"Unchecked '<title>'"` with `"Undo"` restoring `completed`.
  - *Given* an `"Undo"` `SnackBar` for a skipped transition is still visible as local midnight passes (`targetDate != LocalDate.today()`), *When* the user taps `"Undo"`, *Then* `restoreHabitStatusOnDate` degrades cleanly to `HabitTodayStatus.pending` for yesterday without throwing a skip-date validation error.

- **US-2 (Calm In-Place Visual Hierarchy, Unchanged Daily Progress & Unscheduled Guard):** As a user scanning Today, I want skipped habits to stay in their familiar position with calm muted styling, my daily progress bar to remain strictly honest about completed habits, and rest-day habits to stay uncluttered.
  - *Given* a scheduled habit is marked `skipped` on `/`, *When* Today renders, *Then* the card stays in its exact `sortOrder` position, renders `HabitIconBadge(muted: true)` (neutral AA surface, zero `Opacity` widgets), renders the habit title in `scheme.onSurfaceVariant`, displays `AppStatusBadge(label: 'Skipped', icon: Icons.skip_next_rounded, tone: AppStatusTone.neutral)` in the metadata `Wrap`, and keeps `HabitCheckInToggle` on uniform theme `scheme.primary` / `scheme.onPrimary` when completed.
  - *Given* 1 of 3 scheduled habits is completed and 1 is skipped on `/`, *When* `_DailyProgressCard` renders, *Then* it displays strictly `"1 of 3 done"`, `"33%"`, and a `33%` progress bar—with **no** `"1 skipped"` badge or modified denominator.
  - *Given* an active habit is not scheduled for today and appears inside the expanded `"Not scheduled today"` section on `/`, *When* that card renders, *Then* it displays only `HabitCheckInToggle` for optional bonus check-ins and does **not** render `HabitSkipToggle`.

- **US-3 (Immediate Streak, 7-Day Dot & History/Detail Parity):** As a user who wants honest consistency stats without inventing a third history concept, I want skipping a habit today to immediately count as `missed` in streaks, 7-day dots, History, and Habit Detail.
  - *Given* a scheduled habit had a 10-day streak through yesterday (`pending` today -> `currentStreak == 10`), *When* the user marks it `skipped` today, *Then* today-pending grace drops immediately: `currentStreak` becomes `0` (so the `> 6` day `_StreakPill` hides on Today), `bestStreak` remains preserved (`10`), and today's 7th dot in `HabitMiniSevenDayDots` immediately turns `missed` (`errorContainer` fill + `error` border). If the user later un-skips it today, `currentStreak` cleanly restores to `10` (or `11` if marked Done).
  - *Given* a habit is `skipped` today, *When* the user opens `/history` (single-habit filter) or `/habits/:habitId`, *Then* today's cell in both the 7-day strip and monthly calendar renders identically to `missed` (`-` dash on `errorContainer` / `error`, semantic status `'today, missed'`), and the word `"Skipped"` **never** appears on History or Habit Detail.
  - *Given* the user views `/history` with `"All habits"` selected and all scheduled habits today are `skipped` (with `0` completed and `0` bonus completions), *When* today's aggregate calendar cell renders, *Then* it renders as `missed` (`-` dash on `errorContainer` / `error`, semantic status `'today, 0 of N completed, missed'`). If at least one scheduled habit today is still `pending` (and `0` completed), today's aggregate cell remains `pending` (`ring` on `primaryContainer`).
  - *Given* a habit is `skipped` today and the user taps today's cell on `/habits/:habitId` or today's check-in toggle in `/history` Day Summary, *When* the tap completes, *Then* today is marked `completed` (skip clears atomically), the `SnackBar` shows `"Marked '<title>' done for today"` (no mention of `"Skipped"`), and tapping `"Undo"` restores `skipped` so today's calendar cell returns to `missed`.

- **US-4 (Interactive `"Skip"` Reminder Notification Action):** As a mobile user receiving a daily reminder on Android or iOS, I want a `"Skip"` action button right beside `"Mark done"` so I can dismiss and skip today's habit without opening the app.
  - *Given* a habit reminder notification is delivered on Android or iOS, *When* the notification action bar expands, *Then* two non-UI actions appear in order: `"Mark done"` (`kNotificationActionMarkDone`) and `"Skip"` (`kNotificationActionSkipToday`).
  - *Given* the user taps `"Skip"` on a reminder notification for an active habit scheduled today, *When* the background or foreground handler executes, *Then* the notification dismisses cleanly without opening the app, the habit is idempotently marked `skipped` for `LocalDate.today()` (atomically clearing any completion for today if already done), and an open or resumed app reflects the skipped state immediately without flashing loading skeletons.
  - *Given* the user taps `"Skip"` on a stale notification for a habit that is no longer scheduled today, archived, deleted, or when local storage is corrupted, *When* the handler executes, *Then* it safely no-ops (`Ok(false)`) without corrupting storage or crashing.

- **US-5 (Lifecycle Hygiene, Midnight Expiry & Seamless Upgrade):** As an existing user upgrading Daily Habits, I want today's skip flags to stay accurate across schedule edits, archiving, deletion, and midnight rollovers without breaking my saved habits.
  - *Given* a habit is skipped today, *When* the user edits its schedule so it is no longer scheduled today, or archives/deletes it, *Then* today's skip record for that habit is automatically scrubbed.
  - *Given* a habit was skipped yesterday, *When* the calendar rolls past local midnight (on app launch or `AppLifecycleState.resumed`), *Then* yesterday's skip auto-expires and today starts fresh as `pending` (while yesterday remains `missed` in History/Detail because no completion was logged).
  - *Given* an existing device upgrades from M1–M5 with no `dh_v1_skips` storage key, *When* the app opens, *Then* all habits load normally with zero migration dialogs; if `dh_v1_skips` is corrupted, the app enters the existing non-destructive `STORAGE_CORRUPTED` recovery view.

- **US-6 (Accessible, Color-Blind-Safe & Narrow `200%`-Scale Ergonomics):** As a user with low vision, color vision deficiency, or using a screen reader / keyboard on a compact `320px` screen at `200%` text scale, I want both Skip and Checkmark buttons to remain easy to reach, visually distinct without color alone, and completely free of text clipping or layout overflow.
  - *Given* the Today screen renders at `320px` width and `200%` text scaling (`viewportWidth < 380 && scaledFont >= 22`), *When* a scheduled habit card builds, *Then* the `[HabitSkipToggle] [HabitCheckInToggle]` action pair moves cleanly into a right-aligned footer row beneath a `1px` `scheme.outlineVariant` divider so the habit title, 7-day dots, and `"Skipped"` badge retain full card width with zero `RenderFlex` overflow while preserving `>= 48x48dp` hit targets and deterministic keyboard Tab order.

---

## 2. Information Architecture & Routing

This feature introduces **zero new routes**. All UI interactions integrate directly into existing `go_router` screens and the existing OS notification action bridge:

| Screen / Surface | Route Constant / Entrypoint | Auth Guard | Skip-Today UX Role | Back / Exit Behavior |
| :--- | :--- | :--- | :--- | :--- |
| **Today Checklist** | `Routes.home` = `/` | None (Offline Local-Only) | Adds inline `HabitSkipToggle` beside `HabitCheckInToggle` on scheduled cards; renders muted card styling + `"Skipped"` `AppStatusBadge` + `missed` 7th dot when skipped; keeps `_DailyProgressCard` unchanged; omits Skip on unscheduled cards. | Unchanged (root tab). |
| **History & Streaks** | `Routes.history` = `/history` | None (Offline Local-Only) | Passes `skippedTodayHabitIds` to `HabitSevenDayStripCard` and `HabitMonthCalendarCard` so skipped-today renders identically to `missed` (single-habit and all-skipped aggregate); tapping today's Day Summary toggle marks Done and clears skip; Undo restores prior status. **Never** displays `"Skipped"`. | Unchanged. |
| **Habit Detail** | `Routes.habitDetailPattern` = `/habits/:habitId` | None (Offline Local-Only) | Passes `skippedTodayHabitIds` to 7-day strip and monthly calendar; `currentStreak` drops immediately to `0` while `bestStreak` stays intact; tapping today's cell marks Done and clears skip; Undo restores prior status. **Never** displays `"Skipped"`. | Unchanged. |
| **Manage Habits** | `Routes.manage` = `/manage?filter=active\|archived` | None (Offline Local-Only) | `currentStreak` badge reflects immediate `0d` drop when skipped today; archiving/deleting scrubs today's skip cleanly. | Unchanged. |
| **Edit Habit** | `Routes.habitEditPattern` = `/habits/:habitId/edit` | None (Offline Local-Only) | Editing schedule so habit is no longer scheduled today automatically scrubs today's skip record on save. | Unchanged. |
| **OS Reminder Notification** | `kHabitReminderCategoryId` (`'daily_habits_reminder'`) | OS Notification Action (iOS & Android) | Adds `"Skip"` (`kNotificationActionSkipToday = 'skip_today'`) beside `"Mark done"` (`'mark_done'`); executes silently in background (`showsUserInterface: false, cancelNotification: true`). Tapping notification body still opens `/habits/:habitId`. | Dismisses notification without launching app UI. |

### Today Habit Status State Machine (`HabitTodayStatus`)

`HabitTodayStatus` (`pending`, `completed`, `skipped`) makes `completed && skipped` unrepresentable at compile time:

```mermaid
stateDiagram-v2
    [*] --> pending: "Scheduled today (new day / midnight rollover)"
    pending --> completed: "Tap Checkmark / Notification 'Mark done'"
    pending --> skipped: "Tap Skip / Notification 'Skip'"
    skipped --> pending: "Tap Skip again (Undo restores skipped)"
    skipped --> completed: "Tap Checkmark / History or Detail tap / 'Mark done'"
    completed --> pending: "Tap Checkmark (Undo restores completed)"
    completed --> skipped: "Tap Skip / Notification 'Skip' (Undo restores completed)"
    skipped --> pending: "Local midnight passes (auto-expires; yesterday stays missed)"
```

---

## 3. Shared Component Blueprints, Screen Updates & Error Mapping

### 3.1 New Shared Widget: `HabitSkipToggle` (`apps/mobile/lib/ui/shared/habit_skip_toggle.dart`)

Sibling to `HabitCheckInToggle` (`apps/mobile/lib/ui/shared/habit_checkin_toggle.dart`), designed for calm visual parity and zero ambiguity beside the checkmark:

- **API Props:**
  - `required final bool isSkipped`
  - `required final String semanticLabel` (e.g., `"Skip 'Morning walk' for today"` when `false`; `"Undo skip for 'Morning walk' today"` when `true`)
  - `required final VoidCallback? onTap` (`null` disables)
- **Geometry & Hit Target:**
  - Strict **`48x48dp`** circular hit target (`SizedBox(width: 48, height: 48)` inside `Material(shape: CircleBorder())` + `InkWell(customBorder: CircleBorder())`).
  - Centered **`28x28dp`** `AnimatedContainer` visual circle (matches `HabitCheckInToggle`'s `28x28dp` circle rhythm so the trailing pair aligns symmetrically).
- **Glyph & Visual States (Non-Color Differentiated):**
  - Icon glyph: **`Icons.close_rounded`** (`17dp`), always rendered inside the circle so users recognize the Skip action at rest; paired symmetrically with `HabitCheckInToggle`, which also keeps its **`Icons.check_rounded`** (`17dp`) glyph visible at all times (resting `onSurfaceVariant` on `surfaceContainerLowest`, completed `onPrimary` on `primary`).
  - **Unselected (`isSkipped == false`, enabled):**
    - Fill: `scheme.surfaceContainerLowest`
    - Border: `1.5px` `scheme.outline` (WCAG 1.4.11 `>= 3:1`)
    - Icon: `Icons.skip_next_rounded` (`16dp`) in `scheme.onSurfaceVariant`
  - **Selected (`isSkipped == true`, enabled):**
    - Fill: `scheme.secondary` (`#435B6B` Light / `#B4CCD9` Dark)
    - Border: `1.5px` `scheme.secondary`
    - Icon: `Icons.skip_next_rounded` (`16dp`) in `scheme.onSecondary` (`#FFFFFF` Light / `#132632` Dark — `>= 6.6:1` Light / `>= 9.4:1` Dark contrast, clearly distinct from `HabitCheckInToggle`'s `scheme.primary` pine fill and unmistakable in solid-vs-outlined contrast).
  - **Disabled (`onTap == null`):**
    - Fill: `scheme.surfaceContainerHighest`
    - Border & Icon: `scheme.onSurface.withValues(alpha: 0.38)`
- **Tooltip, Motion & Semantics:**
  - `Tooltip(message: isSkipped ? 'Undo skip' : 'Skip today')` for desktop/web hover and mobile long-press discovery.
  - `AnimatedContainer` transitions use `MediaQuery.disableAnimationsOf(context) ? Duration.zero : tokens.motionFast` (`160ms`, `tokens.motionCurve`).
  - Accessibility tree pattern: `Semantics(container: true, button: true, toggled: isSkipped, enabled: enabled, label: semanticLabel)` wraps `Material` -> `InkWell`, with `ExcludeSemantics` strictly inside `InkWell.child` so `SemanticsAction.tap` and keyboard focus remain intact.

> **Consistent `HabitCheckInToggle` Rule:** `HabitCheckInToggle` keeps `Icons.check_rounded` (`17dp`) visible in both unchecked (`onSurfaceVariant` on `surfaceContainerLowest` + `1.5px` `scheme.outline`) and checked (`scheme.onPrimary` on uniform `scheme.primary`) states so icon visibility and background-fill semantics are 100% consistent with `HabitSkipToggle`.

---

### 3.2 Screen Blueprint: Today Checklist (`/`)

#### `_DailyProgressCard` — Strictly Unchanged
- Continues displaying `"<completedScheduledCount> of <scheduledCount> done"`, percentage `AppStatusBadge`, optional `"+<bonusCompletedCount> bonus"` badge, `LinearProgressIndicator` (`scheme.primary` / `scheme.primaryContainer`), and `"All scheduled habits complete for today."` at 100%.
- **Explicit Prohibition:** Do **not** add a `"N skipped"` badge or change the progress denominator. Skipping a scheduled habit leaves it uncompleted in `DailyProgressSummary`.

#### `_TodayHabitCard` (Post-M5 Layout + Inline Skip)
Current post-M5 card layout is preserved (notes hidden on Today, drag handles removed, `_StreakPill` shown only when `streak.currentStreak > 6`, AppBar `Icons.swap_vert` toggles inline `Move up` / `Move down` footer controls):

- **Scheduled Habit Card (`item.isScheduledToday == true`):**
  - **Standard Single-Row Layout** (`viewportWidth >= 380 || scaledFont < 22`):
    - `[Tappable Detail Area (Expanded)]` `[Trailing Action Pair: HabitSkipToggle + HabitCheckInToggle]`
    - Inside Tappable Detail Area (`InkWell` -> `/habits/:habitId`):
      - Leading `HabitIconBadge(icon: habit.icon, color: habit.color, size: badgeSize, muted: item.isSkippedToday)` (`40x40dp` medium; `32x32dp` small when `viewportWidth < 360 && scaledFont >= 24`).
      - `SizedBox(width: tokens.spacingUnit * 1.25)`.
      - `Expanded` Column:
        1. Habit title (`titleMedium`, max 2 lines ellipsis): `scheme.onSurfaceVariant` when `item.isCompletedToday || item.isSkippedToday`, `scheme.onSurface` when `pending`.
        2. `SizedBox(height: tokens.spacingUnit * 0.75)` + `HabitMiniSevenDayDots(days: streak.last7Days, accentTokens: colorTokens)`. When `item.isSkippedToday`, `streak.last7Days.last.state` is `HabitDayState.missed`, rendering today's 7th dot immediately in `scheme.errorContainer` + `scheme.error` border.
        3. Conditional Metadata `Wrap` (rendered when `item.isSkippedToday || streak.currentStreak > 6 || habit.reminder != null`):
           - First (when `item.isSkippedToday`): `AppStatusBadge(label: 'Skipped', icon: Icons.skip_next_rounded, tone: AppStatusTone.neutral)`
           - Second (when `streak.currentStreak > 6`): `_StreakPill(days: streak.currentStreak, completedToday: item.isCompletedToday)` *(automatically hidden when skipped because `currentStreak == 0`)*
           - Third (when `habit.reminder != null`): `_ReminderPill(formattedTime: ...)`
    - Trailing Action Pair (`Padding(right: tokens.spacingUnit * 0.5)`):
      - `Row(mainAxisSize: MainAxisSize.min)` containing:
        1. `HabitSkipToggle(isSkipped: item.isSkippedToday, semanticLabel: skipLabel, onTap: onToggleSkip)` (`48x48dp`)
        2. `HabitCheckInToggle(isCompleted: item.isCompletedToday, semanticLabel: toggleLabel, onTap: onToggle)` (`48x48dp`)
      - Zero extra horizontal spacer is needed between the two `48x48dp` circular hit targets because the centered `28dp` visual circles already have `20dp` of visual breathing room between their outer edges (`10dp` inset on each side) while keeping the full hit boxes flush and generous!
  - **Narrow + `200%` Text-Scale Reflow Layout** (`viewportWidth < 380 && scaledFont >= 22`):
    - Top tappable content row spans **full card width** (`borderRadius: BorderRadius.vertical(top: Radius.circular(tokens.radiusMd))`), giving the habit title, 7-day dots, and `"Skipped"` badge maximum breathing room.
    - Directly below a `1px` `scheme.outlineVariant` `Divider`, a right-aligned action footer row renders `[HabitSkipToggle]` + `SizedBox(width: 8)` + `[HabitCheckInToggle]` (`Padding(horizontal: tokens.spacingUnit, vertical: tokens.spacingUnit * 0.25)`), matching the exact visual rhythm of the `Move up` / `Move down` reorder footer.
    - When `showMoveButtons == true` simultaneously, `Move up` / `Move down` remain in their own bottom row below another hairline divider (or left-aligned in a `Wrap` with `MainAxisAlignment.spaceBetween`—separate hairline row keeps Tab order crystal-clear: Card content -> Skip -> Checkmark -> Move up -> Move down).
- **Unscheduled Habit Card (`item.isScheduledToday == false`, inside `"Not scheduled today"`):**
  - Renders **only** `HabitCheckInToggle` on the right (`onToggleSkip == null`, no `HabitSkipToggle` rendered) and keeps its existing schedule caption (`showScheduleCaption: true`).
- **Card Semantics (`cardLabel`):**
  - Status fragment: `item.isCompletedToday ? ', done' : (item.isSkippedToday ? ', skipped' : '')`.
  - Full label example when skipped: `'View details for Take vitamin D, skipped, reminder 8:00 AM, last 7 days: 4 of 7 scheduled completed, position 1 of 3'`.

---

### 3.3 Exact SnackBar Copy & Atomic Undo Matrix

All Today, History, and Habit Detail SnackBars use `showAppSnackBar` (`persist: false`, `duration: const Duration(seconds: 4)`), replacing any prior SnackBar cleanly:

| Screen | Action & Transition | SnackBar Message | Undo Restores (`restoreHabitStatusOnDate`) |
| :--- | :--- | :--- | :--- |
| **Today (`/`)** | Tap Skip (`pending -> skipped`) | `"Skipped '<title>' for today"` | `HabitTodayStatus.pending` |
| **Today (`/`)** | Tap Skip (`completed -> skipped`) | `"Skipped '<title>' for today"` | `HabitTodayStatus.completed` |
| **Today (`/`)** | Tap Skip (`skipped -> pending`) | `"Cleared skip for '<title>'"` | `HabitTodayStatus.skipped` *(degrades to `pending` if local midnight passed)* |
| **Today (`/`)** | Tap Checkmark (`skipped -> completed`) | `"Marked '<title>' done"` | `HabitTodayStatus.skipped` *(degrades to `pending` if local midnight passed)* |
| **Today (`/`)** | Tap Checkmark (`pending -> completed`) | `"Marked '<title>' done"` | `HabitTodayStatus.pending` |
| **Today (`/`)** | Tap Checkmark (`completed -> pending`) | `"Unchecked '<title>'"` | `HabitTodayStatus.completed` |
| **History (`/history`) & Detail (`/habits/:habitId`)** | Tap today cell/toggle (`skipped -> completed` or `pending -> completed`) | `"Marked '<title>' done for today"` | Previous `HabitTodayStatus` (`skipped` or `pending`; degrades to `pending` if midnight passed) |
| **History (`/history`) & Detail (`/habits/:habitId`)** | Tap today cell/toggle (`completed -> pending`) | `"Unchecked '<title>' for today"` | `HabitTodayStatus.completed` |

---

### 3.4 Screen Blueprint: History (`/history`) & Habit Detail (`/habits/:habitId`)

- **Strict Terminology & Visual Parity Rule:** Neither `/history` nor `/habits/:habitId` **ever** displays the word `"Skipped"`, a `"Skipped"` badge, or a 3rd calendar legend item. The calendar legend stays strictly `Done`, `Today`, `Missed`, and `Rest day`.
- **Single-Habit Calendar & 7-Day Strip (`habit != null`):**
  - `HabitSevenDayStripCard` and `HabitMonthCalendarCard` accept `skippedTodayHabitIds` from the ViewModel snapshot (`snapshot.skippedHabitIdsOn(today)`).
  - When `date == today` and `skippedTodayHabitIds.contains(habit.id)` (and not completed), `StreakCalculator.classifyDay(..., isSkippedToday: true)` returns `HabitDayState.missed`.
  - `_visualForHabitState` renders today with `scheme.errorContainer` background, `1px` `scheme.error` border, `scheme.onErrorContainer` text + `_CellGlyphKind.dash` (`-`), and semantic status **`'today, missed'`** (for past dates, `'missed'`).
- **Aggregate `"All habits"` Calendar & 7-Day Strip (`habit == null` on `/history`):**
  - For `date == today` when `!summary.isRestDay && summary.completedScheduledCount == 0 && summary.bonusCompletedCount == 0`:
    - If **every** active habit scheduled for `today` is in `skippedTodayHabitIds` (zero pending scheduled habits remain): render today's aggregate cell as `missed` (`scheme.errorContainer`, `1px` `scheme.error` border, `scheme.onErrorContainer`, `_CellGlyphKind.dash`, semantic status **`'today, 0 of <scheduledCount> completed, missed'`**).
    - If at least one scheduled habit for `today` is still `pending`: keep today's aggregate cell as `pending` (`scheme.primaryContainer`, `1.5px` `scheme.primary` border, `_CellGlyphKind.ring`, semantic status `'today, 0 of <scheduledCount> completed'`).
  - When `summary.completedScheduledCount > 0 || summary.bonusCompletedCount > 0`, partial (`dot`) and full (`check`) rendering remain unchanged—identical to past days with partial completions and misses.
- **History Selected Day Summary & Habit Detail Day Tap:**
  - When `selectedDate == today` on `/history`, a skipped habit's row in Selected Day Summary shows an unchecked `HabitCheckInToggle` (just like a missed habit on any past day) with zero `"Skipped"` pill.
  - Tapping the check-in toggle (History) or today's calendar cell (Habit Detail) captures `previousStatus = snapshot.statusOn(habit.id, date)` before calling `toggleHabitOnSelectedDate` / `toggleDate`, which marks today `completed` and clears the skip atomically. Tapping `"Undo"` invokes `restoreHabitStatusOnDate(habitId: ..., date: ..., previousStatus: previousStatus)`.
- **Streak Metrics (`/history` & `/habits/:habitId`):**
  - `Current streak` immediately reflects `0 days` when today is skipped; `Best streak` retains the habit's historical peak (`>= currentStreak`).

---

### 3.5 Interactive Local Notification Quick Actions (iOS & Android)

- **Action Definitions (`apps/mobile/lib/data/services/reminder_notification_service.dart` & `flutter_local_notification_service.dart`):**
  1. `kNotificationActionMarkDone = 'mark_done'` — label **`"Mark done"`** (existing)
  2. `kNotificationActionSkipToday = 'skip_today'` — label **`"Skip"`** (concise label for Android and iOS notification action bars)
- **Platform Configuration:**
  - **Android (`AndroidNotificationDetails.actions`):** Second `AndroidNotificationAction(kNotificationActionSkipToday, 'Skip', showsUserInterface: false, cancelNotification: true)` directly after `'Mark done'`.
  - **iOS (`DarwinNotificationCategory(kHabitReminderCategoryId)`):** Second `DarwinNotificationAction.plain(kNotificationActionSkipToday, 'Skip')` directly after `'Mark done'` (default non-foreground background action).
- **Execution & Safety Rules:**
  - **Active + scheduled today:** Atomically persists `HabitTodayStatus.skipped` for `LocalDate.today()` (clearing today's completion if it was already completed), dismisses the notification silently, and notifies the live app via `onSkipHabitToday` / `NotificationActionBridge` so Today, History, and Habit Detail update immediately with zero loading-skeleton flicker.
  - **Not scheduled today / archived / deleted / corrupted storage / malformed payload:** Safely ignores and returns `Ok(false)` with zero mutation or crash.
  - **Notification body tap:** Unchanged—opens `/habits/:habitId`.

---

### 3.6 Validation & Error Code to UI Copy Mapping

All existing `DomainErrorCode` mappings from [`daily-habits-mvp/ux.md`](../daily-habits-mvp/ux.md#L317-L335) remain intact, plus two new contract error codes:

| `DomainErrorCode` | UI Surface | User-Facing Copy & Recovery Behavior |
| :--- | :--- | :--- |
| `VALIDATION_SKIP_DATE_NOT_TODAY` | Non-blocking `SnackBar` (defensive guard; UI only exposes Skip for today and midnight Undo auto-degrades to `pending`) | `"Habits can only be skipped for today."` |
| `HABIT_UNSCHEDULED_SKIP_DISALLOWED` | Non-blocking `SnackBar` (defensive guard; UI hides `HabitSkipToggle` on unscheduled habits) | `"Only habits scheduled for today can be skipped."` |
| `STORAGE_CORRUPTED` *(extended to cover `dh_v1_skips`)* | Existing full-screen non-destructive `StorageCorruptedRecoveryView` | Existing copy: `"Couldn't read saved habits"` + `"Retry loading"` / confirmed `"Reset local data"` (quarantines corrupt `dh_v1_skips` alongside habits/completions). |
| `STORAGE_WRITE_FAILED` | Non-blocking `SnackBar` (prior `HabitStoreSnapshot` preserved cleanly) | `"Could not save your changes right now. Please try again."` |

---

## 4. Exhaustive Screen State Matrix

Every affected surface explicitly defines all five UX states:

| Screen / Surface | 1. Initial / Loading | 2. Empty / First-Run | 3. Populated (Happy Path) | 4. Validation / Storage Error | 5. Offline / Degraded |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Today Checklist (`/`)** | Existing `AppSkeletonCard` placeholders (`1` progress + `3` habit cards); never shows blocking spinners on Skip or Checkmark taps. | Existing `"Start your daily rhythm"` and `"No active habits"` `AppEmptyStateCard`s unchanged. | Scheduled cards display `[HabitSkipToggle] [HabitCheckInToggle]` (or footer row on `< 380px && scaledFont >= 22`); skipped cards stay in place with `HabitIconBadge(muted: true)`, `onSurfaceVariant` title, `"Skipped"` `AppStatusBadge`, and `missed` 7th dot; `_DailyProgressCard` strictly unchanged; unscheduled cards omit Skip; every toggle shows auto-dismissing `"Undo"` `SnackBar` (`persist: false`, `4s`). | `STORAGE_CORRUPTED` (including corrupt `dh_v1_skips`) renders `StorageCorruptedRecoveryView`; `STORAGE_WRITE_FAILED`, `VALIDATION_SKIP_DATE_NOT_TODAY`, and `HABIT_UNSCHEDULED_SKIP_DISALLOWED` preserve prior snapshot and show calm `SnackBar`. | Strictly local-first by design: **zero** offline or `"Local-Only Storage"` banners; skipping and undo work identically offline. |
| **History & Streaks (`/history`)** | Existing summary + calendar `AppSkeletonCard`s unchanged. | Existing `"Your history starts today"` `AppEmptyStateCard` unchanged. | Single-habit skipped today renders identically to `missed` (`errorContainer`/`error`/`-`); `"All habits"` renders `missed` when all scheduled habits today are skipped and `0` done/bonus, `pending` if `>= 1` pending, `partial` if `>= 1` done; Day Summary tap marks Done + clears skip + Undo restores prior status; zero `"Skipped"` text anywhere. | `STORAGE_CORRUPTED` / `STORAGE_READ_FAILED` recovery views; `STORAGE_WRITE_FAILED` preserves prior state + `SnackBar`; future dates stay disabled. | Fully functional offline using on-device storage; zero offline banners. |
| **Habit Detail (`/habits/:habitId`)** | Existing overview + metrics + calendar `AppSkeletonCard`s unchanged. | Unknown `:habitId` renders existing `HABIT_NOT_FOUND` `AppEmptyStateCard` with `"Back to Today"` CTA. | `Current streak` immediately drops to `0 days` when skipped today (`Best streak` intact); 7-day strip and monthly calendar render today as `missed` (`-` on `errorContainer`/`error`, zero `"Skipped"` text); tapping today marks Done + clears skip + Undo restores prior status; archived habits remain read-only. | `STORAGE_CORRUPTED` / `STORAGE_READ_FAILED` recovery views; `HABIT_ARCHIVED_COMPLETION_DISALLOWED` / `STORAGE_WRITE_FAILED` show calm `SnackBar`. | Fully functional offline; zero offline banners. |
| **OS Reminder Notification (iOS & Android)** | Notification delivered by OS scheduler; background isolate hydrates `LocalHabitRepository` lazily on action tap. | N/A (reminders only fire for active habits with reminders enabled). | Shows `"Mark done"` and `"Skip"` side-by-side; tapping `"Skip"` marks habit skipped for today silently, cancels notification, and refreshes live/resumed app state cleanly. | Corrupted storage, missing/archived/unscheduled habit: background handler safely no-ops (`Ok(false)`); write failure returns `Error` without crashing isolate. | 100% on-device local notifications and local persistence; works identically with airplane mode enabled. Web & macOS retain existing neutral `"iOS and Android"` info note in Reminder settings. |

---

## 5. Responsive Layout & Breakpoints

Honors `AppAdaptiveScaffold` breakpoints (`< 600px`, `600px–839px`, `>= 840px`) and verifies exact width math down to **`320px` minimum viewport width at `200%` text scaling**:

- **Compact (`< 600px` — Mobile Portrait, including `320px` minimum width):**
  - **Normal text scale (`scaledFont < 22`, e.g., `100%`–`150%`):**
    - On `320px` viewport (`16dp` outer horizontal margins -> `288dp` card width): `HabitIconBadge` (`40dp`) + gap (`12dp`) + trailing `[Skip (48dp)] [Checkmark (48dp)]` + insets (`26dp`) leaves **`114dp`** for the title/dots column—comfortably wider than `HabitMiniSevenDayDots` (`94dp`), with 2-line title wrapping and `Wrap` chips below.
    - On typical `390px+` phones (`358dp` card width): **`184dp`** title/dots column with generous Nordic Calm airiness.
  - **Narrow + large accessibility text (`viewportWidth < 380 && scaledFont >= 22`, e.g., `320px` at `200%` text scale):**
    - Scheduled `_TodayHabitCard` switches automatically to the **action-footer layout**: top row holds `HabitIconBadge(size: small)` (`32dp`) + full remaining card width (`~220dp` on `320px`!) for the 200%-scaled title, 7-day dots, `"Skipped"` `AppStatusBadge`, and reminder pill; bottom right-aligned footer row below a `1px` `scheme.outlineVariant` divider holds `[HabitSkipToggle (48x48dp)]` + `8dp` gap + `[HabitCheckInToggle (48x48dp)]`.
    - Unscheduled cards only have `HabitCheckInToggle` (`48dp`), so they stay clean single-row with `HabitIconBadgeSize.small` (`32dp`).
- **Medium (`600px – 839px` — Tablet / Foldable):**
  - `NavigationRail` shell preserved; Today list constrained to `maxWidth: 680dp`.
  - Scheduled cards always render single-row with `HabitIconBadgeSize.medium` (`40dp`) and inline trailing `[HabitSkipToggle] [HabitCheckInToggle]` even at `200%` text scaling (`680dp` width provides ample horizontal space).
- **Expanded (`>= 840px` — Desktop / Wide Web):**
  - Persistent `NavigationRail` (`extended: width >= 1024px`); Today list constrained to `maxWidth: 760dp`.
  - Inline `[HabitSkipToggle] [HabitCheckInToggle]` include desktop hover highlights and `Tooltip` labels (`'Skip today'` / `'Undo skip'`).
  - History (`/history`) and Habit Detail (`/habits/:habitId`) keep their existing 2-pane splits with immediate `missed` parity across both calendar and Day Summary panes.

---

## 6. Design Tokens, Theme Parity (Light & Dark) & Motion

All visual styling consumes locked Nordic Calm semantic tokens (`Theme.of(context).colorScheme`, `AppDesignTokens.of(context)`) with **zero hardcoded hex literals** and **zero `Opacity` fading**:

- **Color Roles (Light & Dark WCAG 2.1 AA Verified):**
  - **`HabitSkipToggle` Unselected:** `scheme.surfaceContainerLowest` fill (`#FFFFFF` Light / `#0C1216` Dark), `1.5px` `scheme.outline` border (`#5F707B` / `#8396A3`, `>= 3.0:1`), `scheme.onSurfaceVariant` icon (`#465560` / `#B3C2CC`, `>= 7.5:1`).
  - **`HabitSkipToggle` Selected (`isSkipped == true`):** `scheme.secondary` fill & border (`#435B6B` Light / `#B4CCD9` Dark), `scheme.onSecondary` icon (`#FFFFFF` / `#132632`, `>= 6.6:1` Light / `>= 9.4:1` Dark).
  - **`HabitCheckInToggle` Completed:** Unchanged uniform `scheme.primary` / `scheme.onPrimary` (`#2A5D52`/`#FFFFFF` Light, `#9CD4C5`/`#0B2B24` Dark).
  - **Skipped Card Muted Surfaces:**
    - `HabitIconBadge(muted: true)`: `scheme.surfaceContainerHigh` fill, `scheme.onSurfaceVariant` icon, `1px` `scheme.outlineVariant` border (existing WCAG AA muted variant).
    - Skipped Title Text: `scheme.onSurfaceVariant` on `scheme.surfaceContainerLow` (`>= 4.5:1`).
    - `"Skipped"` Badge: `AppStatusBadge(label: 'Skipped', icon: Icons.skip_next_rounded, tone: AppStatusTone.neutral)` (`scheme.surfaceContainerHigh` / `scheme.onSurface`).
    - Today's 7th Dot & History/Detail Today Cell (when skipped): `scheme.errorContainer` fill, `scheme.error` border, `scheme.onErrorContainer` dash/text (existing `missed` semantic tokens).
- **Typography & Hierarchy:**
  - Card title stays `titleMedium`; `"Skipped"` badge uses `AppStatusBadge`'s `labelMedium` (`w600`, `softWrap: true`).
- **Motion & Reduced-Motion Compliance:**
  - `HabitSkipToggle` fill/border/icon color transition uses `tokens.motionFast` (`160ms`) and `tokens.motionCurve` (`Curves.easeInOutCubic`).
  - **Mandatory Reduced Motion:** Checks `MediaQuery.disableAnimationsOf(context)` and snaps with `Duration.zero` whenever system reduced motion is active.

---

## 7. Accessibility Checklist (WCAG 2.1 Level AA)

- **Semantics & Landmarks:**
  - `HabitSkipToggle`: `Semantics(container: true, button: true, toggled: isSkipped, enabled: enabled, label: isSkipped ? "Undo skip for '${habit.title}' today" : "Skip '${habit.title}' for today")` wrapping `InkWell`, with `ExcludeSemantics` strictly inside `InkWell.child`.
  - `_TodayHabitCard` tappable body (`cardLabel`): Announces `', skipped'` when `item.isSkippedToday == true` (alongside title, reminder, 7-day summary, and position); decorative `HabitIconBadge`, `HabitMiniSevenDayDots`, and `AppStatusBadge` inside the tappable body remain wrapped in `ExcludeSemantics` so TalkBack/VoiceOver reads one clean card summary without duplicate fragments.
  - Calendar cells (`_SevenDayCell`, `_MonthDayCell`): Announce `'today, missed'` (single-habit skipped today) or `'today, 0 of N completed, missed'` (aggregate all-scheduled skipped today)—never leaking `"skipped"` into History/Detail semantics.
- **Keyboard & Focus Order:**
  - Deterministic reading/Tab order per scheduled Today card (identical in both single-row and narrow/200%-scale footer layout):
    1. Tappable card body (`View details for <title>...`)
    2. `HabitSkipToggle` (`Skip '<title>' for today` / `Undo skip for '<title>' today`)
    3. `HabitCheckInToggle` (`Mark '<title>' as done for today` / `Uncheck '<title>' for today`)
    4. Optional `Move up` / `Move down` buttons (only when AppBar reorder mode is active)
  - Visible Material focus ring (`CircleBorder` / `BorderRadius`) on every control.
- **Touch Target Minimums:**
  - Both `HabitSkipToggle` and `HabitCheckInToggle` enforce strict `48x48dp` minimum hit boxes with centered `28x28dp` visual circles (providing `20dp` visual separation between adjacent circles so accidental cross-taps are avoided).
- **Contrast & Non-Color Cues:**
  - Skipped state never relies on color alone: combines filled `secondary` `HabitSkipToggle` (`Icons.skip_next_rounded`), muted `HabitIconBadge`, explicit `"Skipped"` `AppStatusBadge` with icon + text, `missed` 7th dot, and updated `Semantics(toggled: true)` / `cardLabel`.
  - History/Detail missed cells pair `errorContainer`/`error` with the `_CellGlyphKind.dash` (`-`) glyph and `'missed'` semantic label.
  - Zero `Opacity` widgets used for muted styling; every foreground/background pair passes `>= 4.5:1` text and `>= 3.0:1` UI contrast in both Light and Dark modes.
- **Text Scaling Reflow (`200%` at `320px` Width):**
  - Narrow `< 380px && scaledFont >= 22` action-footer reflow guarantees zero `RenderFlex` overflow and zero clipped characters for titles, `"Skipped"` badge (`AppStatusBadge` uses `Flexible` + `softWrap: true`), and reminder pills.

---

## 8. Resolved Product Decisions

- [x] **All product decisions are aligned 1-to-1 with [`contract.md`](./contract.md).**
