import '../../domain/errors/domain_error.dart';
import '../../domain/logic/reminder_schedule_engine.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/local_date.dart';
import '../../utils/result.dart';
import 'reminder_notification_service.dart';

/// Immutable record of a single scheduled reminder slot captured by
/// [FakeReminderNotificationService].
final class const ScheduledTriggerRecord({
  /// Positive 32-bit notification slot ID.
  required final int notificationId,

  /// Habit ID owning this reminder slot.
  required final String habitId,

  /// Slot index (`0` for daily, `1..7` for ISO weekdays Mon..Sun).
  required final int slot,

  /// Notification title rendered by the OS.
  required final String title,

  /// Notification body rendered by the OS.
  required final String body,

  /// Local wall-clock reminder hour (`0..23`).
  required final int hour,

  /// Local wall-clock reminder minute (`0..59`).
  required final int minute,

  /// IANA timezone identifier active when scheduled.
  required final String? timezoneIdentifier,
}) {
  /// Creates a [ScheduledTriggerRecord].
  this;
}

/// Recorded `syncHabit` invocation details captured by
/// [FakeReminderNotificationService].
final class const FakeReminderSyncCall({
  /// Target habit ID.
  required final String habitId,

  /// Whether the habit was already resolved (`completed`/`skipped`) today.
  required final bool isResolvedToday,

  /// Whether an already-passed base time today should resume 5-min nudging.
  required final bool rearmIfPastToday,
}) {
  /// Creates a [FakeReminderSyncCall].
  this;
}

