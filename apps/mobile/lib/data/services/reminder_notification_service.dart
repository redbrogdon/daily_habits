import 'package:flutter/foundation.dart';

import '../../domain/errors/domain_error.dart';
import '../../domain/logic/reminder_schedule_engine.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/local_date.dart';
import '../../utils/result.dart';
import 'flutter_local_notification_service.dart';
import 'unsupported_reminder_notification_service.dart';

export '../../domain/logic/reminder_schedule_engine.dart'
    show
        kDefaultEndOfDayHour,
        kDefaultEndOfDayMinute,
        kDefaultNudgeReminderBody,
        kDefaultPostSnoozeReminderBody,
        kDefaultReminderBody,
        kEndOfDayNotificationId,
        kEndOfDayReminderBody,
        kEndOfDayReminderPayload,
        kEndOfDayReminderTitle,
        kIosMaxPendingNotifications,
        kNudgeIntervalMinutes,
        kSnoozeDurationMinutes;

/// Legacy Android notification channel identifier deleted on upgrade to v2.
const String kLegacyHabitReminderChannelId = 'daily_habits_reminders';

/// Active Android notification channel identifier with `IMPORTANCE_HIGH`
/// heads-up delivery and explicit vibration.
const String kHabitReminderChannelId = 'daily_habits_reminders_v2';

/// Android notification channel display name.
const String kHabitReminderChannelName = 'Habit Reminders';

/// Android notification channel description.
const String kHabitReminderChannelDescription =
    'Daily reminders and 5-minute follow-up nudges until completed, '
    'skipped, or snoozed.';

/// Explicit Android double-pulse vibration pattern in milliseconds.
const List<int> kReminderVibrationPatternMs = <int>[0, 250, 150, 250];

/// iOS notification category identifier for Daily Habits reminder actions.
const String kHabitReminderCategoryId = 'daily_habits_reminder';

/// Notification action identifier for marking a habit done (`'Done'`) directly
/// from a delivered reminder notification without opening the app.
const String kNotificationActionMarkDone = 'mark_done';

/// Notification action identifier for skipping a scheduled habit for today
/// (`'Skipped'`) directly from a delivered reminder notification.
const String kNotificationActionSkipToday = 'skip_today';

/// Notification action identifier for pausing nudges for 30 minutes
/// (`'Snooze'`) directly from a delivered reminder notification.
const String kNotificationActionSnooze = 'snooze_30m';

/// Canonical `"Done"` notification action label (shared by Android & iOS).
const String kNotificationActionLabelDone = 'Done';

/// Canonical `"Skipped"` notification action label (shared by Android & iOS).
const String kNotificationActionLabelSkipped = 'Skipped';

/// Canonical `"Snooze"` notification action label (shared by Android & iOS).
const String kNotificationActionLabelSnooze = 'Snooze';

/// Runtime OS notification authorization state.
enum NotificationPermissionStatus {
  /// Notifications are authorized by the OS.
  granted,

  /// Notifications were denied or disabled in OS settings.
  denied,

  /// User has not yet been prompted (or OS status cannot be determined yet).
  notDetermined,

  /// Target platform does not support local reminder scheduling (Web, macOS).
  unsupported,
}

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
/// engine was backgrounded or terminated, awaiting replay into
/// `HabitRepository`.
final class const PendingNativeReminderAction({
  /// Unique opaque action ID acknowledged after replay.
  required final String id,

  /// Validated target habit ID.
  required final String habitId,

  /// Action identifier ([kNotificationActionMarkDone] or
  /// [kNotificationActionSkipToday]).
  required final String actionId,

  /// Local calendar date on which the user tapped the notification action.
  required final LocalDate date,

  /// UTC epoch milliseconds when the user tapped the notification action.
  required final int recordedAtEpochMs,
}) {
  /// Creates a [PendingNativeReminderAction].
  this;
}

