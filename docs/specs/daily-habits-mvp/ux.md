# UX Specification: Daily Habits (MVP)

- **Feature Slug:** `daily-habits-mvp`
- **Status:** `Implemented (main)`
- **Target Clients:** `apps/mobile/` (`Flutter` — iOS & Android primary; macOS & Web for local testing)
- **Companion Contract:** [`contract.md`](./contract.md)
- **Locked Design System:** [`docs/design-system.md`](../../design-system.md) (`Nordic Calm` theme & `lib/ui/core/ui/` catalog)

---

## 1. Problem Statement & User Stories

### Primary User Goal
Help everyday individuals build and sustain simple, repeatable daily routines (such as eating a healthy breakfast or taking morning medication) through an unhurried, offline-first Flutter experience. Users can check in with one tap and immediate undo, organize habits around their natural day, see honest streak and calendar progress that respects rest days, and receive gentle local daily reminders on iOS and Android—with zero account friction or visual noise.

### User Stories & Acceptance Criteria

- **US-1 (First-Run Onboarding & Habit Creation Entry):** As a brand-new user opening Daily Habits for the first time, I want a clean empty state with a clear button to open the Create Habit form so that I can start tracking immediately without clutter.
  - *Given* no active or archived habits exist on the device, *When* the user opens `/` (Today), *Then* an `AppEmptyStateCard` ("Start your daily rhythm") displays a single primary `"Create a habit"` button (with no starter suggestion chips).
  - *Given* the user taps `"Create a habit"`, *When* `/habits/new` opens, *Then* the form opens blank with `Every day` schedule and reminder `Off` (defaulting the picker to `8:00 AM` if toggled on) so the user can enter and save their first habit cleanly.

- **US-2 (One-Tap Daily Check-In, Undo, Home Reordering & Progress Feedback):** As a busy user checking off my routine, I want one-tap check-in, brief auto-dismissing undo toasts, and direct drag reordering right on the Today screen so that logging and organizing habits feels effortless.
  - *Given* an active habit scheduled for today is incomplete on `/`, *When* the user taps its `48x48dp` check-in button, *Then* the habit immediately transitions to its completed visual and semantic state (filled checkmark toggle, no redundant `"Done"` badge), today's `DailyProgressSummary` bar animates to the updated completion percentage (`LinearProgressIndicator.semanticsValue` set to integer `"0"`–`"100"`), and a non-blocking `SnackBar` (`persist: false`, `duration: 4s`) confirms `"Marked '<title>' done"` with an `"Undo"` action and auto-dismisses after 4 seconds.
  - *Given* a habit was just marked done (or unchecked), *When* the user taps `"Undo"` in the `SnackBar` or taps the check-in button again, *Then* the previous completion state, daily progress bar, and streak badge revert cleanly.
  - *Given* 2+ scheduled habits appear on `/`, *When* the user drags a card's trailing drag handle OR toggles the Today AppBar `"Reorder habits"` button and taps `Move up` / `Move down`, *Then* `sortOrder` updates immediately, persists on-device (preserving unscheduled habits' relative positions), reflects on `/manage`, and announces the new position to assistive technologies.
  - *Given* the user has active habits that are not scheduled for today, *When* the user expands the collapsed `"Not scheduled today (N)"` section on `/` and taps check-in, *Then* a bonus completion is recorded for today with Undo support, and today's summary surfaces an additive `"+N bonus"` badge without inflating the scheduled denominator.
  - *Given* no active habits are scheduled for today (`DailyProgressSummary.isRestDay == true`) while active habits exist for other weekdays, *When* `/` loads, *Then* the summary displays a calm `"Rest day"` state ("No habits scheduled today") instead of `0/0`, with the collapsed `"Not scheduled today"` section available below for optional bonus check-ins.

- **US-3 (Create & Edit Habits):** As a user customizing my routines, I want to set a title, optional note, daily or specific-weekday schedule, and optional reminder time so that each habit fits my real schedule.
  - *Given* the user opens `/habits/new` or `/habits/:habitId/edit`, *When* they submit valid inputs (`title` trimmed 1–80 chars, `note` trimmed 0–240 chars, `HabitSchedule`, optional `HabitReminder`), *Then* the habit persists locally, returns to the previous screen, and appears in the ordered Today checklist and Manage list.
  - *Given* invalid form input (e.g., blank title, `>80` char title, `>240` char note, or `Specific days` selected with zero weekdays), *When* the user taps Save, *Then* submission is blocked and field-level inline error copy mapped to `DomainErrorCode` appears directly beneath the offending input without clearing other fields.

- **US-4 (Manage, Search, Reorder, Archive, Restore & Permanent Delete):** As a user whose routine evolves over time, I want to search, manually reorder, archive paused habits, restore them later, or permanently delete habits I no longer need.
  - *Given* the user is on `/manage` (`Active` segment) with 2+ habits and an empty search query, *When* they drag a habit's reorder handle OR tap its accessible `Move up` / `Move down` button, *Then* `sortOrder` updates immediately, persists on-device, reflects on Today (`/`), and announces the new position to assistive technologies.
  - *Given* the user enters a search query in `AppSearchBar` on `/manage`, *When* results filter by title or note, *Then* drag handles and `Move up`/`Move down` controls disable cleanly with the subtle helper note `"Clear search to reorder"` so canonical sort order cannot be corrupted.
  - *Given* the user taps `Archive` on an active habit, *When* the action completes, *Then* the habit moves to the `Archived` segment (`/manage?filter=archived`), disappears from `/`, cancels any pending local reminder notification, and shows an auto-dismissing `"Undo"` `SnackBar` (`persist: false`, `4s`).
  - *Given* the user is viewing an archived habit, *When* they tap `Restore`, *Then* it returns to Active habits (and reschedules its local reminder if enabled and permitted). *When* they tap `Delete permanently`, *Then* a route-scoped `showAppConfirmDialog(isDestructive: true)` asks for explicit confirmation before permanently removing the habit and all of its completion logs.

- **US-5 (Streaks, 7-Day Strip & Monthly Calendar History):** As a user tracking consistency over weeks and months, I want honest current/best streaks and interactive 7-day and monthly calendars so that I can review progress and backfill a forgotten check-in.
  - *Given* a habit is scheduled on Mon/Wed/Fri and completed on Mon and Wed, *When* viewed on Thursday (unscheduled) or Friday morning (scheduled, not yet done), *Then* `currentStreak` remains `2` (unscheduled days do not break streaks, and today-pending grace preserves the prior run until midnight); completing Friday updates `currentStreak` to `3`.
  - *Given* a user views `/history` or `/habits/:habitId`, *When* they tap any non-future date (`date <= today`, `year >= 2000`) on the 7-day strip or monthly calendar for an **active** habit, *Then* they can inspect and toggle that day's completion status (recomputing streaks and completion rates immediately).
  - *Given* a user views a future date (`date > today`), *When* viewing the calendar, *Then* future cells are visually muted and non-interactive (and any programmatic attempt is rejected with `VALIDATION_FUTURE_DATE_NOT_ALLOWED`).
  - *Given* a user opens `/habits/:habitId` for an **archived** habit, *When* viewing its stats and calendar, *Then* full history remains readable in read-only mode with a calm banner offering a `"Restore habit"` button (completion toggling is disabled and guarded by `HABIT_ARCHIVED_COMPLETION_DISALLOWED`).

