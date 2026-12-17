import '../../domain/errors/domain_error.dart';
import '../../domain/models/habit.dart';
import '../../utils/result.dart';
import 'reminder_notification_service.dart';

/// Platform no-op [ReminderNotificationService] used on Web, macOS, Linux, and
/// Windows where local scheduled reminders are not delivered.
final class UnsupportedReminderNotificationService
    implements ReminderNotificationService {
  /// Creates an [UnsupportedReminderNotificationService].
  const UnsupportedReminderNotificationService();

  @override
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  }) async {
    return const Result<void>.ok(null);
  }

  @override
  Future<NotificationPermissionStatus> getPermissionStatus() async {
    return NotificationPermissionStatus.unsupported;
  }

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    return NotificationPermissionStatus.unsupported;
  }

  @override
  Future<ExactAlarmPermissionStatus> getExactAlarmPermissionStatus() async {
    return ExactAlarmPermissionStatus.notApplicable;
  }

  @override
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() async {
    return ExactAlarmPermissionStatus.notApplicable;
  }

  @override
  Future<NotificationSyncOutcome> syncHabit(
    Habit habit, {
    bool isResolvedToday = false,
    bool rearmIfPastToday = false,
  }) async {
    return NotificationSyncOutcome(
      permissionStatus: NotificationPermissionStatus.unsupported,
      scheduledTriggerCount: 0,
      exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
      warning: !habit.isArchived && habit.reminder != null
          ? AppException.fromCode(
              DomainErrorCode.notificationUnsupportedPlatform,
            )
          : null,
    );
  }

  @override
  Future<Result<void>> cancelHabit(String habitId) async {
    return const Result<void>.ok(null);
  }

  @override
  Future<NotificationSyncOutcome> syncEndOfDayReminder(
    HabitReminder? reminder, {
    List<Habit> activeHabits = const <Habit>[],
    Set<String> resolvedTodayHabitIds = const <String>{},
  }) async {
    return NotificationSyncOutcome(
      permissionStatus: NotificationPermissionStatus.unsupported,
      scheduledTriggerCount: 0,
      exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
      warning: reminder != null
          ? AppException.fromCode(
              DomainErrorCode.notificationUnsupportedPlatform,
            )
          : null,
    );
  }

  @override
  Future<NotificationSyncOutcome> reconcileAll(
    List<Habit> habits, {
    Set<String> resolvedTodayHabitIds = const <String>{},
    HabitReminder? endOfDayReminder,
  }) async {
    final bool anyEnabled =
        endOfDayReminder != null ||
        habits.any((Habit h) => !h.isArchived && h.reminder != null);
    return NotificationSyncOutcome(
      permissionStatus: NotificationPermissionStatus.unsupported,
      scheduledTriggerCount: 0,
      exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
      warning: anyEnabled
          ? AppException.fromCode(
              DomainErrorCode.notificationUnsupportedPlatform,
            )
          : null,
    );
  }

  @override
  Future<Result<void>> snoozeHabit(Habit habit) async {
    return const Result<void>.ok(null);
  }

  @override
  Future<List<PendingNativeReminderAction>> getPendingNativeActions() async {
    return const <PendingNativeReminderAction>[];
  }

  @override
  Future<Result<void>> acknowledgePendingNativeActions(
    List<String> actionIds,
  ) async {
    return const Result<void>.ok(null);
  }

  @override
  Future<String?> currentTimezoneIdentifier() async => null;
}
