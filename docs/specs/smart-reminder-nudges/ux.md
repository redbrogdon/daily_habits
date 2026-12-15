# UX Specification: Smart Reminder Nudges

- **Feature Slug:** `smart-reminder-nudges`
- **Status:** `Implemented & Merged (main)`
- **Target Clients:** `apps/mobile/` (`Flutter` — iOS & Android primary; macOS & Web for local testing)
- **Companion Contract:** [`contract.md`](./contract.md)
- **Locked Design System:** [`docs/design-system.md`](../../design-system.md) (`Nordic Calm` theme & `lib/ui/core/ui/` catalog)
- **Baseline Specs:** [`docs/specs/daily-habits-mvp/ux.md`](../daily-habits-mvp/ux.md), [`docs/specs/habit-skip-today/ux.md`](../habit-skip-today/ux.md)

---

## 1. Problem Statement & User Stories

### Primary User Goal
Turn Daily Habits' single-shot daily reminders into reliable, attention-grabbing habit nudges that genuinely help users follow through (such as taking medication or eating a healthy breakfast) without cluttering the calm in-app experience. When a scheduled reminder comes due, Daily Habits vibrates and re-nudges every 5 minutes until the user resolves the habit (`Done` or `Skipped`), taps `Snooze` (pausing for 30 minutes before resuming), or local midnight arrives—while keeping all Snooze controls strictly inside the OS notification action bar and surfacing Android exact-alarm setup calmly only when needed.

### User Stories & Acceptance Criteria