- **US-6 (Local On-Device Daily Reminder Notifications & Quick Done Action):** As a mobile user who wants a gentle nudge to take medication or eat breakfast, I want optional per-habit daily reminders with a **"Mark done"** action button right on the notification so I can confirm completion without even opening the app.
  - *Given* the user launches Daily Habits for the first time, *When* the app opens, *Then* no OS notification permission dialog is shown automatically.
  - *Given* the user toggles `"Daily reminder"` on for a habit on iOS or Android, *When* permission has not yet been requested, *Then* the app requests standard notification permission via `ReminderNotificationService.requestPermission()`, schedules using `AndroidScheduleMode.inexactAllowWhileIdle` (zero Android `SCHEDULE_EXACT_ALARM` friction), and saves the habit.
  - *Given* a scheduled reminder notification appears on Android or iOS, *When* the user taps the **"Mark done"** notification action button, *Then* the notification dismisses cleanly and marks the habit done for `LocalDate.today()` in local storage without opening the app (idempotent `setCompletion(isCompleted: true)`; safely ignores archived/deleted habits or corrupted storage), and the open or resumed app reflects the completion immediately without flashing loading skeletons. Tapping the notification body itself still opens `/habits/:habitId`.
  - *Given* notification permission is denied on iOS/Android (`NOTIFICATION_PERMISSION_DENIED`), *When* the user saves a habit with a reminder time, *Then* the habit and reminder time still save locally, and a non-blocking warning banner explains how to enable notifications in device Settings with a `"Check again"` action that re-checks permission and reconciles reminders.
  - *Given* the user runs the app on Web or macOS (`NOTIFICATION_UNSUPPORTED_PLATFORM`), *When* opening the Reminder section, *Then* a calm neutral note explains `"Daily reminder notifications are delivered on iOS and Android. You can still configure and save your preferred reminder time here."` and allows saving the reminder time without error dialogs.

- **US-7 (Corrupted Local Storage Non-Destructive Recovery):** As a user whose local storage payload becomes unreadable, I want the app to protect my raw data and offer safe recovery options rather than crashing or silently erasing my habits.
  - *Given* `LocalStorageService` returns malformed/corrupted JSON (`STORAGE_CORRUPTED`), *When* the app loads, *Then* normal writes are blocked, existing stored keys remain untouched, and a calm recovery screen (`AppErrorBanner` + actions) offers `"Retry loading"` (`retryLoad()`) and `"Reset local data"` (gated behind `showAppConfirmDialog(isDestructive: true)` calling `resetCorruptedStorage()`, which quarantines corrupt backups before initializing clean v1 storage).

---

## 2. Information Architecture & Routing

All navigation is declarative via `go_router` (`MaterialApp.router`) with zero authentication guards (strictly offline local-only persistence). The three primary destinations live inside a `StatefulShellRoute.indexedStack` rendered by the shared `AppAdaptiveScaffold` so tab scroll positions and active filters persist seamlessly across tab switches.

```mermaid
flowchart LR
  subgraph Shell["AppAdaptiveScaffold (StatefulShellRoute.indexedStack)"]
    Today["/ (Today)"]
    History["/history (History)"]
    Manage["/manage?filter=active|archived (Manage)"]
  end

  Today -->|"+ New habit / Create a habit"| New["/habits/new"]
  Manage -->|"+ New habit"| New
  Today -->|"Tap habit card"| Detail["/habits/:habitId"]
  History -->|"Tap habit in Day Summary"| Detail
  Manage -->|"Tap habit row"| Detail
  Detail -->|"Edit action"| Edit["/habits/:habitId/edit"]
  Manage -->|"Edit action"| Edit
  Debug["/dev/design-system (kDebugMode only)"]
```

| Screen / View | Route Constant & Path | Auth Guard | Entry Triggers | Back / Exit Behavior |
| :--- | :--- | :--- | :--- | :--- |
| **Today Checklist** | `Routes.home` = `/` | None (Offline Local-Only) | App launch, Shell Tab 0 (`Today`), `"Back to Today"` recovery CTAs | Root tab; Android system back exits app |
| **History & Streaks** | `Routes.history` = `/history` | None (Offline Local-Only) | Shell Tab 1 (`History`) | Switches to `/` on system back or exits per platform convention |
| **Manage Habits** | `Routes.manage` = `/manage` (optional `?filter=active\|archived`, default `active`) | None (Offline Local-Only) | Shell Tab 2 (`Manage`), deep link `/manage?filter=archived` | Switches to `/` or pops if navigated directly |
| **Create Habit** | `Routes.habitNew` = `/habits/new` | None (Offline Local-Only) | `+ New habit` FAB/AppBar button on `/` or `/manage`; `"Create a habit"` empty-state CTA | Pops to caller route (fallback `/`); if form is dirty, prompts `showAppConfirmDialog` (`"Discard changes?"`) |
| **Habit Detail** | `Routes.habitDetailPattern` = `/habits/:habitId` (`Routes.habitDetail(habitId)`) | None (Offline Local-Only) | Tapping any habit card on `/`, `/manage`, or `/history` Day Summary; tapping a delivered local reminder notification (`onNotificationTap` payload `habit.id`) | Pops to caller tab (fallback `/`). Unknown `:habitId` renders friendly `HABIT_NOT_FOUND` view with `"Back to Today"` CTA |
| **Edit Habit** | `Routes.habitEditPattern` = `/habits/:habitId/edit` (`Routes.habitEdit(habitId)`) | None (Offline Local-Only) | AppBar `Edit` action on `/habits/:habitId`; `Edit` icon/menu action on `/manage` | Pops to caller route (fallback `/habits/:habitId` or `/`); prompts `"Discard changes?"` if dirty. Unknown `:habitId` renders `HABIT_NOT_FOUND` |
| **Design System Workbench** | `Routes.designSystem` = `/dev/design-system` | `kDebugMode` only (excluded from release builds) | Debug-only AppBar palette icon on `/` or direct debug route navigation | Pops to `/` |
| **Unknown Route Fallback** | `GoRouter.errorBuilder` | None | Malformed deep link / unmatched URL | Renders calm not-found message with primary `"Back to Today"` button navigating to `/` via `context.go(Routes.home)` |

### Route-Scoped Modal Safety Policy
- All confirmation dialogs (`Delete permanently`, `Discard changes?`, `Reset local data`) **must** use `showAppConfirmDialog` from `apps/mobile/lib/ui/core/ui/app_feedback_states.dart`.
- Any contextual bottom sheet (e.g., compact habit overflow actions if needed) **must** use `showAppModalSheet`.
- Never call raw unconditional `Navigator.of(context).pop()` inside modal button callbacks or async completions; always delegate to `popOwnModalRoute` and guard modal launches with `callerRoute.isCurrent` so downward sheet drags or double-taps can never accidentally pop a root `GoRouter` page.

---

## 3. Shared Catalog Extensions & Screen Blueprints

### 3.1 Reusable `lib/ui/core/ui/` Catalog Reuse & Required Extensions
Every screen composes primitives from `apps/mobile/lib/ui/core/ui/` documented in [`docs/design-system.md`](../../design-system.md): `AppButton`, `AppIconButton`, `AppTextField`, `AppSearchBar`, `AppChoiceChips`, `AppCard`, `AppStatusBadge`, `AppKeyValueRow`, `AppSkeletonCard`, `AppEmptyStateCard`, `AppErrorBanner`, `showAppConfirmDialog`, `showAppModalSheet`, and `popOwnModalRoute`.

Two targeted, reusable additions to `lib/ui/core/ui/` are required by MVP (builders must update `/dev/design-system` and `docs/design-system.md` when adding them):
1. **`AppAdaptiveScaffold`** (`apps/mobile/lib/ui/core/ui/app_navigation_shell.dart`): Full-screen production shell complementing `AppAdaptiveNavigationPreview` and reusing `AppNavigationDestination`.
   - `< 600px` (Compact): `Scaffold` with bottom `NavigationBar` (`backgroundColor: scheme.surfaceContainer`), optional `floatingActionButton` anchored thumb-side.
   - `600px – 839px` (Medium): Left `NavigationRail` (`labelType: NavigationRailLabelType.all`) separated by a `1px` `scheme.outlineVariant` vertical hairline divider, optional leading FAB in rail (`leading:`) or AppBar CTA.
   - `>= 840px` (Expanded): Persistent `NavigationRail` (`extended: width >= 1024`, otherwise `labelType: NavigationRailLabelType.all`) with top-aligned leading `"New habit"` CTA button and scrollable/split body area.