/// Stateful in-memory [ReminderNotificationService] test double recording
/// scheduled slots, cancellations, permission checks, exact-alarm status,
/// snoozes, pending native actions, and reconciliations.
final class FakeReminderNotificationService
    implements ReminderNotificationService {
  /// Creates a [FakeReminderNotificationService].
  FakeReminderNotificationService({
    this.permissionStatus = NotificationPermissionStatus.granted,
    this.permissionAfterRequest,
    ExactAlarmPermissionStatus? exactAlarmStatus,
    this.exactAlarmAfterRequest,
    this.timezoneIdentifier = 'America/New_York',
    this.shouldFailSchedule = false,
    List<PendingNativeReminderAction>? initialPendingNativeActions,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       exactAlarmStatus =
           exactAlarmStatus ??
           (permissionStatus == NotificationPermissionStatus.unsupported
               ? ExactAlarmPermissionStatus.notApplicable
               : ExactAlarmPermissionStatus.granted),
       _pendingNativeActions = List<PendingNativeReminderAction>.of(
         initialPendingNativeActions ?? const <PendingNativeReminderAction>[],
       );

  /// Current simulated OS notification permission state.
  NotificationPermissionStatus permissionStatus;

  /// Optional status transitioned to when [requestPermission] is called.
  NotificationPermissionStatus? permissionAfterRequest;

  /// Current simulated Android exact-alarm capability state.
  ExactAlarmPermissionStatus exactAlarmStatus;

  /// Optional exact-alarm status transitioned to when
  /// [requestExactAlarmPermission] is called.
  ExactAlarmPermissionStatus? exactAlarmAfterRequest;

  /// Current simulated device IANA timezone identifier.
  String? timezoneIdentifier;

  /// Forces scheduling methods to return `NOTIFICATION_SCHEDULE_FAILED` when
  /// `true`.
  bool shouldFailSchedule;

  /// Number of times [initialize] was invoked.
  int initializeCallCount = 0;

  /// Number of times [requestPermission] was invoked.
  int permissionRequestCount = 0;

  /// Number of times [requestExactAlarmPermission] was invoked.
  int exactAlarmRequestCount = 0;

  /// Number of times [reconcileAll] was invoked.
  int reconcileCallCount = 0;

  final DateTime Function() _clock;
  final Map<int, ScheduledTriggerRecord> _scheduledTriggers =
      <int, ScheduledTriggerRecord>{};
  final List<int> _cancelledIds = <int>[];
  final List<FakeReminderSyncCall> _syncCalls = <FakeReminderSyncCall>[];
  final List<HabitReminder?> _syncEndOfDayCalls = <HabitReminder?>[];
  final List<bool> _syncEndOfDayEligibleCalls = <bool>[];
  final List<Set<String>> _reconcileResolvedSets = <Set<String>>[];
  final Set<String> _resolvedTodayHabitIds = <String>{};
  final List<String> _snoozedHabitIds = <String>[];
  final List<PendingNativeReminderAction> _pendingNativeActions;
  final List<String> _acknowledgedNativeActionIds = <String>[];

  HabitReminder? _endOfDayReminder;
  void Function(String habitId)? _onNotificationTap;
  void Function()? _onEndOfDayReminderTap;
  void Function(String habitId)? _onMarkHabitDone;
  void Function(String habitId)? _onSkipHabitToday;
  void Function(String habitId)? _onSnoozeHabit;
  void Function()? _onPendingNativeActions;

  /// Currently scheduled daily end-of-day reminder, or `null` when disabled.
  HabitReminder? get endOfDayReminder => _endOfDayReminder;

  /// Ordered history of arguments passed to [syncEndOfDayReminder].
  List<HabitReminder?> get syncEndOfDayCalls =>
      List<HabitReminder?>.unmodifiable(_syncEndOfDayCalls);

  /// Ordered history of whether each [syncEndOfDayReminder] invocation was
  /// eligible to fire today (at least one unresolved scheduled habit).
  List<bool> get syncEndOfDayEligibleCalls =>
      List<bool>.unmodifiable(_syncEndOfDayEligibleCalls);

  /// Unmodifiable map of active scheduled notification records by ID.
  Map<int, ScheduledTriggerRecord> get scheduledTriggers =>
      Map<int, ScheduledTriggerRecord>.unmodifiable(_scheduledTriggers);

  /// Ordered history of cancelled notification IDs.
  List<int> get cancelledIds => List<int>.unmodifiable(_cancelledIds);

  /// Ordered history of [syncHabit] calls.
  List<FakeReminderSyncCall> get syncCalls =>
      List<FakeReminderSyncCall>.unmodifiable(_syncCalls);

  /// History of `resolvedTodayHabitIds` sets passed into [reconcileAll].
  List<Set<String>> get reconcileResolvedSets =>
      List<Set<String>>.unmodifiable(_reconcileResolvedSets);

  /// Habit IDs currently marked resolved today in this fake.
  Set<String> get resolvedTodayHabitIds =>
      Set<String>.unmodifiable(_resolvedTodayHabitIds);

  /// Ordered history of habit IDs passed to [snoozeHabit].
  List<String> get snoozedHabitIds =>
      List<String>.unmodifiable(_snoozedHabitIds);

  /// Unacknowledged durable native actions currently queued in this fake.
  List<PendingNativeReminderAction> get pendingNativeActions =>
      List<PendingNativeReminderAction>.unmodifiable(_pendingNativeActions);

  /// Ordered history of acknowledged native action IDs.
  List<String> get acknowledgedNativeActionIds =>
      List<String>.unmodifiable(_acknowledgedNativeActionIds);

  /// Simulates the user tapping a delivered notification for [habitId].
  void simulateNotificationTap(String habitId) {
    _onNotificationTap?.call(habitId);
  }

  /// Simulates the user tapping the daily end-of-day reminder notification.
  void simulateEndOfDayReminderTap() {
    _onEndOfDayReminderTap?.call();
  }

  /// Simulates the user tapping an interactive notification action button
  /// ([kNotificationActionMarkDone], [kNotificationActionSkipToday], or
  /// [kNotificationActionSnooze]) for [habitId].
  void simulateNotificationAction({
    required String habitId,
    String actionId = kNotificationActionMarkDone,
  }) {
    if (actionId == kNotificationActionMarkDone) {
      _onMarkHabitDone?.call(habitId);
    } else if (actionId == kNotificationActionSkipToday) {
      _onSkipHabitToday?.call(habitId);
    } else if (actionId == kNotificationActionSnooze) {
      _onSnoozeHabit?.call(habitId);
    }
  }

  /// Enqueues a durable native Android notification action and optionally
  /// triggers the live `onPendingNativeActions` callback.
  void enqueuePendingNativeAction(
    PendingNativeReminderAction action, {
    bool notifyLive = false,
  }) {
    _pendingNativeActions.removeWhere(
      (PendingNativeReminderAction existing) =>
          existing.habitId == action.habitId && existing.date == action.date,
    );
    _pendingNativeActions.add(action);
    if (notifyLive) {
      _onPendingNativeActions?.call();
    }
  }

  @override
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  }) async {
    initializeCallCount += 1;
    _onNotificationTap = onNotificationTap;
    _onEndOfDayReminderTap = onEndOfDayReminderTap;
    _onMarkHabitDone = onMarkHabitDone;
    _onSkipHabitToday = onSkipHabitToday;
    _onSnoozeHabit = onSnoozeHabit;
    _onPendingNativeActions = onPendingNativeActions;
    return const Result<void>.ok(null);
  }

  @override
  Future<NotificationPermissionStatus> getPermissionStatus() async {
    return permissionStatus;
  }

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    permissionRequestCount += 1;
    if (permissionStatus == NotificationPermissionStatus.unsupported) {
      return NotificationPermissionStatus.unsupported;
    }
    if (permissionAfterRequest != null) {
      permissionStatus = permissionAfterRequest!;
    } else if (permissionStatus == NotificationPermissionStatus.notDetermined) {
      permissionStatus = NotificationPermissionStatus.granted;
    }
    return permissionStatus;
  }

  @override
  Future<ExactAlarmPermissionStatus> getExactAlarmPermissionStatus() async {
    if (permissionStatus == NotificationPermissionStatus.unsupported) {
      return ExactAlarmPermissionStatus.notApplicable;
    }
    return exactAlarmStatus;
  }

  @override
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() async {
    exactAlarmRequestCount += 1;
    if (permissionStatus == NotificationPermissionStatus.unsupported) {
      return ExactAlarmPermissionStatus.notApplicable;
    }
    if (exactAlarmAfterRequest != null) {
      exactAlarmStatus = exactAlarmAfterRequest!;
    }
    return exactAlarmStatus;
  }

  @override
  Future<NotificationSyncOutcome> syncHabit(
    Habit habit, {
    bool isResolvedToday = false,
    bool rearmIfPastToday = false,
  }) async {
    _syncCalls.add(
      FakeReminderSyncCall(
        habitId: habit.id,
        isResolvedToday: isResolvedToday,
        rearmIfPastToday: rearmIfPastToday,
      ),
    );
    if (isResolvedToday) {
      _resolvedTodayHabitIds.add(habit.id);
    } else {
      _resolvedTodayHabitIds.remove(habit.id);
    }

    await cancelHabit(habit.id);

    if (permissionStatus == NotificationPermissionStatus.unsupported) {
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

    final HabitReminder? reminder = habit.reminder;
    if (habit.isArchived || reminder == null) {
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
      );
    }

    if (permissionStatus != NotificationPermissionStatus.granted) {
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationPermissionDenied,
        ),
      );
    }

    if (shouldFailSchedule) {
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }

    final int count = _recordHabitTriggers(habit, reminder);
    return NotificationSyncOutcome(
      permissionStatus: NotificationPermissionStatus.granted,
      scheduledTriggerCount: count,
      exactAlarmStatus: exactAlarmStatus,
    );
  }

  @override
  Future<Result<void>> cancelHabit(String habitId) async {
    for (int slot = 0; slot <= 7; slot++) {
      final int id = notificationIdForHabitSlot(habitId, slot);
      _scheduledTriggers.remove(id);
      _cancelledIds.add(id);
    }
    return const Result<void>.ok(null);
  }

  @override
  Future<NotificationSyncOutcome> syncEndOfDayReminder(
    HabitReminder? reminder, {
    List<Habit> activeHabits = const <Habit>[],
    Set<String> resolvedTodayHabitIds = const <String>{},
  }) async {
    final bool hasUnresolvedToday =
        reminder != null &&
        ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
          habits: activeHabits,
          date: LocalDate.today(_clock),
          resolvedDateHabitIds: resolvedTodayHabitIds,
        );
    _syncEndOfDayCalls.add(reminder);
    _syncEndOfDayEligibleCalls.add(hasUnresolvedToday);
    _scheduledTriggers.remove(kEndOfDayNotificationId);
    _cancelledIds.add(kEndOfDayNotificationId);

    if (permissionStatus == NotificationPermissionStatus.unsupported) {
      _endOfDayReminder = null;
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

    if (reminder == null) {
      _endOfDayReminder = null;
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
      );
    }

    if (permissionStatus != NotificationPermissionStatus.granted) {
      _endOfDayReminder = null;
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationPermissionDenied,
        ),
      );
    }

    if (shouldFailSchedule) {
      _endOfDayReminder = null;
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }

    _endOfDayReminder = reminder;
    if (hasUnresolvedToday) {
      _recordEndOfDayTrigger(reminder);
    }
    return NotificationSyncOutcome(
      permissionStatus: NotificationPermissionStatus.granted,
      scheduledTriggerCount: hasUnresolvedToday ? 1 : 0,
      exactAlarmStatus: exactAlarmStatus,
    );
  }

  @override
  Future<NotificationSyncOutcome> reconcileAll(
    List<Habit> habits, {
    Set<String> resolvedTodayHabitIds = const <String>{},
    HabitReminder? endOfDayReminder,
  }) async {
    reconcileCallCount += 1;
    _reconcileResolvedSets.add(Set<String>.unmodifiable(resolvedTodayHabitIds));
    _resolvedTodayHabitIds
      ..clear()
      ..addAll(resolvedTodayHabitIds);

    final List<Habit> reminderHabits = <Habit>[
      for (final Habit h in habits)
        if (!h.isArchived && h.reminder != null) h,
    ];

    if (permissionStatus == NotificationPermissionStatus.unsupported) {
      _endOfDayReminder = null;
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.unsupported,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: reminderHabits.isNotEmpty || endOfDayReminder != null
            ? AppException.fromCode(
                DomainErrorCode.notificationUnsupportedPlatform,
              )
            : null,
      );
    }

    final bool hasUnresolvedToday =
        endOfDayReminder != null &&
        ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
          habits: habits,
          date: LocalDate.today(_clock),
          resolvedDateHabitIds: resolvedTodayHabitIds,
        );
    final Set<int> expectedIds = <int>{
      for (final Habit h in reminderHabits)
        ...expectedNotificationIdsForHabit(h),
      if (hasUnresolvedToday) kEndOfDayNotificationId,
    };
    final List<int> staleIds = <int>[
      for (final int existingId in _scheduledTriggers.keys)
        if (!expectedIds.contains(existingId)) existingId,
    ];
    for (final int staleId in staleIds) {
      _scheduledTriggers.remove(staleId);
      _cancelledIds.add(staleId);
    }

    if (reminderHabits.isEmpty && endOfDayReminder == null) {
      _endOfDayReminder = null;
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
      );
    }

    if (permissionStatus != NotificationPermissionStatus.granted) {
      _endOfDayReminder = null;
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationPermissionDenied,
        ),
      );
    }

    if (shouldFailSchedule) {
      _endOfDayReminder = null;
      return NotificationSyncOutcome(
        permissionStatus: permissionStatus,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactAlarmStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }

    int total = 0;
    for (final Habit habit in reminderHabits) {
      await cancelHabit(habit.id);
      total += _recordHabitTriggers(habit, habit.reminder!);
    }

    _scheduledTriggers.remove(kEndOfDayNotificationId);
    _cancelledIds.add(kEndOfDayNotificationId);
    _endOfDayReminder = endOfDayReminder;
    if (endOfDayReminder != null && hasUnresolvedToday) {
      _recordEndOfDayTrigger(endOfDayReminder);
      total += 1;
    }

    return NotificationSyncOutcome(
      permissionStatus: NotificationPermissionStatus.granted,
      scheduledTriggerCount: total,
      exactAlarmStatus: exactAlarmStatus,
    );
  }

  @override
  Future<Result<void>> snoozeHabit(Habit habit) async {
    _snoozedHabitIds.add(habit.id);
    return const Result<void>.ok(null);
  }

  @override
  Future<List<PendingNativeReminderAction>> getPendingNativeActions() async {
    return List<PendingNativeReminderAction>.unmodifiable(
      _pendingNativeActions,
    );
  }

  @override
  Future<Result<void>> acknowledgePendingNativeActions(
    List<String> actionIds,
  ) async {
    _acknowledgedNativeActionIds.addAll(actionIds);
    final Set<String> idSet = Set<String>.of(actionIds);
    _pendingNativeActions.removeWhere(
      (PendingNativeReminderAction a) => idSet.contains(a.id),
    );
    return const Result<void>.ok(null);
  }

  @override
  Future<String?> currentTimezoneIdentifier() async {
    if (permissionStatus == NotificationPermissionStatus.unsupported) {
      return null;
    }
    return timezoneIdentifier;
  }

  void _recordEndOfDayTrigger(HabitReminder reminder) {
    _scheduledTriggers[kEndOfDayNotificationId] = ScheduledTriggerRecord(
      notificationId: kEndOfDayNotificationId,
      habitId: kEndOfDayReminderPayload,
      slot: 0,
      title: kEndOfDayReminderTitle,
      body: kEndOfDayReminderBody,
      hour: reminder.hour,
      minute: reminder.minute,
      timezoneIdentifier: timezoneIdentifier,
    );
  }

  int _recordHabitTriggers(Habit habit, HabitReminder reminder) {
    final String body = habit.note.isNotEmpty
        ? habit.note
        : kDefaultReminderBody;
    if (habit.schedule.frequency == HabitFrequency.daily) {
      final int id = notificationIdForHabitSlot(habit.id, 0);
      _scheduledTriggers[id] = ScheduledTriggerRecord(
        notificationId: id,
        habitId: habit.id,
        slot: 0,
        title: habit.title,
        body: body,
        hour: reminder.hour,
        minute: reminder.minute,
        timezoneIdentifier: timezoneIdentifier,
      );
      return 1;
    }

    int count = 0;
    for (final int weekday in habit.schedule.sortedWeekdays) {
      final int id = notificationIdForHabitSlot(habit.id, weekday);
      _scheduledTriggers[id] = ScheduledTriggerRecord(
        notificationId: id,
        habitId: habit.id,
        slot: weekday,
        title: habit.title,
        body: body,
        hour: reminder.hour,
        minute: reminder.minute,
        timezoneIdentifier: timezoneIdentifier,
      );
      count += 1;
    }
    return count;
  }
}