/// Non-throwing outcome returned when syncing reminders for one or more habits.
final class const NotificationSyncOutcome({
  /// Effective permission status observed during sync.
  required final NotificationPermissionStatus permissionStatus,

  /// Number of individual OS reminder triggers scheduled.
  required final int scheduledTriggerCount,

  /// Observed Android exact-alarm status (`notApplicable` on iOS/Web/macOS).
  final ExactAlarmPermissionStatus exactAlarmStatus =
      ExactAlarmPermissionStatus.notApplicable,

  /// Optional non-blocking warning error (`NOTIFICATION_PERMISSION_DENIED`,
  /// `NOTIFICATION_UNSUPPORTED_PLATFORM`, or `NOTIFICATION_SCHEDULE_FAILED`).
  ///
  /// Remains `null` when only [exactAlarmStatus] is `denied`, because flexible
  /// fallback alarms are still scheduled and guidance is shown inline.
  final AppException? warning,
}) {
  /// Creates a [NotificationSyncOutcome].
  this;

  /// Whether a non-blocking warning occurred during synchronization.
  bool get hasWarning => warning != null;
}

/// Computes a deterministic positive 32-bit signed notification ID for
/// [habitId] and [slot] (`0` for daily, `1..7` for ISO weekdays Mon..Sun).
///
/// Every returned ID lies strictly within `[8, 2147483647]` (`0x7FFFFFFF`),
/// and all 8 slots (`0..7`) for a given [habitId] are disjoint so cancellation
/// reliably clears both daily and weekday schedules.
int notificationIdForHabitSlot(String habitId, int slot) {
  RangeError.checkValueInInterval(slot, 0, 7, 'slot');
  return reminderBaseNotificationId(habitId) | (slot & 0x07);
}

/// Computes the full list of active OS notification IDs expected for [habit].
List<int> expectedNotificationIdsForHabit(Habit habit) {
  if (habit.isArchived || habit.reminder == null) {
    return const <int>[];
  }
  if (habit.schedule.frequency == HabitFrequency.daily) {
    return <int>[notificationIdForHabitSlot(habit.id, 0)];
  }
  return <int>[
    for (final int weekday in habit.schedule.sortedWeekdays)
      notificationIdForHabitSlot(habit.id, weekday),
  ];
}

/// Platform-agnostic local reminder scheduling service.
///
/// Must contain ZERO `dart:io` imports so Web targets compile cleanly.
abstract interface class ReminderNotificationService {
  /// Initializes local notifications, creates Android channel v2 (deleting v1),
  /// registers iOS `'Done'` / `'Skipped'` / `'Snooze'` category actions, and
  /// wires tap/action callbacks without prompting for OS permissions.
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  });

  /// Reads the current OS notification permission state without prompting.
  Future<NotificationPermissionStatus> getPermissionStatus();

  /// Requests OS notification permission on iOS/Android.
  ///
  /// Returns [NotificationPermissionStatus.unsupported] on Web/macOS.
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

  /// Syncs the optional single daily end-of-day reminder (`null` cancels it)
  /// conditionally against [activeHabits] and [resolvedTodayHabitIds].
  Future<NotificationSyncOutcome> syncEndOfDayReminder(
    HabitReminder? reminder, {
    List<Habit> activeHabits = const <Habit>[],
    Set<String> resolvedTodayHabitIds = const <String>{},
  });

  /// Reconciles all active reminders against [habits], [resolvedTodayHabitIds],
  /// and optional [endOfDayReminder], cancelling orphaned
  /// notifications/alarms.
  Future<NotificationSyncOutcome> reconcileAll(
    List<Habit> habits, {
    Set<String> resolvedTodayHabitIds = const <String>{},
    HabitReminder? endOfDayReminder,
  });

  /// Snoozes [habit] for 30 minutes (`now + 30 min`, or next scheduled day if
  /// crossing midnight). Used on iOS and in test fakes; Android handles
  /// `"Snooze"` natively in `HabitReminderActionReceiver.kt`.
  Future<Result<void>> snoozeHabit(Habit habit);

  /// Peeks durable Android native notification actions awaiting replay into
  /// `HabitRepository` (always returns empty list on iOS/Web/macOS).
  Future<List<PendingNativeReminderAction>> getPendingNativeActions();

  /// Acknowledges and deletes replayed native action [actionIds].
  Future<Result<void>> acknowledgePendingNativeActions(List<String> actionIds);

  /// Returns the current device IANA timezone identifier (e.g.,
  /// `"America/New_York"`), or `null` on unsupported platforms.
  Future<String?> currentTimezoneIdentifier();
}

/// Instantiates the platform-appropriate [ReminderNotificationService] without
/// importing `dart:io`.
ReminderNotificationService createPlatformReminderNotificationService() {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    return FlutterLocalNotificationService();
  }
  return const UnsupportedReminderNotificationService();
}