2. **`AppTextField` extensions** (`apps/mobile/lib/ui/core/ui/app_inputs.dart`): Add optional pass-through parameters `maxLength` (`int?`), `textCapitalization` (`TextCapitalization`, default `TextCapitalization.none`), `onFieldSubmitted` (`ValueChanged<String>?`), and `autofocus` (`bool`, default `false`) while preserving all existing defaults and WCAG `scheme.outline` border styling.

> **UI Ban on Internal Storage Notices:** Do **not** render `AppOfflineBanner` or any `"Local-Only Storage"` / `"Saved on this device"` / `"X of 200 habits"` limit banner in normal user flows. Daily Habits is strictly offline local-first by design; `kMaxHabitsTotal = 200` and `512 KiB` per shard are silent engineering safeguards that only surface if an extreme edge case returns `STORAGE_CAPACITY_EXCEEDED`.

---

### 3.2 Screen Blueprint: Today Checklist (`/`)

- **Top AppBar:**
  - Title: `"Today"` (`headlineSmall` / `titleLarge`) with live local date subtitle (e.g., `"Thursday, Dec 3"`, `bodyMedium` in `onSurfaceVariant`).
  - Trailing actions (when `health is StorageHealthReady`):
    - Reorder mode toggle (`AppIconButton(icon: Icons.swap_vert, tooltip: isReorderControlsVisible ? 'Done reordering' : 'Reorder habits')`, shown when `scheduledTodayHabits.length > 1`), toggling inline `48x48dp` `Move up` / `Move down` controls on each scheduled card for accessible keyboard/screen-reader reordering.
    - On Medium/Expanded (`>= 600px`): `AppButton(label: 'New habit', leadingIcon: Icons.add, variant: AppButtonVariant.primary)` (or FAB on `< 600px`).
- **Daily Progress Card (`AppCard`, `elevated: true`):**
  - Driven by `DailyProgressSummary`:
    - **Normal scheduled day (`!isRestDay`):**
      - Headline row: `"<completedScheduledCount> of <scheduledCount> done"` (`titleMedium`) + percentage `AppStatusBadge` (`"<completionPercent>%"`, tone `success` at 100%, `neutral` otherwise).
      - Optional additive badge when `bonusCompletedCount > 0`: `AppStatusBadge(label: '+<bonusCompletedCount> bonus', tone: AppStatusTone.success)`.
      - `LinearProgressIndicator`: `value: completedScheduledCount / scheduledCount`, `minHeight: 8`, rounded ends (`tokens.radiusSm`), `color: scheme.primary`, `backgroundColor: scheme.primaryContainer`, `semanticsLabel: 'Daily habit completion progress'`, and strictly numeric `semanticsValue: '${summary.completionPercent}'` (`"0"`–`"100"`).
      - Encouraging short caption at `100%`: `"All scheduled habits complete for today."`
    - **Rest day (`isRestDay == true`, active habits exist on other weekdays):**
      - Title: `"Rest day"` (`titleMedium`), subtitle `"No habits scheduled for today."` (`onSurfaceVariant`), plus `AppStatusBadge(label: '+<bonusCompletedCount> bonus', tone: AppStatusTone.success)` if any bonus completions are logged. No `0/0` progress bar.
- **Scheduled Habits List (Flat, Directly Reorderable):**
  - Displays all active habits scheduled for today in a single flat list ordered by `sortOrder` (no time-of-day filters or group headers).
  - When `scheduledTodayHabits.length > 1`, rendered via `SliverReorderableList` / `ReorderableListView` (`buildDefaultDragHandles: false`) so dragging a card's subtle trailing drag handle updates `sortOrder` immediately (mapping the reordered scheduled subset across their existing slots in `activeHabits` so unscheduled habits retain their relative order).
- **Today Habit Card Anatomy (`AppCard`):**
  - **Strictly separated sibling interactive targets** (no nested clickable buttons!):
    1. **Left Check-In Toggle (`48x48dp` minimum hit target):** Custom accessible circle toggle (`Semantics(container: true, button: true, toggled: isCompleted, label: isCompleted ? 'Uncheck <title> for today' : 'Mark <title> as done for today', child: InkWell(..., child: ExcludeSemantics(...)))`).
       - Unchecked: `28dp` circle inside `48x48dp` hit box with `1.5px` `scheme.outline` border on `scheme.surfaceContainerLowest`.
       - Checked: `28dp` filled `scheme.primary` circle with crisp `Icons.check` in `scheme.onPrimary`.
    2. **Center Card Content Target (`InkWell` -> navigates to `/habits/:habitId`):**
       - Habit title (`titleMedium`, max 2 lines with ellipsis; calm muted/completed text tone when done—**no redundant `"Done"` chip** since the checkmark toggle sits immediately adjacent).
       - Optional note snippet (`bodyMedium` in `onSurfaceVariant`, max 1 line ellipsis when `note.isNotEmpty`).
       - Metadata `Wrap` (reflows cleanly at `200%` text scale):
         - Current streak chip (`Icons.local_fire_department_outlined` + `"<N>d streak"` when `currentStreak > 0`, styled with `secondaryContainer` / `onSecondaryContainer`, or `successContainer` / `onSuccessContainer` when today is completed).
         - Reminder pill (`Icons.notifications_none` + localized clock e.g. `"8:00 AM"`) when `habit.reminder != null`.
         - Compact **7-Day Mini Strip** (7 small visual indicator dots for the last 7 local dates ending today, rendered with `ExcludeSemantics` and summarized by a concise semantic label `"Last 7 days: X of Y scheduled completed"` on the card summary).
    3. **Trailing Subtle Drag Handle (shown when `scheduledTodayHabits.length > 1`):** `ReorderableDragStartListener` wrapping a `48x48dp` subtle `Icons.drag_handle` (`onSurfaceVariant`, tooltip `'Drag to reorder <title>'`).
    4. **Accessible Reorder Controls (shown below/beside card when AppBar `"Reorder habits"` toggle is active):** Explicit `48x48dp` `Move up` / `Move down` `AppIconButton`s with `SemanticsService.sendAnnouncement(...)` position confirmation.
- **Undo Feedback (`SnackBar`) & Midnight Rollover:**
  - Tapping check-in persists via `HabitRepository.toggleCompletion`, calls `ScaffoldMessenger.of(context).hideCurrentSnackBar()`, and displays a single calm `SnackBar` with **`persist: false`** and **`duration: const Duration(seconds: 4)`** (ensuring Flutter 3.50 `material_ui` toasts with actions auto-dismiss after 4 seconds instead of persisting indefinitely): `"Marked '<title>' done"` (or `"Unchecked '<title>'"`) with an `"Undo"` action calling `HabitRepository.setCompletion(habitId: ..., date: targetDate, isCompleted: previousState)` for idempotent reversal.
  - When the app resumes past midnight (`AppLifecycleState.resumed`), Today and History ViewModels automatically refresh `LocalDate.today()` so the date header, daily checklist, and progress summary roll cleanly to the new calendar day.
- **"Not scheduled today" Secondary Section:**
  - Shown below scheduled habits only when `unscheduledTodayHabits.isNotEmpty`.
  - Collapsed by default behind an accessible disclosure row (`"Not scheduled today (<N>)"` with expand/collapse chevron, `48dp` min height).
  - Expanding reveals unscheduled active habits with their schedule caption (e.g., `"Mon, Wed, Fri"`), allowing bonus check-ins (`toggleCompletion` for today) and card tap -> `/habits/:habitId`.
- **First-Run Empty State (`activeHabits.isEmpty && archivedHabits.isEmpty`):**
  - Centered `AppEmptyStateCard`:
    - Icon: `Icons.wb_sunny_outlined`
    - Title: `"Start your daily rhythm"`
    - Description: `"Create a simple habit to check off each day and watch your consistency grow."`
    - Primary CTA: `"Create a habit"` -> navigates to `/habits/new`.