- **US-1 (Persistent 5-Minute Nudges Until Resolved or Midnight):** As a user who sometimes misses or swipes away a first alert, I want unresolved habit reminders to keep nudging me every 5 minutes until I act or the day ends so that important routines never slip through the cracks.
  - *Given* an active habit scheduled for today has a reminder at `8:00 AM` and is still `pending` at `8:00 AM`, *When* `8:00 AM` arrives, *Then* the initial notification fires with vibration/sound and heads-up alert (`habit.title` + note or default cue).
  - *Given* the habit remains `pending` after `8:00 AM` (even if the user swiped/dismissed the `8:00 AM` notification from the shade), *When* 5 minutes elapse (`8:05 AM`, `8:10 AM`, ...), *Then* a fresh follow-up nudge fires every 5 minutes with vibration and heads-up delivery (updating/reusing the habit's single notification slot so the shade never stacks duplicate alerts) until resolved, snoozed, or end of the local calendar day (`23:59`).
  - *Given* the user resolves the habit *before* its scheduled reminder time (e.g., marks it Done or Skipped at `7:45 AM` for an `8:00 AM` reminder), *When* `8:00 AM` arrives, *Then* **no** initial notification or 5-minute nudges fire today; the next scheduled day's base reminder remains armed.
  - *Given* a habit is still `pending` when local midnight (`00:00`) arrives, *When* the calendar day rolls over, *Then* all 5-minute nudging for yesterday stops cleanly (yesterday naturally counts as missed in streaks and History), and the next scheduled day's base reminder fires on schedule.

- **US-2 (30-Minute Notification Snooze):** As a user who is busy when a reminder buzzes, I want to tap `"Snooze"` right on the notification so that reminders pause for 30 minutes and then pick back up automatically.
  - *Given* a habit reminder or 5-minute nudge is visible on Android or iOS, *When* the user taps **`"Snooze"`** (`kNotificationActionSnooze = 'snooze_30m'`), *Then* the notification dismisses silently without opening the app, no nudges fire for 30 minutes (`now + 30 min`), and the habit remains `pending` in-app with zero visual changes on Today.
  - *Given* a 30-minute snooze expires at `snoozeUntil` (still on the same local calendar day `<= 23:59`) and the habit is still `pending`, *When* `snoozeUntil` arrives, *Then* a post-snooze reminder fires with vibration and heads-up alert (`"Snooze ended · <note>"` or `"Snooze ended — time for your habit check-in."`) and resumes the every-5-minute nudge cadence until resolved, snoozed again, or `23:59`.
  - *Given* the user taps `"Snooze"` late in the evening such that `now + 30 min` crosses local midnight (e.g., snoozing at `11:40 PM`), *When* the snooze executes, *Then* nagging stops cleanly for the rest of today and resumes at the next scheduled day's base reminder time.
  - *Given* a habit is currently snoozed and the user resolves it inside the app (`Done` or `Skipped`) before `snoozeUntil`, *When* the resolution persists, *Then* the pending snooze trigger is immediately cancelled so no post-snooze alert fires.

- **US-3 (Exact 3-Button Notification Action Bar, Instant Resolution Sync & Zero Today Clutter):** As a user managing habits from the lock screen or in-app, I want concise `"Done"`, `"Skipped"`, and `"Snooze"` notification actions and an uncluttered Today checklist.
  - *Given* any habit reminder, 5-minute nudge, or post-snooze notification is delivered on Android or iOS, *When* the notification action bar expands, *Then* exactly three non-UI background actions appear in order: **`"Done"`** (`'mark_done'`), **`"Skipped"`** (`'skip_today'`), and **`"Snooze"`** (`'snooze_30m'`). Tapping the notification body still opens `/habits/:habitId` and dismisses the notification without resolving the habit.
  - *Given* the user taps `"Done"` or `"Skipped"` on a notification while the app is killed, backgrounded, or foregrounded, *When* the action executes, *Then* the active notification cancels immediately, all 5-minute nudges and any active snooze for today stop immediately, and opening/resuming the app reflects the resolved status cleanly with zero loading-skeleton flicker.
  - *Given* the user resolves a habit in-app (Today check-in/skip toggle, History Day Summary, Habit Detail calendar tap, archive, delete, or schedule edit removing today), *When* the mutation succeeds, *Then* any active notification, pending 5-minute nudges, and active snooze for today cancel immediately.
  - *Given* the user taps `"Undo"` or unchecks/unskips a resolved habit back to `pending` today, *When* the habit's scheduled reminder time has not passed yet today, *Then* today's base reminder re-arms; *When* its scheduled reminder time has already passed today (before `23:59`), *Then* 5-minute nudging resumes starting at `now + 5 min` (`rearmIfPastToday: true`). By contrast, creating a brand-new habit or editing a reminder to an already-passed time today (`rearmIfPastToday: false`) schedules cleanly for the next scheduled day without buzzing 5 minutes later.
  - *Given* any habit is snoozed or nudging, *When* the user views Today (`/`), *Then* **zero** `"Snoozed until ..."` pills, countdowns, or in-app Snooze buttons are rendered anywhere on Today (or any other screen).

- **US-4 (Noticeable Vibration, High-Priority Delivery & iOS Capability Transparency):** As a mobile user whose phone is often on vibrate, I want every scheduled reminder and 5-minute nudge to vibrate clearly and appear promptly—and on iOS, honest plain-language expectations about system limits.
  - *Given* Daily Habits initializes on Android, *When* notification channels are configured, *Then* channel `daily_habits_reminders_v2` (`"Habit Reminders"`) is created with `Importance.high`, sound enabled, explicit `enableVibration: true` with crisp double-pulse pattern `[0, 250, 150, 250]` ms, and `onlyAlertOnce: false` (legacy `daily_habits_reminders` channel is deleted), so every 5-minute nudge vibrates and presents a heads-up alert while reusing 1 notification slot per habit.
  - *Given* a reminder delivers on iOS, *When* the notification fires, *Then* it presents with `presentAlert`, `presentBanner`, `presentSound`, and `presentList`.
  - *Given* a user enables a reminder on iOS in Create/Edit Habit, *When* `_ReminderSectionCard` renders with notifications granted, *Then* calm helper text transparently notes that iOS may limit follow-up nudges when many reminders are active (reflecting Apple's 64-pending-notification cap without technical jargon).

- **US-5 (Calm, Contextual Android Exact-Alarm Permission UX):** As an Android 12+ user enabling reminders, I want a gentle, contextual way to grant exact-alarm timing so 5-minute nudges and 30-minute snoozes arrive on time—without being nagged on first launch or blocked if I prefer flexible timing.
  - *Given* a user opens Daily Habits for the first time or has no reminders enabled, *When* navigating the app, *Then* no exact-alarm permission prompt or banner is ever shown.
  - *Given* an Android 12+ user has standard notifications granted (`NotificationPermissionStatus.granted`) and exact alarms disabled (`ExactAlarmPermissionStatus.denied`), *When* viewing `_ReminderSectionCard` in Habit Form with `"Daily reminder"` toggled on, *Then* a calm inline `warningContainer` card explains that Android may delay 5-minute nudges and 30-minute snoozes unless exact alarms are allowed, offering `"Allow exact alarms"` (opens Android `"Alarms & reminders"` settings) and `"Dismiss"`.
  - *Given* the same Android 12+ user views an active habit with a reminder on `/habits/:habitId`, *When* `_HabitOverviewCard` renders, *Then* the Reminder row shows `"<time> daily · Flexible timing"` with a `"Flexible timing"` warning `AppStatusBadge`, plus a compact inline note and `"Allow exact alarms"` button below the metadata rows.
  - *Given* the user taps `"Allow exact alarms"`, toggles exact alarms on in Android Settings, and returns to Daily Habits (`AppLifecycleState.resumed`), *When* the app resumes, *Then* exact-alarm status re-checks automatically, schedules upgrade immediately from inexact fallback (`setAndAllowWhileIdle`) to exact timing, and the warning banner/badge clears without requiring manual refresh.
  - *Given* the user declines exact alarms or taps `"Dismiss"` and saves the habit, *When* saving completes, *Then* the habit saves cleanly with inexact fallback scheduling and **no** noisy SnackBar warning on save.
  - *Given* standard OS notifications are denied (`NotificationPermissionStatus.denied`), *When* `_ReminderSectionCard` or `_HabitOverviewCard` renders on Android, *Then* only the existing standard `"Notifications are turned off"` guidance is shown—never stacking two warning banners.

- **US-6 (Accessible, Nordic Calm & Reflow-Safe Presentation):** As a user relying on TalkBack/VoiceOver, keyboard navigation, dark mode, reduced motion, or `200%` text scaling on a `320px` viewport, I want exact-alarm guidance and reminder controls to remain fully readable, reachable, and overflow-free.
  - *Given* `_ReminderSectionCard` or `_HabitOverviewCard` displays the exact-alarm warning card at `320px` width and `200%` text scale, *When* the screen renders, *Then* text wraps cleanly, `"Allow exact alarms"` and `"Dismiss"` buttons wrap via `Wrap` with `>= 48x48dp` hit targets, contrast meets `>= 4.5:1` (`>= 3:1` borders) in both Light and Dark modes, and zero `RenderFlex` overflow occurs.

---

## 2. Information Architecture & Routing

This feature introduces **zero new routes** and **zero changes to `TodayScreen` (`/`) or `HistoryScreen` (`/history`) visual layouts**. All UI updates live inside existing reminder surfaces and the OS notification shade:

| Screen / Surface | Route Constant / Entrypoint | Auth Guard | Smart-Reminder-Nudges UX Role | Back / Exit Behavior |
| :--- | :--- | :--- | :--- | :--- |
| **OS Reminder Notification** | Android channel `daily_habits_reminders_v2` / iOS category `daily_habits_reminder` | OS Notification Shade (iOS & Android) | Fires `initial`, `nudge` (+5m), and `postSnooze` (+30m) alerts with high-priority vibration/sound; exposes 3 non-UI actions in exact order: `"Done"`, `"Skipped"`, `"Snooze"`. Body tap opens `/habits/:habitId` without resolving. | Action tap dismisses notification silently; body tap opens Habit Detail. |
| **Create / Edit Habit** | `Routes.habitNew` = `/habits/new`, `Routes.habitEditPattern` = `/habits/:habitId/edit` | None (Offline Local-Only) | Updates `_ReminderSectionCard` helper copy for 5-minute nudging + iOS budget note; adds calm contextual Android exact-alarm inline warning card (`Allow exact alarms` + `Dismiss`) when `permissionStatus == granted && exactAlarmStatus == denied`; auto-rechecks on `AppLifecycleState.resumed`. | Unchanged (dirty-form confirm dialog). |
| **Habit Detail** | `Routes.habitDetailPattern` = `/habits/:habitId` | None (Offline Local-Only) | Updates `_HabitOverviewCard` Reminder row with `"Flexible timing"` `AppStatusBadge` + compact inline `"Allow exact alarms"` CTA on Android when active, reminder set, notifications granted, and exact alarms denied; auto-rechecks on `AppLifecycleState.resumed`. Tapping today's cell resolves/re-arms reminders cleanly. | Unchanged (pops to caller or `/`). |
| **Today Checklist** | `Routes.home` = `/` | None (Offline Local-Only) | **Zero UI changes** (no Snooze pills or in-app Snooze buttons). Checking/skipping immediately cancels active notification/nudges/snooze; Undo back to `pending` re-arms today's reminder or resumes +5m nudging if past reminder time. Background notification actions replay silently on launch/resume. | Unchanged (root tab). |
| **History & Manage** | `Routes.history` = `/history`, `Routes.manage` = `/manage` | None (Offline Local-Only) | **Zero UI changes.** Toggling today in History Day Summary, archiving, restoring, or deleting in Manage syncs/cancels active nudges and snoozes immediately. | Unchanged. |

### Daily Habit Reminder Lifecycle State Machine

```mermaid
stateDiagram-v2
    [*] --> armed_initial: "Scheduled day & reminder time in future"
    armed_initial --> resolved_today: "Resolved in-app before reminder time (Done / Skipped)"
    armed_initial --> nudging_5m: "Base reminder fires (initial body + vibrate)"
    nudging_5m --> nudging_5m: "+5 min elapsed & still pending (nudge body + vibrate; even if dismissed)"
    nudging_5m --> snoozed_30m: "Tap 'Snooze' & now+30m <= 23:59"
    nudging_5m --> midnight_cutoff: "Tap 'Snooze' & now+30m crosses 00:00"
    snoozed_30m --> nudging_5m: "30 min expires <= 23:59 (postSnooze body + vibrate, then +5m nudges)"
    snoozed_30m --> resolved_today: "Resolved in-app before snooze expires (cancels snooze)"
    nudging_5m --> resolved_today: "Tap 'Done' / 'Skipped' or resolve in-app (cancels active notification & nudges)"
    resolved_today --> armed_initial: "Undo/revert to pending while base time is still in future today"
    resolved_today --> nudging_5m: "Undo/revert to pending after base time passed today (+5m, rearmIfPastToday)"
    nudging_5m --> midnight_cutoff: "Local midnight 00:00 reached (stop nagging; yesterday counts as missed)"
    resolved_today --> [*]: "Next scheduled day armed"
    midnight_cutoff --> [*]: "Next scheduled day armed"
```

---

## 3. Notification Blueprints, Screen Updates & Error Mapping

### 3.1 Notification Delivery, Vibration & Copy Matrix

All three trigger variants (`ReminderTriggerKind { initial, nudge, postSnooze }`) share the exact same title (`habit.title`), 3-button action bar, and single-slot notification ID per habit so the shade never piles up duplicate notifications while every alert still grabs attention:

| Trigger Kind (`ReminderTriggerKind`) | When It Fires | Notification Title | Body When `habit.note.isNotEmpty` | Default Body When `habit.note.isEmpty` |
| :--- | :--- | :--- | :--- | :--- |
| **`initial`** | Scheduled reminder wall-clock time on an active scheduled day (only if habit is still `pending` today) | `habit.title` | `habit.note` | `'Time for your habit check-in.'` (`kDefaultReminderBody`) |
| **`nudge`** | Every `5` minutes (`kNudgeIntervalMinutes = 5`) after `initial` or `postSnooze` until resolved, snoozed, or `23:59` (including when reverted to `pending` after base time passed today) | `habit.title` | `'Still due · ${habit.note}'` | `'Still due — mark done, skip, or snooze 30 min.'` (`kDefaultNudgeReminderBody`) |
| **`postSnooze`** | `30` minutes (`kSnoozeDurationMinutes = 30`) after tapping `"Snooze"`, provided `snoozeUntil` falls on the same local calendar day (`<= 23:59`) and habit is still `pending` | `habit.title` | `'Snooze ended · ${habit.note}'` | `'Snooze ended — time for your habit check-in.'` (`kDefaultPostSnoozeReminderBody`) |

#### Platform Alerting & Channel Specification
- **Android (`daily_habits_reminders_v2`):**
  - Upgrades from legacy `daily_habits_reminders` (deleted on init so users do not see duplicate channels in Android Notification Settings).
  - Channel name: `'Habit Reminders'`
  - Channel description: `'Daily reminders and 5-minute follow-up nudges until completed, skipped, or snoozed.'`
  - Importance & Priority: `Importance.high` / `Priority.high` (enables heads-up banners and wake/lock-screen visibility).
  - Vibration & Sound: `VIBRATE` manifest permission, `enableVibration: true`, crisp double-pulse pattern `[0, 250, 150, 250]` ms, default notification sound enabled, and `onlyAlertOnce: false` with fresh re-post on the habit's single notification ID so every 5-minute nudge vibrates and pops cleanly without stacking multiple rows in the shade.
  - Scheduling Engine: Native Kotlin self-chaining `AlarmManager` engine (1 pending alarm per habit, unlimited 5-minute nudges until `23:59`; uses exact alarms when `ExactAlarmPermissionStatus.granted` and falls back gracefully to `setAndAllowWhileIdle` when `denied`).
- **iOS (`UNUserNotificationCenter`):**
  - Presentation options: `presentAlert: true`, `presentBanner: true`, `presentSound: true`, `presentList: true` (default alert sound + system haptics/vibration).
  - 64-Notification System Cap: Allocates base scheduled triggers first and divides remaining pending notification slots fairly across unresolved scheduled habits for 5-minute follow-up nudges (`initial` + `nudge`, or `postSnooze` + `nudge` after Snooze), refreshed on app open, resume, resolution, and Snooze.

---

### 3.2 Notification Action Bar & Resolution Sync Rules

Every delivered reminder notification exposes **exactly 3 non-UI background actions** in this exact order:

| Position | Action Label | Wire ID Constant | Android Flags | iOS Action Type | Effect |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **1** | **`"Done"`** | `kNotificationActionMarkDone = 'mark_done'` | `showsUserInterface: false, cancelNotification: true` | `DarwinNotificationAction.plain` (non-foreground) | Marks habit `completed` for `LocalDate.today()`, cancels active notification + all today's 5-min nudges + any snooze, arms next scheduled day. |
| **2** | **`"Skipped"`** | `kNotificationActionSkipToday = 'skip_today'` | `showsUserInterface: false, cancelNotification: true` | `DarwinNotificationAction.plain` (non-foreground) | Marks scheduled habit `skipped` for `LocalDate.today()` (atomically clearing completion if set), cancels active notification + all today's 5-min nudges + any snooze, arms next scheduled day. |
| **3** | **`"Snooze"`** | `kNotificationActionSnooze = 'snooze_30m'` | `showsUserInterface: false, cancelNotification: true` | `DarwinNotificationAction.plain` (non-foreground) | Cancels active notification and pauses nudges for `30` minutes (`now + 30 min`). If `snoozeUntil <= 23:59` today, schedules `postSnooze` at `snoozeUntil` followed by 5-minute nudges; if `snoozeUntil` crosses midnight, stops nagging today and arms next scheduled day. Leaves `HabitTodayStatus` as `pending`. |

- **Notification Body Tap:** Dismisses the tapped notification and routes to `/habits/:habitId` without changing the habit's `pending` status (so if the user backs out without resolving it, the 5-minute nudge cadence continues normally).
- **Silent Replay & Zero-Flicker Sync:** On Android, the native receiver executes `Done`/`Skipped`/`Snooze` immediately (`<10ms`) and records durable pending actions replayed silently into `HabitRepository` on app launch/resume so Today, History, and Habit Detail display the updated status with zero loading-skeleton flicker. On iOS, background isolate execution updates `HabitRepository` and signals foreground via `NotificationActionBridge`.
- **Undo / Revert vs. Create / Edit Semantics:**
  - Reverting a habit from `completed` or `skipped` back to `pending` today (`Undo`, uncheck, or unskip) calls `syncHabit(..., rearmIfPastToday: true)`: if `now < baseToday`, re-arms today's `initial` reminder; if `now >= baseToday` and `now + 5 min` is still today (`< 00:00`), resumes 5-minute nudging starting at `now + 5 min`.
  - Creating a new habit or editing an existing habit's reminder to a time that already passed today uses `rearmIfPastToday: false` and schedules cleanly for the **next scheduled day** so evening setup never triggers an unexpected nudge 5 minutes later.

---

### 3.3 Strict Zero-Change Guard on Today (`/`) & History (`/history`)

- **Explicit Prohibition:** Do **not** add `"Snoozed until ..."` chips, countdown timers, active-nudge badges, or in-app Snooze buttons to `_TodayHabitCard`, `_DailyProgressCard`, `/history`, or `/manage`.
- Existing Today `_ReminderPill` continues displaying solely the habit's configured base reminder clock (e.g., `8:00 AM`).
- All Snooze interaction remains exclusively in the OS notification action bar per locked product decision **A3**.

---

### 3.4 Screen Blueprint: Habit Form `_ReminderSectionCard` (`/habits/new`, `/habits/:habitId/edit`)

All existing controls (`SwitchListTile` for `"Daily reminder"`, `AppButton` time picker `'$formattedClock — Change time'`, inline validation error) remain intact. Below the time picker (only when `viewModel.reminderEnabled == true`), the contextual permission & cadence region switches deterministically on `viewModel.permissionStatus` and `viewModel.exactAlarmStatus` (zero raw `Platform` checks in widget code):

| `permissionStatus` | `exactAlarmStatus` | Dismissed Flag | Rendered Widget & Exact Copy |
| :--- | :--- | :--- | :--- |
| **`unsupported`** (Web / macOS) | `notApplicable` | N/A | **Reminder UI hidden completely** (`_ReminderSectionCard` omitted on Habit Form; any pre-existing `habit.reminder` field is preserved untouched on Edit). |
| **`denied`** (iOS / Android) | Any *(standard permission takes strict priority; never stack two warning banners)* | `permissionBannerDismissed == false` | Existing `warningContainer` box (`Icons.notifications_off_outlined`, `1px` `scheme.outline`, `liveRegion: true`): `"Notifications are turned off for Daily Habits in device Settings. Your reminder time will still be saved—turn notifications on in Settings to receive alerts."` + `'Check again'` (`outline`) & `'Dismiss'` (`ghost`). |
| **`denied`** (iOS / Android) | Any | `permissionBannerDismissed == true` | Muted `bodySmall` (`scheme.onSurfaceVariant`): `"Notifications are turned off in Settings. Turn them on to receive 5-minute nudges."` |
| **`notDetermined`** | Any | N/A | Muted `bodySmall` (`scheme.onSurfaceVariant`): `"Nudges every 5 minutes until done, skipped, snoozed, or midnight."` |
| **`granted`** | **`granted`** (Android exact alarms permitted) | N/A | Muted `bodySmall` (`scheme.onSurfaceVariant`): `"Vibrates and nudges every 5 minutes until done, skipped, snoozed, or midnight."` |
| **`granted`** | **`denied`** (Android 12+ exact alarms off) | `exactAlarmBannerDismissed == false` | Calm inline tonal warning box (`AppSemanticColors.warningContainer` / `onWarningContainer`, `tokens.radiusSm`, `1px` `scheme.outline`, `Semantics(liveRegion: true, container: true)`):<br>• Leading icon: `Icons.schedule_outlined` (`18dp`, `onWarningContainer`)<br>• Body (`bodySmall`, `onWarningContainer`): `"Reminders will still fire, but Android may delay 5-minute nudges and 30-minute snoozes unless exact alarms are allowed."`<br>• Action `Wrap` (`spacing: tokens.spacingUnit`, `runSpacing: tokens.spacingUnit * 0.75`):<br>&nbsp;&nbsp;1. `AppButton(label: 'Allow exact alarms', variant: AppButtonVariant.outline)` -> calls `viewModel.requestExactAlarmPermission()` (opens Android `Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM`)<br>&nbsp;&nbsp;2. `AppButton(label: 'Dismiss', variant: AppButtonVariant.ghost)` -> calls `viewModel.dismissExactAlarmBanner()` |
| **`granted`** | **`denied`** (Android 12+ exact alarms off) | `exactAlarmBannerDismissed == true` | Muted `bodySmall` (`scheme.onSurfaceVariant`): `"Using flexible timing — 5-minute nudges and snoozes may be delayed by Android."` |
| **`granted`** | **`notApplicable`** (iOS) | N/A | Muted `bodySmall` (`scheme.onSurfaceVariant`): `"Alerts and nudges every 5 minutes until done, skipped, snoozed, or midnight. iOS may limit follow-up nudges when many reminders are active."` |

- **Non-Blocking Save Policy:** Saving a habit when `exactAlarmStatus == denied` persists the habit and schedules the graceful `setAndAllowWhileIdle` fallback with `warning == null` (**zero** SnackBar nag on save). Standard `notificationPermissionDenied` retains its existing save SnackBar because zero notifications can fire when OS notifications are off.
- **Automatic Resume Refresh:** `HabitFormScreen` registers a `WidgetsBindingObserver` (alongside app-level resume handling) so when the user returns from Android `"Alarms & reminders"` Settings (`AppLifecycleState.resumed`), `viewModel.loadPermissionStatus()` automatically re-queries both `permissionStatus` and `exactAlarmStatus` and reconciles schedules immediately—clearing the warning box cleanly with zero extra taps.

---

### 3.5 Screen Blueprint: Habit Detail `_HabitOverviewCard` (`/habits/:habitId`)

Preserves the existing `_HabitOverviewCard` structure (`HabitIconBadge`, `headlineSmall` title, optional note, `outlineVariant` divider, and `Schedule` / `Reminder` / `Started` `AppKeyValueRow`s) with one targeted contextual addition for Android exact-alarm visibility:

- **Reminder `AppKeyValueRow` Values:**
  - `habit.reminder == null`: `value: 'Off'`, `trailing: null`.
  - `permissionStatus == denied`: `value: '$clock (Notifications off in Settings)'`, `trailing: AppStatusBadge(label: 'Off in Settings', tone: AppStatusTone.warning)` *(unchanged; takes priority over exact alarms)*.
  - `permissionStatus == unsupported`: **Omit the `Reminder` `AppKeyValueRow` completely** on Habit Detail (and omit `_ReminderPill` on Today and reminder time suffix on Manage).
  - `!habit.isArchived && permissionStatus == granted && exactAlarmStatus == denied`:
    - `value`: `habit.schedule.frequency == HabitFrequency.daily ? '$clock daily · Flexible timing' : '$clock on scheduled days · Flexible timing'`
    - `trailing`: `AppStatusBadge(label: 'Flexible timing', tone: AppStatusTone.warning)`
  - All other cases (`granted` + `granted`/`notApplicable`, `notDetermined`, or `habit.isArchived`): `value: '$clock daily'` or `'$clock on scheduled days'`, `trailing: null` *(unchanged)*.
- **Compact Inline Exact-Alarm Action Card (below `Started` row inside `_HabitOverviewCard`):**
  - Rendered **only** when `!habit.isArchived && habit.reminder != null && permissionStatus == NotificationPermissionStatus.granted && exactAlarmStatus == ExactAlarmPermissionStatus.denied`.
  - Styled identically to `_ReminderSectionCard`'s warning container (`AppSemanticColors.warningContainer` / `onWarningContainer`, `tokens.radiusSm`, `1px` `scheme.outline`, `Padding(all: tokens.spacingUnit * 1.25)`):
    - Row with `Icons.schedule_outlined` (`18dp`, `onWarningContainer`) + `Expanded` `Text` (`bodySmall`, `onWarningContainer`): `"Allow exact alarms for on-time 5-minute nudges and 30-minute snoozes."`
    - `SizedBox(height: tokens.spacingUnit)` + `AppButton(label: 'Allow exact alarms', variant: AppButtonVariant.outline)` calling `viewModel.requestExactAlarmPermission()`.
  - **Automatic Resume Refresh:** `HabitDetailScreen` listens for `AppLifecycleState.resumed` and calls `viewModel.recheckPermissionAndReconcile()`, so returning from Android Settings removes the `"Flexible timing"` badge and inline card immediately and upgrades schedules to exact timing.

---

### 3.6 Validation, Error Code & Storage Hygiene Mapping

This feature adds **zero new `DomainErrorCode` values** and makes **zero changes** to core `HabitRepository` storage keys (`dh_v1_habits`, `dh_v1_completions_YYYY_MM`, `dh_v1_settings`, `dh_v1_skips`):

| Condition / `DomainErrorCode` | UI Surface | User-Facing Copy & Recovery Behavior |
| :--- | :--- | :--- |
| `ExactAlarmPermissionStatus.denied` (Android 12+, notifications granted) | Inline `warningContainer` card in Habit Form (`_ReminderSectionCard`) + `"Flexible timing"` badge & inline CTA in Habit Detail (`_HabitOverviewCard`) — **never** a save SnackBar | Form: `"Reminders will still fire, but Android may delay 5-minute nudges and 30-minute snoozes unless exact alarms are allowed."` Detail: `"Allow exact alarms for on-time 5-minute nudges and 30-minute snoozes."` Graceful fallback to `setAndAllowWhileIdle`. |
| `NOTIFICATION_PERMISSION_DENIED` | Existing inline warning box in Form / `"Off in Settings"` badge in Detail + save SnackBar | Unchanged (`"Habit saved, but notifications are turned off. Enable notifications in device Settings, then check again."`). Suppresses exact-alarm card while denied. |
| `NOTIFICATION_UNSUPPORTED_PLATFORM` | Reminder UI hidden on Web & macOS (no `_ReminderSectionCard`, no Habit Detail Reminder row, no Today/Manage reminder chips) | No save SnackBar; reminders are a clean no-op on unsupported platforms. |
| `NOTIFICATION_SCHEDULE_FAILED` | Non-blocking save `SnackBar` (habit persistence still succeeds) | Unchanged (`"Habit saved, but the reminder could not be scheduled. Open Edit to try again."`). |
| `STORAGE_CORRUPTED` | Existing full-screen non-destructive `StorageCorruptedRecoveryView` | Unchanged. Any queued Android native background notification actions safely defer replay while corrupted so raw storage is never overwritten. |
| Corrupted ephemeral scheduler cache (`daily_habits_native_reminders` / `dh_v1_ios_reminder_snoozes`) | Silent internal fail-safe (zero user-facing error dialog) | Resets cache cleanly to empty and re-hydrates schedules on next `reconcileAll`. |

---

## 4. Exhaustive Screen State Matrix

Every affected surface explicitly defines all five UX states:

| Screen / Surface | 1. Initial / Loading | 2. Empty / First-Run | 3. Populated (Happy Path) | 4. Validation / Permission / Storage Error | 5. Offline / Platform-Degraded |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Habit Form `_ReminderSectionCard` (`/habits/new`, `/habits/:habitId/edit`)** | Edit mode renders existing `AppSkeletonCard` while hydrating; `permissionStatus` & `exactAlarmStatus` hydrate asynchronously without blocking inputs (`notDetermined` shows calm 5-min nudge copy until resolved). | New habit opens with `"Daily reminder"` **Off** (`8:00 AM` draft default); zero OS permission or exact-alarm prompts on open. | Toggling ON requests standard notification permission once if needed; shows localized clock button + platform-accurate 5-min nudge helper copy (`granted` Android, or iOS with 64-slot note); toggling Off preserves draft clock in session. | `NOTIFICATION_PERMISSION_DENIED` shows existing warning box (`Check again` / `Dismiss`) and hides exact-alarm box. `ExactAlarmPermissionStatus.denied` (with notifications granted) shows calm `warningContainer` box (`Allow exact alarms` / `Dismiss`), saves cleanly with inexact fallback and zero SnackBar nag, and auto-clears on resume when granted. `NOTIFICATION_SCHEDULE_FAILED` shows non-blocking SnackBar after saving. | 100% local on-device scheduling (works identically offline / airplane mode; zero offline banners). Web & macOS (`permissionStatus == unsupported`) **omit `_ReminderSectionCard` completely** while preserving any existing `habit.reminder` untouched on Edit. |
| **Habit Detail `_HabitOverviewCard` (`/habits/:habitId`)** | Existing `_HabitDetailLoadingSkeletons` (`overview`, `metrics`, `calendar`); permission & exact-alarm statuses load non-blockingly. | Unknown `:habitId` renders existing `HABIT_NOT_FOUND` `AppEmptyStateCard` (`"Back to Today"`). Reminder off displays `"Off"`. | Active habit with reminder and exact alarms granted (or iOS) shows clean `"<time> daily"` / `"<time> on scheduled days"`. Tapping today's cell marks Done and immediately cancels today's nudges/snooze; Undo back to `pending` re-arms today's reminder or resumes +5m nudging if past reminder time. | `NOTIFICATION_PERMISSION_DENIED` shows `"Off in Settings"` badge. Active habit on Android 12+ with notifications granted + `exactAlarmStatus == denied` shows `"Flexible timing"` warning badge and compact inline `"Allow exact alarms"` CTA (auto-clears on resume when granted). Archived habits stay read-only and omit the exact-alarm CTA. `STORAGE_CORRUPTED` shows recovery view. | Works 100% offline with zero offline banners. Web & macOS (`permissionStatus == unsupported`) **omit the `Reminder` row completely**. |
| **Today (`/`), History (`/history`), Manage (`/manage`)** | Existing skeleton cards unchanged; pending Android background notification actions replay silently into `HabitRepository` on launch/resume with zero loading-skeleton flicker. | Existing empty-state cards unchanged. | **Zero UI changes** (no Snooze pills or in-app Snooze buttons). Checking/skipping, editing schedule off today, archiving, or deleting immediately cancels active notification, 5-min nudges, and active snooze. Undo back to `pending` re-arms today's reminder or resumes +5m nudging. | Existing `STORAGE_CORRUPTED` / `STORAGE_READ_FAILED` / `STORAGE_WRITE_FAILED` handling unchanged; pending native actions defer cleanly if storage is corrupted. | Strictly local-first; works identically offline with zero offline or local-storage banners. |
| **OS Notification Shade (Android & iOS)** | Delivered on schedule by OS (`AlarmManager` native engine on Android; `UNUserNotificationCenter` on iOS). | N/A (reminders only fire for active scheduled habits with reminders enabled that are still `pending` today). | Fires `initial` at base time, `nudge` every 5 min (reusing 1 slot per habit, vibrating & popping each time), `postSnooze` at `now + 30 min` then `nudge` every 5 min, stopping at `00:00`. Action bar shows `"Done"`, `"Skipped"`, `"Snooze"` (all silent non-UI); body tap opens `/habits/:habitId`. | Action on deleted/archived/unscheduled habit or malformed payload safely no-ops without crashing. Android `ExactAlarmPermissionStatus.denied` gracefully degrades to `setAndAllowWhileIdle` (delayed nudges/snoozes rather than silence). iOS >64 pending triggers gracefully prioritizes base triggers first and divides remaining slots fairly for nudges. | 100% on-device; fires and handles `"Done"`, `"Skipped"`, and `"Snooze"` with airplane mode enabled. |

---

## 5. Responsive Layout & Breakpoints

Honors `AppAdaptiveScaffold` breakpoints (`< 600px`, `600px–839px`, `>= 840px`) and verifies exact wrapping down to **`320px` minimum viewport width at `200%` text scaling**:

- **Compact (`< 600px` — Mobile Portrait, including `320px` minimum width):**
  - **Habit Form (`_ReminderSectionCard`):** Exact-alarm warning box sits full-width inside the form card (`Padding` `1.25 * spacingUnit`). Icon (`18dp`) + `Expanded` body text wrap cleanly to any height; `"Allow exact alarms"` and `"Dismiss"` sit inside `Wrap(spacing: tokens.spacingUnit, runSpacing: tokens.spacingUnit * 0.75)` so they automatically stack vertically on `320px` viewports or at `200%` text scaling with zero clipping or `RenderFlex` overflow.
  - **Habit Detail (`_HabitOverviewCard`):** `AppKeyValueRow` already stacks label/value/trailing badge cleanly when width `< 260dp` or font scales to `200%` so `"<time> daily · Flexible timing"` + `"Flexible timing"` `AppStatusBadge` never collide. The compact inline exact-alarm card below `Started` spans card width with a full-wrapping `"Allow exact alarms"` button.
- **Medium (`600px – 839px` — Tablet / Foldable):**
  - Habit Form constrained to `maxWidth: 600dp` centered; `"Allow exact alarms"` and `"Dismiss"` render comfortably side-by-side inside `Wrap` (and still wrap cleanly at `200%` text scale).
  - Habit Detail constrained to `maxWidth: 720dp` centered single column.
- **Expanded (`>= 840px` — Desktop / Wide Web):**
  - Habit Form centered inside elevated `AppCard` (`maxWidth: 640dp`); Web/macOS platforms (`NotificationPermissionStatus.unsupported`) omit the reminder section completely (preserving any existing `habit.reminder` untouched on Edit).
  - Habit Detail keeps its existing `5:6` two-pane split (`overviewColumn` left, `calendarColumn` right); if run on wide Android tablets/foldables (`>= 840px`), the inline exact-alarm CTA wraps cleanly inside the left `overviewColumn`.

---

## 6. Design Tokens, Theme Parity (Light & Dark) & Motion

All visual elements reuse locked **Nordic Calm** tokens (`Theme.of(context).colorScheme`, `AppDesignTokens.of(context)`, `AppSemanticColors.of(context)`) and existing `lib/ui/core/ui/` catalog primitives (`AppCard`, `AppButton`, `AppStatusBadge`, `AppKeyValueRow`) with **zero hardcoded hex literals** and **zero new catalog primitives**:

- **Color Roles (Light & Dark WCAG 2.1 AA Verified):**
  - **Exact-Alarm Warning Container (Habit Form & Habit Detail):**
    - Fill: `AppSemanticColors.warningContainer` (`#F4E9CA` Light / `#423410` Dark)
    - Border: `1px` `scheme.outline` (`#5F707B` Light / `#8396A3` Dark — `>= 3.0:1` non-text contrast)
    - Icon (`Icons.schedule_outlined`) & Body Text: `AppSemanticColors.onWarningContainer` (`#4F3804` Light / `#F2D897` Dark — `>= 4.5:1` text contrast in both modes)
    - Corner Radius: `tokens.radiusSm` (`8px`), matching the existing notification-denied warning box.
  - **`"Flexible timing"` Status Badge (Habit Detail):**
    - `AppStatusBadge(label: 'Flexible timing', tone: AppStatusTone.warning)` (reuses locked warning container/text tokens with `softWrap: true`).
  - **Exact-Alarm Action Buttons:**
    - Primary contextual CTA: `AppButton(label: 'Allow exact alarms', variant: AppButtonVariant.outline)` (clear `1px` `scheme.outline` border, `>= 4.5:1` label contrast, `48dp` min height).
    - Secondary dismiss CTA (Habit Form only): `AppButton(label: 'Dismiss', variant: AppButtonVariant.ghost)`.
  - **Helper Copy (`granted` Android, iOS, `notDetermined`, dismissed exact-alarm):**
    - `theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)` (`#465560` Light / `#B3C2CC` Dark — `>= 4.5:1` on `surfaceContainerLow`).
- **Typography & Hierarchy:**
  - Warning card body & helper copy use `bodySmall`; badge uses `AppStatusBadge`'s `labelMedium` (`w600`); buttons use `labelLarge`.
- **Motion & Reduced-Motion Compliance:**
  - Conditional appearance/disappearance of the exact-alarm warning card follows existing instant rebuilds in `_ReminderSectionCard` and `_HabitOverviewCard` (zero distracting slide/bounce animations; fully honors `MediaQuery.disableAnimationsOf(context)`).

---

## 7. Accessibility Checklist (WCAG 2.1 Level AA)

- **Semantics & Landmarks:**
  - Habit Form exact-alarm warning box wraps in `Semantics(liveRegion: true, container: true)` (matching the existing notification-denied banner) so TalkBack announces the contextual notice politely if it appears right after granting standard notification permission.
  - Habit Detail inline exact-alarm box wraps in `Semantics(container: true)` (not `liveRegion: true` on initial screen paint, avoiding noisy announcement interruptions when opening a habit detail page).
  - Decorative `Icons.schedule_outlined` inside both boxes pairs with visible explanatory copy (non-color cue + icon + text).
  - `"Flexible timing"` `AppStatusBadge` in Habit Detail pairs color (`warningContainer`) with explicit readable label text and repeats `'Flexible timing'` in the `AppKeyValueRow` value string for deterministic screen-reader announcements.
- **Keyboard & Focus Order:**
  - **Habit Form (`_ReminderSectionCard`):** Deterministic Tab order: `Daily reminder` switch -> `<time> — Change time` button -> `Allow exact alarms` button (when visible) -> `Dismiss` button (when visible) -> `Save habit` / `Save changes` -> `Cancel`.
  - **Habit Detail (`_HabitOverviewCard`):** Reading order: Habit title header -> Note -> Schedule -> Reminder (including `Flexible timing`) -> Started -> `Allow exact alarms` button (when visible) -> Metrics Grid -> 7-Day Strip -> Monthly Calendar.
  - **Focus Restoration:** Returning from Android's `"Alarms & reminders"` system Settings screen resumes cleanly into the existing Flutter route without losing unsaved Habit Form edits (`isDirty`, title, note, schedule, and reminder time remain preserved).
- **Touch Target Minimums:**
  - `AppButton` enforces `minimumSize` height `>= 48dp` for both `"Allow exact alarms"` and `"Dismiss"`, separated by `>= tokens.spacingUnit` (`9.5dp`) in `Wrap`.
- **Contrast & Non-Color Cues:**
  - Every text/surface pair (`onWarningContainer` on `warningContainer`, `onSurfaceVariant` on `surfaceContainerLow`, `AppButtonVariant.outline`) satisfies `>= 4.5:1` text contrast and `>= 3.0:1` border contrast in both Light and Dark themes.
  - Timing status never relies on color alone: pairs `Icons.schedule_outlined`, explicit copy (`"Flexible timing"`, `"Allow exact alarms"`), and semantic labels.
- **Text Scaling Reflow (`200%` at `320px` Width):**
  - `Expanded` text blocks, `Wrap` button bars, and `AppKeyValueRow` vertical stacking guarantee zero clipped text and zero `RenderFlex` overflow at `320px` viewport width and `200%` text scaling.

---

## 8. Resolved Product Decisions

- [x] **All product decisions (every-5-min nudges until `23:59`, 30-min snooze with midnight cutoff, `'Done'`/`'Skipped'`/`'Snooze'` notification action bar with zero Today UI changes, calm contextual Android exact-alarm UX with inexact fallback, high-priority vibration channel `daily_habits_reminders_v2`, and hidden reminder UI on unsupported platforms) are aligned 1-to-1 with [`contract.md`](./contract.md).**