- **All-Archived Empty State (`activeHabits.isEmpty && archivedHabits.isNotEmpty`):**
  - `AppEmptyStateCard`:
    - Icon: `Icons.inventory_2_outlined`
    - Title: `"No active habits"`
    - Description: `"Your habits are currently archived. Create a new habit or restore one from Manage."`
    - Primary CTA: `"Create a habit"` -> `/habits/new` + secondary ghost CTA `"View archived habits"` -> `/manage?filter=archived`.

---

### 3.3 Screen Blueprint: History & Streaks (`/history`)

- **Top AppBar:** Title `"History"` (`headlineSmall` / `titleLarge`).
- **Habit Scope Filter (`AppChoiceChips`):**
  - Horizontally wrapping / scrollable chips: `All habits` (default) plus each active habit by title (`semanticGroupLabel: 'Filter history by habit'`).
- **Streak & Consistency Summary Row (`AppCard` metrics):**
  - Adapts from 3 compact cards / wrapping grid on Compact to a 3-column horizontal strip on Medium/Expanded:
    - **7-Day Rate:** `"<percent>%"` (completed scheduled check-ins / total scheduled check-ins in last 7 days, or `"—"` when 0 scheduled).
    - **Best Streak:** `"<N> days"` (selected habit's `bestStreak`, or highest `bestStreak` across active habits when `All habits` is selected).
    - **This Month:** `"<count> check-ins"` (total completions in currently displayed month for current scope).
- **7-Day Quick Strip (`AppCard`):**
  - Displays the 7 most recent days ending today (`Mon`..`Sun` abbreviated weekday + day number + `HabitDayState` indicator).
  - Tapping any day updates `selectedDate` (synchronizing with the Monthly Calendar and Day Summary panel).
- **Monthly Calendar Grid (`AppCard`):**
  - **Header:** `< Previous month` (`AppIconButton`, tooltip `'Previous month'`), Month + Year title (`"December 2026"`, `Semantics(header: true)`), `Next month >` (`AppIconButton`, tooltip `'Next month'`, disabled when viewing the current local month so users cannot browse into future months). Users may browse backward through all recorded multi-year history via monthly shards.
  - **Weekday Column Headers:** Monday-first (`M`, `T`, `W`, `T`, `F`, `S`, `S`) aligned 1-to-1 with ISO weekdays `1..7` (`HabitSchedule.weekdays`).
  - **Day Cell Visual & Non-Color Encoding:**
    - When scoped to a **specific habit**, each cell renders its exact `HabitDayState`:
      - `completed`: Filled `scheme.primary` circle/rounded tile + small checkmark glyph (`scheme.onPrimary`).
      - `pending` (today, scheduled, incomplete): `scheme.primaryContainer` fill + `1.5px` `scheme.primary` ring + bold day number (`scheme.onPrimaryContainer`).
      - `missed` (past scheduled day on/after creation, incomplete): `scheme.errorContainer` fill + `1px` `scheme.error` border + subtle dot/dash (`scheme.onErrorContainer`).
      - `notScheduled` (rest day `<= today`, incomplete): `scheme.surfaceContainer` subtle pill + day number (`scheme.onSurfaceVariant`).
      - `beforeCreated` (prior to habit creation, incomplete): Flat `scheme.surface` + muted day number (`scheme.onSurfaceVariant`).
      - `future` (`date > today`): Disabled, non-interactive, muted `onSurface.withValues(alpha: 0.38)`.
    - When scoped to **`All habits`**, each non-future cell displays an aggregate completion ratio indicator:
      - All scheduled completed (`100%`): `scheme.primary` fill + checkmark indicator.
      - Partial completion (`1%–99%`): `scheme.primaryContainer` fill + `1.5px` `scheme.primary` border + partial dot indicator.
      - Scheduled habits exist with `0%` completed (past day): `scheme.errorContainer` + subtle outline.
      - Rest day / no scheduled habits: `scheme.surfaceContainer` neutral tile.
      - `selectedDate` always displays a crisp `2px` `scheme.secondary` / `scheme.primary` selection ring so keyboard and touch selection is unmistakable.
  - **Compact Legend Row:** Inline wrapping legend chips explaining `Done`, `Today`, `Missed`, and `Rest day` (color + icon + text).
- **Selected Day Summary Panel:**
  - Stacked directly below the calendar on `< 840px`; pinned as the right-hand detail pane on `>= 840px` Expanded viewports!
  - Header: Selected formatted date (e.g., `"Tuesday, Dec 1"`) + `"<completed> of <scheduled> scheduled"` (or `"Rest day"`).
  - Lists every active habit scheduled for `selectedDate` (plus any unscheduled habit that has a recorded bonus completion on `selectedDate`, or expandable `"Other active habits"` for retroactive bonus logging).
  - Each row provides:
    - `48x48dp` retroactive check-in toggle (enabled for any active habit on `selectedDate <= today` and `year >= 2000`; immediately updates storage, calendar cell, and streak stats, with Undo `SnackBar`).
    - Tapping the row body navigates to `/habits/:habitId`.

---

### 3.4 Screen Blueprint: Manage Habits (`/manage`)

- **Top AppBar:**
  - Title: `"Manage"` (`headlineSmall` / `titleLarge`).
  - Trailing action: `+ New habit` button (`AppButton` on `>= 600px` or `AppIconButton(icon: Icons.add, tooltip: 'Create a habit')` on `< 600px`).
- **Controls Region:**
  - **Segment Filter (`AppChoiceChips`):** `Active (<activeCount>)` | `Archived (<archivedCount>)` synced to `?filter=active|archived` (`semanticGroupLabel: 'Habit status filter'`).
  - **Search Bar (`AppSearchBar`):** `hintText: 'Search habits by title or note'`, trailing `48x48dp` clear button when query is non-empty.
  - **Reorder Hint Banner (when `Active` segment + search query is non-empty):** Subtle `bodySmall` text (`onSurfaceVariant`): `"Clear search to reorder habits."`
- **Active Habits List:**
  - Uses `ReorderableListView.builder` (`buildDefaultDragHandles: false`) when search query is empty; switches to standard `ListView.builder` when search is active.
  - Each `AppCard` row includes:
    - **Leading drag handle** (only when search is empty and `activeHabits.length > 1`): `ReorderableDragStartListener` wrapping a `48x48dp` `Icons.drag_handle` affordance (excluded from double focus when keyboard buttons exist, with clear drag tooltip `"Drag to reorder <title>"`).
    - **Main tappable body** (navigates to `/habits/:habitId`):
      - Title (`titleMedium`)
      - Metadata summary (`bodyMedium` in `onSurfaceVariant`): `"<Every day | Mon, Wed, Fri>"` + optional `" · <8:00 AM>"` reminder time.
      - Streak summary chip (`"<currentStreak>d current · <bestStreak>d best"`).
    - **Trailing Accessible Actions (`Wrap` / `Row` of `48x48dp` `AppIconButton`s — overflows cleanly on narrow/200% text screens into an action row below content):**
      - `Move up` (`Icons.arrow_upward`, tooltip `'Move <title> up'`, disabled when index `== 0` or search is active)
      - `Move down` (`Icons.arrow_downward`, tooltip `'Move <title> down'`, disabled when index `== last` or search is active)
      - `Edit` (`Icons.edit_outlined`, tooltip `'Edit <title>'` -> `/habits/:habitId/edit`)
      - `Archive` (`Icons.archive_outlined`, tooltip `'Archive <title>'` -> archives immediately with auto-dismissing `"Undo"` `SnackBar`, `persist: false`, `4s`)
- **Archived Habits List (`/manage?filter=archived`):**
  - Ordered by most recently archived (`archivedAt` descending).
  - Each `AppCard` shows:
    - Main tappable body (navigates to `/habits/:habitId` in read-only archived view): Title, schedule summary, archived date (`"Archived Nov 28"`), and historical best streak (`"Best: <N>d"`).
    - Action buttons (wrapping cleanly for `200%` text scaling):
      - `AppButton(label: 'Restore', variant: AppButtonVariant.secondary, leadingIcon: Icons.unarchive_outlined)`
      - `AppButton(label: 'Delete', variant: AppButtonVariant.destructive, leadingIcon: Icons.delete_outline)` -> opens route-scoped `showAppConfirmDialog(isDestructive: true)`:
        - Title: `"Delete habit permanently?"`
        - Message: `"Delete '<title>' permanently? This removes the habit and all of its completion history from this device. This cannot be undone."`
        - Actions: `Cancel` (ghost) | `Delete permanently` (destructive).

---

### 3.5 Screen Blueprint: Habit Detail (`/habits/:habitId`)

- **Top AppBar:**
  - Leading back button (`Icons.arrow_back`, pops or navigates to `/`).
  - Title: Habit title (truncated gracefully in AppBar; full title repeated as wrapped `headlineSmall` header inside body so long titles never clip at `200%` scale).
  - Trailing actions:
    - `AppIconButton(icon: Icons.edit_outlined, tooltip: 'Edit habit')` -> `/habits/:habitId/edit` (shown for active habits).
    - Overflow `PopupMenuButton` or `AppIconButton(icon: Icons.more_vert, tooltip: 'More habit actions')` opening `showAppModalSheet` with `Archive` / `Restore` and `Delete permanently` (via `showAppConfirmDialog(isDestructive: true)`).
- **Archived Read-Only Banner (shown only when `habit.isArchived == true`):**
  - Tonal card (`AppSemanticColors.warningContainer` / `onWarningContainer`, `1px` `scheme.outline` border) with `Icons.archive_outlined`:
    - Copy: `"This habit is archived. History is read-only until you restore it."`
    - Primary/outline CTA: `"Restore habit"` (restores habit, re-enables calendar toggling, and reconciles reminder notification).
- **Overview & Metadata Card (`AppCard`):**
  - Full wrapped habit title (`headlineSmall`).
  - Optional full habit note (`bodyLarge`, multi-line wrapped).
  - `AppKeyValueRow` rows (automatically stack at `<260dp` or `200%` font scale):
    - `Schedule`: `"Every day"` or `"Mon, Wed, Fri"`
    - `Reminder`: Localized time (e.g. `"8:00 AM daily"`) or `"Off"` — if `NOTIFICATION_PERMISSION_DENIED` while reminder is set, shows `"8:00 AM (Notifications off in Settings)"` with warning tone badge; if `NOTIFICATION_UNSUPPORTED_PLATFORM`, shows `"8:00 AM (iOS & Android only)"`.
    - `Started`: Formatted local creation date (e.g., `"Nov 12, 2026"`).
- **Streak & Performance Metrics Grid (4 `AppCard` tiles; 2×2 grid on Compact/Medium, 2×2 or 4-up on Expanded):**
  - `Current streak`: `"<currentStreak> days"` (singular `"1 day"`).
  - `Best streak`: `"<bestStreak> days"`.
  - `30-day rate`: `"<completionRate30d>%"` (or `"—"` if 0 scheduled days in window).
  - `Total check-ins`: `"<totalCompletions>"`.
- **Interactive 7-Day Strip & Monthly Calendar Grid (`AppCard`):**
  - Same accessible Monday-first monthly calendar component as `/history`, scoped exclusively to this habit.
  - **Active habit:** Tapping any non-future date (`date <= today`, `year >= 2000`) directly toggles completion for that day with instant visual + streak recalculation and auto-dismissing `"Undo"` `SnackBar` (`persist: false`, `4s`). Tapping a future date is disabled.
  - **Archived habit:** Calendar remains fully navigable across past months to review history, with day toggles disabled (non-interactive) and screen-reader hint `"Archived habit — restore to edit check-ins"`.

---

### 3.6 Screen Blueprint: Create & Edit Habit Form (`/habits/new`, `/habits/:habitId/edit`)

Dedicated full-screen route (centered max-width `640dp` column on `>= 600px`) so all four fields, weekday chips, reminder controls, and inline validation messages scroll effortlessly with the soft keyboard open and at `200%` text scaling.

- **Top AppBar:**
  - Leading close/back button (`Icons.close`, tooltip `'Cancel'`; triggers `"Discard changes?"` `showAppConfirmDialog` only when form is dirty).
  - Title: `"New habit"` (create) or `"Edit habit"` (edit).
- **Form Fields (Deterministic Keyboard Tab Order):**
  1. **Habit Title (`AppTextField`):**
     - `label: 'Habit name'`, `hintText: 'e.g., Eat a healthy breakfast'`, `maxLength: 80`, `textCapitalization: TextCapitalization.sentences`, `textInputAction: TextInputAction.next`, `autofocus: isCreateMode`.
     - Inline errors: `VALIDATION_TITLE_EMPTY` -> `"Enter a habit name."`; `VALIDATION_TITLE_TOO_LONG` -> `"Habit name must be 80 characters or fewer."`
  2. **Note (`AppTextField`):**
     - `label: 'Note (optional)'`, `hintText: 'Add a short cue, dosage, or goal'`, `maxLines: 3`, `maxLength: 240`, `textCapitalization: TextCapitalization.sentences`.
     - Inline error: `VALIDATION_NOTE_TOO_LONG` -> `"Note must be 240 characters or fewer."`
  3. **Schedule (`AppChoiceChips<HabitFrequency>` + Weekday Picker):**
     - Section header `"Schedule"`.
     - Options: `Every day` (`HabitFrequency.daily`) | `Specific days` (`HabitFrequency.specificWeekdays`).
     - When `Specific days` is selected, displays 7 multi-select `FilterChip` chips in Monday-first order (`Mon`, `Tue`, `Wed`, `Thu`, `Fri`, `Sat`, `Sun` -> ISO `1..7`), each enforcing `48x48dp` tap target, `scheme.outline` resting border (`scheme.primary` when selected), and explicit full-day screen-reader labels (`"Monday"`–`"Sunday"` with native selected state).
     - Inline error below weekday group when 0 days selected on save: `VALIDATION_WEEKDAYS_EMPTY` -> `"Choose at least one day of the week."`
  4. **Daily Reminder Section (`AppCard`):**
     - Accessible `SwitchListTile` (min height `56dp`):
       - Title: `"Daily reminder"`
       - Subtitle: When off -> `"Off"`; when on -> localized time e.g. `"8:00 AM"` + schedule note (`"Every day"` or `"On selected days"`).
     - Default picker time when toggled on for a habit without a saved reminder: `8:00 AM` (`hour: 8, minute: 0`). Toggling `Daily reminder` **off** then **on** within the same editing session preserves the form draft's `hour`/`minute` without writing disabled reminder fields to storage (`Habit.reminder == null` when saved off).
     - When toggled **on**:
       - Reveals an `AppKeyValueRow` / interactive `AppButton(variant: AppButtonVariant.outline, leadingIcon: Icons.access_time)` displaying the chosen time (e.g., `"8:00 AM — Change time"`), opening Material's localized `showTimePicker`.
       - **iOS & Android (permission granted or not yet asked):** Subtle helper copy (`onSurfaceVariant`): `"Delivered around your chosen time on iOS and Android."` (reflecting `AndroidScheduleMode.inexactAllowWhileIdle` honestly without exact-alarm prompts).
       - **iOS & Android (`NOTIFICATION_PERMISSION_DENIED`):** Inline warning box (`AppSemanticColors.warningContainer` / `onWarningContainer`, `1px` `scheme.outline` border, `liveRegion: true`):
         - Message: `"Notifications are turned off for Daily Habits in device Settings. Your reminder time will still be saved—turn notifications on in Settings to receive alerts."`
         - Action buttons: `AppButton(label: 'Check again', variant: AppButtonVariant.outline)` (calls `getPermissionStatus()` and `reconcileAll` if enabled) + `AppButton(label: 'Dismiss', variant: AppButtonVariant.ghost)`.
       - **Web & macOS (`NOTIFICATION_UNSUPPORTED_PLATFORM`):** Calm neutral info box (`scheme.surfaceContainer` / `scheme.onSurfaceVariant`, `Icons.info_outline`, non-alarming):
         - Message: `"Daily reminder notifications are delivered on iOS and Android. You can still configure and save your preferred reminder time here."`
- **Bottom Action Row (safe-area padded, sticky or bottom of scroll view):**
  - Primary `AppButton(label: isEdit ? 'Save changes' : 'Save habit', variant: AppButtonVariant.primary, isLoading: isSubmitting, expand: true)`.
  - Secondary `AppButton(label: 'Cancel', variant: AppButtonVariant.ghost)` (compact/medium stacked or side-by-side when space allows; wraps cleanly at `200%` text scaling).

---

### 3.7 Complete Error Code to UI Copy & Surface Mapping

Every `DomainErrorCode` defined in [`contract.md`](./contract.md) maps deterministically to its UI presentation:

| `DomainErrorCode` | UI Surface | User-Facing Copy & Recovery Behavior |
| :--- | :--- | :--- |
| `VALIDATION_TITLE_EMPTY` | Inline error on Title `AppTextField` | `"Enter a habit name."` Focuses Title field. |
| `VALIDATION_TITLE_TOO_LONG` | Inline error on Title `AppTextField` | `"Habit name must be 80 characters or fewer."` |
| `VALIDATION_NOTE_TOO_LONG` | Inline error on Note `AppTextField` | `"Note must be 240 characters or fewer."` |
| `VALIDATION_WEEKDAYS_EMPTY` | Inline error below Weekday chips | `"Choose at least one day of the week."` |
| `VALIDATION_WEEKDAYS_INVALID` | Inline error below Weekday chips | `"Choose valid days of the week (Monday through Sunday)."` |
| `VALIDATION_REMINDER_TIME_INVALID` | Inline error inside Reminder card | `"Choose a valid reminder time."` |
| `VALIDATION_FUTURE_DATE_NOT_ALLOWED` | Disabled calendar cells + fallback `SnackBar` | `"You can only log habits for today or past days."` |
| `VALIDATION_REORDER_INVALID` | Non-blocking `SnackBar` + state resync | `"Unable to save the new order. Please try again."` |
| `HABIT_NOT_FOUND` | Full-pane `AppEmptyStateCard` on `/habits/:habitId` or `/habits/:habitId/edit` | Title: `"Habit not found"`. Body: `"This habit could not be found."` Primary CTA: `"Back to Today"` (`context.go(Routes.home)`). |
| `HABIT_ARCHIVED_COMPLETION_DISALLOWED` | Disabled toggle + read-only banner on `/habits/:habitId` (fallback `SnackBar`) | `"Restore this habit to update its check-ins."` |
| `STORAGE_CORRUPTED` | Full-screen non-destructive Recovery View (`AppErrorBanner` + actions) | Title: `"Couldn't read saved habits"`. Message: `"Your saved data on this device appears damaged. Nothing has been erased. Try reloading, or reset local data to start fresh (a local backup copy will be kept)."` Actions: `"Retry loading"` (`retryLoad()`) and `"Reset local data"` -> `showAppConfirmDialog(isDestructive: true)` -> `resetCorruptedStorage()`. |
| `STORAGE_CAPACITY_EXCEEDED` | Retryable `AppErrorBanner` or `SnackBar` | `"You have reached the maximum number of habits stored on this device. Delete unused archived habits to free space."` (Never displayed proactively in normal UI.) |
| `STORAGE_READ_FAILED` | Retryable `AppErrorBanner` | Title: `"Couldn't load your habits"`. Message: `"Could not load your habits right now. Please try again."` Action: `"Retry"`. |
| `STORAGE_WRITE_FAILED` | Non-blocking `SnackBar` (prior `HabitStoreSnapshot` stays intact) | `"Could not save your changes right now. Please try again."` |
| `NOTIFICATION_PERMISSION_DENIED` | Non-blocking inline warning box (Form / Detail) + optional `SnackBar` after save | `"Habit saved, but notifications are turned off. Enable notifications in device Settings, then check again."` Inline `"Check again"` & `"Dismiss"` actions. |
| `NOTIFICATION_UNSUPPORTED_PLATFORM` | Calm neutral inline info box inside Reminder section (Web / macOS) | `"Daily reminder notifications are delivered on iOS and Android. You can still configure and save your preferred reminder time here."` |
| `NOTIFICATION_SCHEDULE_FAILED` | Non-blocking `SnackBar` (habit save still succeeds!) | `"Habit saved, but the reminder could not be scheduled. Open Edit to try again."` |

---

## 4. Exhaustive Screen State Matrix

Every screen and interactive region explicitly specifies all five UX states:

| Screen / Region | 1. Initial / Loading | 2. Empty / First-Run | 3. Populated (Happy Path) | 4. Validation / Storage Error & Recovery | 5. Offline / Platform-Degraded |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Today (`/`)** | 1 summary `AppSkeletonCard(lineCount: 2, showAvatar: false)` + 3 habit `AppSkeletonCard(lineCount: 2, showAvatar: true)`. Never full-screen blocking spinner on toggle refresh. | **Brand-new:** `AppEmptyStateCard` (`"Start your daily rhythm"`, single CTA `"Create a habit"` -> `/habits/new`). **All archived:** `AppEmptyStateCard` with `"Create a habit"` + `"View archived habits"`. | `DailyProgressSummary` card (`LinearProgressIndicator.semanticsValue` `"0"`–`"100"` or `"Rest day"`), flat reorderable scheduled habits list (trailing drag handles + AppBar toggle for `Move up`/`Move down`) with instant check-in (no `"Done"` chip) + auto-dismissing `"Undo"` `SnackBar` (`persist: false`, `4s`), collapsed `"Not scheduled today"` section for bonus check-ins. | **`STORAGE_CORRUPTED`:** Non-destructive Recovery View (`Retry loading` + confirmed `Reset local data`). **`STORAGE_READ_FAILED`:** Retryable `AppErrorBanner`. **`STORAGE_WRITE_FAILED`:** Prior snapshot stays intact + `SnackBar`. | Strictly local-first by design: **zero** offline/local-only banners in normal operation. App works identically offline with zero degraded checklist features. |
| **History & Streaks (`/history`)** | Summary metric `AppSkeletonCard` + calendar block `AppSkeletonCard(lineCount: 5, showAvatar: false)`. | When 0 active habits exist: `AppEmptyStateCard` (`Icons.calendar_month_outlined`, `"Your history starts today"`, `"Add a habit and check in to see streaks and monthly progress here."`, CTA `"Create a habit"` -> `/habits/new`). | Habit filter chips, 3 streak/rate summary cards, synced 7-day strip + Monday-first monthly calendar (`< Prev` / `Next >` clamped at current month), interactive Day Summary with retroactive check-in toggles (`date <= today`) and auto-dismissing Undo `SnackBar` (`persist: false`, `4s`). | **`STORAGE_CORRUPTED` / `STORAGE_READ_FAILED`:** Same recovery/retryable `AppErrorBanner`. **`VALIDATION_FUTURE_DATE_NOT_ALLOWED`:** Future cells disabled; fallback `SnackBar`. **`STORAGE_WRITE_FAILED`:** Prior state preserved + `SnackBar`. | Fully functional offline using on-device monthly completion shards (`dh_v1_completions_YYYY_MM`). Zero offline warning chrome. |
| **Manage Habits (`/manage`)** | Segment header + 4 `AppSkeletonCard(lineCount: 2, showAvatar: false)` rows. | **Active empty:** `AppEmptyStateCard` (`"No active habits yet"`, CTA `"Create a habit"`). **Archived empty:** `AppEmptyStateCard` (`"No archived habits"`, `"Archived habits stay tucked away here with their full history."`, no error tone). **Search empty:** `AppEmptyStateCard` (`"No matching habits"`, `"Try a different keyword or clear your search."`, CTA `"Clear search"`). | Active/Archived segment chips (`?filter=`), `AppSearchBar`, drag handles + accessible `Move up`/`Move down` buttons (disabled with `"Clear search to reorder"` during search), Edit/Archive (with auto-dismissing Undo), Restore (`unarchiveHabit`), and `showAppConfirmDialog(isDestructive: true)` Delete permanently. | **`STORAGE_CORRUPTED` / `STORAGE_READ_FAILED`:** Non-destructive Recovery View or retryable `AppErrorBanner`. **`VALIDATION_REORDER_INVALID` / `STORAGE_WRITE_FAILED`:** Prior list order/state preserved + `SnackBar`. | Fully functional offline. Reordering, archiving, restoring, and deleting persist locally and reconcile local notifications on mobile (or no-op gracefully on Web/macOS). |
| **Habit Detail (`/habits/:habitId`)** | Metadata `AppSkeletonCard` + 2×2 metric skeletons + calendar skeleton. | N/A for valid habits (a brand-new habit with 0 completions shows `0 days` current/best streak, `0` total check-ins, and calendar cells marked `beforeCreated`/`pending` with calm hint `"Tap today to log your first check-in"`). | Full title/note/schedule/reminder summary, 4 streak/rate tiles, 7-day strip, interactive monthly calendar (retroactive check-in toggles when active; read-only calendar + `"Restore habit"` warning banner when archived). | **`HABIT_NOT_FOUND`:** Calm `AppEmptyStateCard` (`"Habit not found"`, CTA `"Back to Today"`). **`HABIT_ARCHIVED_COMPLETION_DISALLOWED`:** Toggle disabled + banner. **`STORAGE_WRITE_FAILED`:** Prior cell state preserved + `SnackBar`. | If reminder is configured: shows calm `"iOS & Android only"` metadata note on Web/macOS (`NOTIFICATION_UNSUPPORTED_PLATFORM`), or `"Notifications off in Settings"` warning badge on mobile when `NOTIFICATION_PERMISSION_DENIED`. |
| **Create / Edit Habit (`/habits/new`, `/habits/:habitId/edit`)** | **Create:** Instantaneous (no skeleton). **Edit:** Brief form `AppSkeletonCard` while hydrating existing habit by `:habitId`. | **Create:** Blank title/note, `Every day`, Reminder `Off` (default picker `8:00 AM`). **Edit:** Hydrated with persisted values. | Smooth validation, weekday multi-select chips, localized time picker preserving draft time across off/on toggle, `AppButton(isLoading: true)` during save, returns to caller on success. | Field-level inline errors (`VALIDATION_TITLE_EMPTY`, `VALIDATION_TITLE_TOO_LONG`, `VALIDATION_NOTE_TOO_LONG`, `VALIDATION_WEEKDAYS_EMPTY`, `VALIDATION_WEEKDAYS_INVALID`, `VALIDATION_REMINDER_TIME_INVALID`). `HABIT_NOT_FOUND` on invalid edit ID. `STORAGE_CAPACITY_EXCEEDED` / `STORAGE_WRITE_FAILED` via inline `AppErrorBanner`. | **Reminder Degradation:** `NOTIFICATION_UNSUPPORTED_PLATFORM` (Web/macOS) -> calm neutral info box; `NOTIFICATION_PERMISSION_DENIED` (iOS/Android) -> inline warning box with `"Check again"` & `"Dismiss"` buttons; `NOTIFICATION_SCHEDULE_FAILED` -> habit still saves + non-blocking `SnackBar`. |

---

## 5. Responsive Layout & Breakpoints

All screens obey the three Material 3 window size classes with `LayoutBuilder` and safe-area insets:

| Breakpoint | Navigation Shell (`AppAdaptiveScaffold`) | Today (`/`) & Manage (`/manage`) | History (`/history`) & Habit Detail (`/habits/:habitId`) | Create / Edit Habit Form |
| :--- | :--- | :--- | :--- | :--- |
| **Compact (`< 600px`)** *(Mobile Portrait, down to `320px`)* | Bottom `NavigationBar` (`Today`, `History`, `Manage`); primary `+ New habit` FAB anchored bottom-end (clear of bottom nav & `SnackBar`). | Single-column scroll view with `16dp` (`spacingUnit * 1.75`) horizontal padding (`12dp` on `< 360px`). Habit action buttons wrap onto a clean secondary row if text scale >= `150%`. | Single-column scroll: Metrics (2×2 grid on Detail, wrapping cards on History) -> 7-Day Strip -> Monthly Calendar (`12dp` horizontal padding on `< 360px` so 7 columns never overflow) -> Selected Day Summary stacked below. | Full-screen scrollable form with safe-area sticky bottom action bar; keyboard pushes fields cleanly above soft keyboard (`MediaQuery.viewInsetsOf(context)`). |
| **Medium (`600px – 839px`)** *(Tablet Portrait / Foldable)* | Left `NavigationRail` (`labelType: NavigationRailLabelType.all`) with top leading `+` FAB + `1px` `scheme.outlineVariant` vertical divider. | Centered single reading column constrained to `maxWidth: 680dp` (`24dp` horizontal margin) for comfortable eye scan length. | Centered column (`maxWidth: 720dp`): 3-up horizontal metric strip on History / 2×2 or 4-up on Detail; calendar cells expand generously (`>= 52x52dp`); Day Summary stacked below calendar. | Centered form surface (`maxWidth: 600dp`) on `scheme.surface` with `24dp` padding and inline Save/Cancel row. |
| **Expanded (`>= 840px`)** *(Desktop / Wide Web / Tablet Landscape)* | Persistent left `NavigationRail` (`extended: width >= 1024`, labeled `840–1023px`) with top `"New habit"` button. | Centered comfortable column (`maxWidth: 760dp`) so wide rows don't stretch check-in buttons and titles across huge monitors; explicit `Move up` / `Move down` keyboard buttons remain accessible alongside drag handles. | **Master-Detail Split (2-Pane):** **History:** Left pane (`flex: 6`, `maxWidth: 540dp`) holds Filter + Metrics + 7-Day Strip + Monthly Calendar; Right pane (`flex: 5`) pins Selected Day Summary with independent scroll. **Habit Detail:** Left pane holds Metadata + 2×2 Streak Stats; Right pane holds 7-Day Strip + Interactive Monthly Calendar. | Centered `AppCard` form container (`maxWidth: 640dp`) with generous whitespace and keyboard-friendly Save/Cancel footer. |

---

## 6. Design Tokens, Visual Hierarchy & Theme Parity (Light & Dark)

Every widget reads exclusively from `Theme.of(context).colorScheme`, `Theme.of(context).textTheme`, `AppDesignTokens.of(context)`, and `AppSemanticColors.of(context)` locked to **Nordic Calm** in [`docs/design-system.md`](../../design-system.md). **Zero hardcoded hex colors** are permitted in feature widgets.

### Semantic Token Mapping (Light & Dark Parity)
- **Page Canvas & Surfaces:**
  - Scaffold canvas: `scheme.surface` (`#F2F6F8` Light / `#11191E` Dark)
  - Primary habit/calendar/metric cards (`AppCard`): `scheme.surfaceContainerLow` (`0px` card border, `1dp` gentle tonal elevation)
  - Elevated progress hero card & navigation bar/rail: `scheme.surfaceContainer`
  - Filled inputs (`AppTextField`, `AppSearchBar`) & unchecked check-in interior: `scheme.surfaceContainerLowest`
  - Resting input borders, chip borders, unchecked checkbox rings, and active dividers: `scheme.outline` (`>= 3:1` WCAG 1.4.11; never `scheme.outlineVariant` on interactive controls)
  - Decorative non-interactive hairline dividers only: `scheme.outlineVariant`
- **Interactive & Status Roles:**
  - Primary check-in fill, active progress bar fill, primary buttons, selected weekday chips: `scheme.primary` / `scheme.onPrimary`
  - Progress bar track, active nav/chip containers, pending-today calendar highlight: `scheme.primaryContainer` / `scheme.onPrimaryContainer`
  - Streak counters & secondary metadata pills: `scheme.secondaryContainer` / `scheme.onSecondaryContainer`
  - Completed milestone badges & bonus check-in pills: `AppSemanticColors.successContainer` / `onSuccessContainer`
  - Permission-denied reminder banners & archived read-only notice: `AppSemanticColors.warningContainer` / `onWarningContainer`
  - Validation errors, missed-day calendar tint, `STORAGE_CORRUPTED` / `AppErrorBanner`, permanent delete button: `scheme.error` / `scheme.onError` and `scheme.errorContainer` / `scheme.onErrorContainer`

### Typography Hierarchy
- Screen titles & empty-state headers: `headlineSmall` (`24sp`, `w600`, `-0.1` tracking) / `titleLarge` (`22sp`, `w600`)
- Habit names, card headers, section headers: `titleMedium` (`16sp`, `w600`)
- Habit notes, form copy, recovery descriptions: `bodyLarge` (`16sp`, `w400`) / `bodyMedium` (`14sp`, `w400`)
- Metadata (reminder time, schedule summary): `bodyMedium` / `labelMedium` in `scheme.onSurfaceVariant` (`>= 4.5:1` contrast in both themes)
- Buttons, badges, streak counts, calendar day numbers: `labelLarge` (`14sp`, `w600`) / `labelMedium` (`12sp`, `w600`)

### Motion & Reduced-Motion Honor
- Micro-interactions (check-in fill/scale, chip selection, calendar cell selection): `tokens.motionFast` (`160ms`), `tokens.motionCurve` (`Curves.easeInOutCubic`).
- Layout/value transitions (`LinearProgressIndicator` tween, `"Not scheduled today"` expand/collapse): `tokens.motionStandard` (`240ms`), `tokens.motionCurve`.
- **Mandatory Reduced-Motion Gate:** Check `MediaQuery.disableAnimationsOf(context)` on every custom animation—when `true`, collapse duration to `Duration.zero` and perform instant state updates without spring/bounce motion.

---

## 7. Accessibility Checklist (WCAG 2.1 Level AA & Flutter Guardrails)

- **Custom Tap Target Semantics (`ExcludeSemantics` Placement):** Every custom interactive `InkWell` (habit check-in circle, calendar day cell, 7-day strip cell, custom card tap) **must** wrap `InkWell` inside `Semantics(container: true, button: true, label: ..., child: InkWell(..., child: ExcludeSemantics(child: ...)))`. Never wrap `InkWell` inside `Semantics(excludeSemantics: true)`, which strips `SemanticsAction.tap` and keyboard focus from TalkBack and VoiceOver.
- **No Nested Conflicting Buttons:** On Today, Manage, and History Day Summary cards, the check-in toggle button, the card body (`View details for <title>`), and reorder controls are distinct sibling interactive targets—never a clickable button nested inside an outer `InkWell` that swallows focus or confuses screen readers.
- **Numeric `LinearProgressIndicator.semanticsValue`:** Always pass integer string `'${summary.completionPercent}'` (`"0"`–`"100"`) to `LinearProgressIndicator.semanticsValue`, paired with `semanticsLabel: 'Daily habit completion progress'`. Never pass prose strings (which trip Flutter 3.50+ `material_ui` assertions).
- **Accessible Reordering (Zero Gesture Lock-In):** Both Today (`/`, via AppBar `"Reorder habits"` toggle) and Manage (`/manage`) provide explicit `Move up` and `Move down` `48x48dp` `AppIconButton` controls alongside `ReorderableListView` drag handles, with polite assistive announcements via `SemanticsService.sendAnnouncement(...)` (e.g., `"Moved 'Eat a healthy breakfast' to position 1 of 4"`).
- **Touch Target Minimums (`>= 48x48dp`):**
  - All `AppButton`, `AppIconButton`, check-in toggles, drag handles, weekday chips, `SwitchListTile`, and modal close buttons enforce `>= 48x48dp`.
  - Calendar day cells enforce `minHeight: 48dp` and expand to `>= 48x48dp` at `>= 360px` viewport widths (with reduced `12dp` outer margin on ultra-narrow `320px` viewports so all 7 columns remain cleanly tappable with zero horizontal overflow).
- **Semantic Headings & Live Regions:**
  - Mark screen titles and calendar month headers (`December 2026`) with `Semantics(header: true)`.
  - `AppErrorBanner`, inline form validation errors, and inline notification permission warning banners expose `Semantics(liveRegion: true, container: true)`.
- **Non-Color Cues & Contrast (`>= 4.5:1` text / `>= 3:1` UI):**
  - Every `HabitDayState` pairs color with a distinct icon/shape/border AND descriptive screen-reader label (e.g., `"Tuesday, December 1, completed"`, `"Monday, November 30, missed"`, `"Thursday, December 3, today, not yet completed"`, `"Sunday, November 29, rest day"`).
  - All resting interactive borders (inputs, chips, unchecked check circles, calendar focus rings) use `scheme.outline` or `scheme.primary` (`>= 3:1` verified in `theme_presets_test.dart`).
- **Keyboard Focus & Modal Restoration:**
  - Deterministic Tab order across shell rail/bar, filter chips, cards, and form fields.
  - Modals (`showAppConfirmDialog`, `showAppModalSheet`, `showTimePicker`) trap focus while open, dismiss cleanly on `Escape`, use `popOwnModalRoute` safely, and restore focus to their invoking button on close.
- **200% Text Scaling Reflow (at `320px` width):**
  - Zero `RenderFlex` overflows or truncated critical labels at `textScaleFactor: 2.0` (`MediaQuery.textScalerOf(context).scale(14) >= 22`).
  - Use `Wrap` for habit metadata chips, `AppKeyValueRow` (auto-stacks vertically), `AppStatusBadge` (multi-line safe), and responsive card action rows that move below card titles under high text scale.

---

## 8. Resolved Product Decisions

All architectural details are cross-aligned with [`contract.md`](./contract.md):

- [x] **Retroactive Past-Day Check-Ins:** **Confirmed editable.** Active habits allow toggling past dates (`date <= today`, `year >= 2000`) from History Day Summary and Habit Detail Calendar (future dates disabled; archived habits read-only until restored).
- [x] **Monday-First Calendar Grid:** **Confirmed `Mon–Sun`.** Monthly calendars display Monday-first columns aligned 1-to-1 with ISO weekdays (`1..7`) and the weekday picker chips.
- [x] **Clean First-Run Empty State (No Starter Chips):** **Confirmed no starter suggestion chips.** On first run, `/` displays `AppEmptyStateCard` (`"Start your daily rhythm"`) with a single `"Create a habit"` primary button opening a blank `/habits/new` form.
- [x] **Post-M1 Polish Amendment (`2026-12-03`):**
  - Auto-dismissing toasts (`SnackBar(persist: false, duration: const Duration(seconds: 4))`) across all screens.
  - Removed `HabitTimeOfDay` categorization/filtering/grouping (backward-compatible read tolerance for legacy `v1` `"timeOfDay"` JSON keys on device upgrade); default reminder picker time is `8:00 AM`.
  - Enabled direct Today home-screen reordering via always-visible subtle trailing drag handles (`ReorderableDragStartListener`) plus an AppBar `"Reorder habits"` toggle revealing accessible `Move up`/`Move down` buttons.
  - Removed the redundant `"Done"` status badge next to habit titles on Today cards.
- [x] **Interactive Notification `"Mark done"` Action (`2026-12-03`):** Android (`AndroidNotificationAction` + `ActionBroadcastReceiver`) and iOS (`DarwinNotificationCategory`) reminder notifications include a `"Mark done"` button that dismisses the notification and marks the habit done for today in the background without opening the app, syncing live into an open or resumed app via `HabitRepository.reload()`.
