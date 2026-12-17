import 'package:flutter/foundation.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../data/services/unsupported_reminder_notification_service.dart';
import '../../../domain/errors/domain_error.dart';
import '../../../domain/logic/habit_validator.dart';
import '../../../domain/logic/streak_calculator.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_streak_summary.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';

/// ViewModel powering the Habit Detail (`/habits/:habitId`) screen.
final class HabitDetailViewModel extends ChangeNotifier {
  /// Creates a [HabitDetailViewModel] for [habitId].
  HabitDetailViewModel({
    required this.habitId,
    required this._habitRepository,
    required this._reminderService,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _today = LocalDate.today(clock),
       _permissionStatus =
           _reminderService is UnsupportedReminderNotificationService
           ? NotificationPermissionStatus.unsupported
           : NotificationPermissionStatus.notDetermined {
    _displayedYear = _today.year;
    _displayedMonth = _today.month;
    retryLoadCommand = Command0<HabitStoreSnapshot>(_performRetryLoad);
    resetCorruptedStorageCommand = Command0<HabitStoreSnapshot>(
      _performResetCorruptedStorage,
    );
    retryLoadCommand.addListener(_onCommandChanged);
    resetCorruptedStorageCommand.addListener(_onCommandChanged);
    _habitRepository.snapshot.addListener(_onSnapshotChanged);
  }

  /// Target habit identifier resolved from route path parameters.
  final String habitId;

  final HabitRepository _habitRepository;
  final ReminderNotificationService _reminderService;
  final DateTime Function() _clock;

  /// Command retrying initial or failed storage hydration.
  late final Command0<HabitStoreSnapshot> retryLoadCommand;

  /// Command quarantining corrupted storage and reconciling OS reminders.
  late final Command0<HabitStoreSnapshot> resetCorruptedStorageCommand;

  LocalDate _today;
  late int _displayedYear;
  late int _displayedMonth;
  NotificationPermissionStatus _permissionStatus;
  ExactAlarmPermissionStatus _exactAlarmStatus =
      ExactAlarmPermissionStatus.notApplicable;
  bool _disposed = false;

  /// Current local calendar date.
  LocalDate get today => _today;

  /// Calendar year currently shown in the detail monthly grid.
  int get displayedYear => _displayedYear;

  /// Calendar month (`1..12`) currently shown in the detail monthly grid.
  int get displayedMonth => _displayedMonth;

  /// Latest observed OS notification permission status.
  NotificationPermissionStatus get permissionStatus => _permissionStatus;

  /// Latest observed Android exact-alarm capability (`notApplicable` on iOS,
  /// Web, and macOS).
  ExactAlarmPermissionStatus get exactAlarmStatus => _exactAlarmStatus;

  /// Whether local reminders are supported on this platform (`false` omits the
  /// Reminder row on Web and macOS).
  bool get remindersSupported =>
      _permissionStatus != NotificationPermissionStatus.unsupported;

  /// Whether a storage recovery operation is in flight.
  bool get isRecovering =>
      retryLoadCommand.running || resetCorruptedStorageCommand.running;

  /// Non-null when an initial or retried read failed with IO error.
  AppException? get loadError => snapshot.loadError;

  /// Latest reactive persistence snapshot.
  HabitStoreSnapshot get snapshot => _habitRepository.snapshot.value;

  /// Current storage health status.
  StorageHealthState get health => snapshot.health;

  /// Resolved [Habit] for [habitId], or `null` if deleted or unknown.
  Habit? get habit => snapshot.habitById(habitId);

  /// Streak and 7-day summary for [habit], or `null` when habit is missing.
  HabitStreakSummary? get streakSummary {
    final Habit? target = habit;
    if (target == null) {
      return null;
    }
    return StreakCalculator.summarizeHabit(
      habit: target,
      completedDates: snapshot.completedDatesForHabit(target.id),
      today: _today,
      isSkippedToday: snapshot.isSkippedOn(target.id, _today),
    );
  }

  /// 30-day scheduled completion percentage (`0..100`), or `null` when 0
  /// scheduled days fall in the window.
  int? get completionRate30d {
    final Habit? target = habit;
    if (target == null) {
      return null;
    }
    return StreakCalculator.computeWindowCompletionRate(
      habits: <Habit>[target],
      completionsByDate: snapshot.completionsByDate,
      today: _today,
      days: 30,
    );
  }

  /// Hydrates OS notification and exact-alarm permission states for reminder
  /// metadata display without prompting.
  Future<void> loadPermissionStatus() async {
    final NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    if (_disposed) {
      return;
    }
    _permissionStatus = status;
    _exactAlarmStatus = exactStatus;
    notifyListeners();
  }

  /// Opens Android's `"Alarms & reminders"` settings screen when exact alarms
  /// are denied and updates [exactAlarmStatus].
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() async {
    final ExactAlarmPermissionStatus nextStatus = await _reminderService
        .requestExactAlarmPermission();
    if (_disposed) {
      return nextStatus;
    }
    _exactAlarmStatus = nextStatus;
    notifyListeners();
    return nextStatus;
  }

  /// Re-checks notification and exact-alarm permissions on resume and
  /// reconciles reminders only when permission or exact-alarm status
  /// transitions to `granted` while storage is ready.
  Future<void> recheckPermissionsOnResume() async {
    final NotificationPermissionStatus previousPermission = _permissionStatus;
    final ExactAlarmPermissionStatus previousExactAlarm = _exactAlarmStatus;
    final NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    if (_disposed) {
      return;
    }

    _permissionStatus = status;
    _exactAlarmStatus = exactStatus;

    final bool permissionBecameGranted =
        previousPermission != NotificationPermissionStatus.granted &&
        status == NotificationPermissionStatus.granted;
    final bool exactBecameGranted =
        previousExactAlarm != ExactAlarmPermissionStatus.granted &&
        exactStatus == ExactAlarmPermissionStatus.granted;

    if (snapshot.health is StorageHealthReady &&
        status == NotificationPermissionStatus.granted &&
        (permissionBecameGranted || exactBecameGranted)) {
      await _reminderService.reconcileAll(
        snapshot.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(),
        endOfDayReminder: snapshot.settings.endOfDayReminder,
      );
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Re-checks notification and exact-alarm permissions and reconciles
  /// reminders if granted and storage is ready.
  Future<NotificationPermissionStatus> recheckPermissionAndReconcile() async {
    final NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    if (_disposed) {
      return status;
    }
    _permissionStatus = status;
    _exactAlarmStatus = exactStatus;
    if (snapshot.health is StorageHealthReady &&
        status == NotificationPermissionStatus.granted) {
      await _reminderService.reconcileAll(
        snapshot.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(),
        endOfDayReminder: snapshot.settings.endOfDayReminder,
      );
    }
    if (!_disposed) {
      notifyListeners();
    }
    return status;
  }

  /// Refreshes [today] from the injected clock.
  void refreshDate() {
    if (_disposed) {
      return;
    }
    final LocalDate nextToday = LocalDate.today(_clock);
    if (nextToday != _today) {
      _today = nextToday;
      notifyListeners();
    }
  }

  /// Steps the monthly calendar backward by one month (clamped at `2000-01`).
  void previousMonth() {
    if (_disposed) {
      return;
    }
    if (_displayedYear == kMinCompletionYear && _displayedMonth == 1) {
      return;
    }
    if (_displayedMonth == 1) {
      _displayedYear -= 1;
      _displayedMonth = 12;
    } else {
      _displayedMonth -= 1;
    }
    notifyListeners();
  }

  /// Steps the monthly calendar forward by one month (clamped at today's month).
  void nextMonth() {
    if (_disposed) {
      return;
    }
    if (_displayedYear > _today.year ||
        (_displayedYear == _today.year && _displayedMonth >= _today.month)) {
      return;
    }
    if (_displayedMonth == 12) {
      _displayedYear += 1;
      _displayedMonth = 1;
    } else {
      _displayedMonth += 1;
    }
    notifyListeners();
  }

  /// Toggles completion for [habitId] on [date] (active habits only) and syncs
  /// today's reminder state when [date] is today.
  Future<Result<bool>> toggleDate(LocalDate date) async {
    final LocalDate currentToday = LocalDate.today(_clock);
    final bool isToday = date == currentToday;
    final bool wasResolved =
        isToday &&
        snapshot.statusOn(habitId, currentToday) != HabitTodayStatus.pending;
    final Result<bool> result = await _habitRepository.toggleCompletion(
      habitId: habitId,
      date: date,
    );
    if (result is Ok<bool> && isToday) {
      await _syncReminderForTodayIfNeeded(
        wasResolved: wasResolved,
        today: currentToday,
      );
    }
    return result;
  }

  /// Explicitly sets completion for [habitId] on [date] (idempotent Undo) and
  /// syncs today's reminder state when [date] is today.
  Future<Result<bool>> setDate({
    required LocalDate date,
    required bool isCompleted,
  }) async {
    final LocalDate currentToday = LocalDate.today(_clock);
    final bool isToday = date == currentToday;
    final bool wasResolved =
        isToday &&
        snapshot.statusOn(habitId, currentToday) != HabitTodayStatus.pending;
    final Result<bool> result = await _habitRepository.setCompletion(
      habitId: habitId,
      date: date,
      isCompleted: isCompleted,
    );
    if (result is Ok<bool> && isToday) {
      await _syncReminderForTodayIfNeeded(
        wasResolved: wasResolved,
        today: currentToday,
      );
    }
    return result;
  }

  /// Atomically restores [habitId] on [date] to [previousStatus] for Undo and
  /// syncs today's reminder state when [date] is today.
  ///
  /// Degrades [HabitTodayStatus.skipped] to [HabitTodayStatus.pending] if local
  /// midnight passed before Undo was invoked (`date != today`).
  Future<Result<HabitTodayStatus>> restoreDateStatus({
    required LocalDate date,
    required HabitTodayStatus previousStatus,
  }) async {
    final LocalDate currentToday = LocalDate.today(_clock);
    final bool isToday = date == currentToday;
    final bool wasResolved =
        isToday &&
        snapshot.statusOn(habitId, currentToday) != HabitTodayStatus.pending;
    final HabitTodayStatus effectiveStatus =
        previousStatus == HabitTodayStatus.skipped && !isToday
        ? HabitTodayStatus.pending
        : previousStatus;
    final Result<HabitTodayStatus> result = await _habitRepository
        .setHabitDayStatus(
          habitId: habitId,
          date: date,
          status: effectiveStatus,
        );
    if (result is Ok<HabitTodayStatus> && isToday) {
      await _syncReminderForTodayIfNeeded(
        wasResolved: wasResolved,
        today: currentToday,
      );
    }
    return result;
  }

  /// Archives [habitId] and cancels its pending OS reminders.
  Future<Result<Habit>> archiveHabit() async {
    final Result<Habit> result = await _habitRepository.archiveHabit(habitId);
    if (result is Ok<Habit>) {
      await _reminderService.cancelHabit(habitId);
      await _syncEndOfDayReminderIfEnabled();
    }
    return result;
  }

  /// Restores archived [habitId] and reschedules its reminder if configured.
  Future<Result<Habit>> restoreHabit() async {
    final Result<Habit> result = await _habitRepository.unarchiveHabit(habitId);
    if (result case Ok<Habit>(value: final Habit restored)) {
      if (restored.reminder != null) {
        final LocalDate currentToday = LocalDate.today(_clock);
        final bool isResolvedToday =
            snapshot.statusOn(restored.id, currentToday) !=
            HabitTodayStatus.pending;
        await _reminderService.syncHabit(
          restored,
          isResolvedToday: isResolvedToday,
        );
      }
      await _syncEndOfDayReminderIfEnabled();
    }
    return result;
  }

  /// Permanently deletes [habitId] and cancels its pending OS reminders.
  Future<Result<void>> deleteHabit() async {
    final Result<void> result = await _habitRepository.deleteHabit(habitId);
    if (result is Ok<void>) {
      await _reminderService.cancelHabit(habitId);
      await _syncEndOfDayReminderIfEnabled();
    }
    return result;
  }

  /// Retries loading storage after corruption or read failure.
  Future<Result<HabitStoreSnapshot>> retryLoad() async {
    if (retryLoadCommand.running || _disposed) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageReadFailed),
      );
    }
    await retryLoadCommand.execute();
    return retryLoadCommand.result ??
        Result<HabitStoreSnapshot>.error(
          AppException.fromCode(DomainErrorCode.storageReadFailed),
        );
  }

  /// Resets corrupted storage after confirmation and reconciles reminders.
  Future<Result<HabitStoreSnapshot>> resetCorruptedStorage() async {
    if (resetCorruptedStorageCommand.running || _disposed) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
    await resetCorruptedStorageCommand.execute();
    return resetCorruptedStorageCommand.result ??
        Result<HabitStoreSnapshot>.error(
          AppException.fromCode(DomainErrorCode.storageWriteFailed),
        );
  }

  Future<Result<HabitStoreSnapshot>> _performRetryLoad() {
    return _habitRepository.retryLoad();
  }

  Future<Result<HabitStoreSnapshot>> _performResetCorruptedStorage() async {
    final Result<HabitStoreSnapshot> result = await _habitRepository
        .resetCorruptedStorage();
    if (_disposed) {
      return result;
    }
    if (result case Ok<HabitStoreSnapshot>(
      value: final HabitStoreSnapshot nextSnapshot,
    )) {
      await _reminderService.reconcileAll(
        nextSnapshot.activeHabits,
        resolvedTodayHabitIds: const <String>{},
        endOfDayReminder: nextSnapshot.settings.endOfDayReminder,
      );
    }
    return result;
  }

  Set<String> _resolvedTodayHabitIds() {
    final LocalDate currentToday = LocalDate.today(_clock);
    return <String>{
      for (final Habit h in snapshot.activeHabits)
        if (snapshot.statusOn(h.id, currentToday) != HabitTodayStatus.pending)
          h.id,
    };
  }

  Future<void> _syncEndOfDayReminderIfEnabled() async {
    if (_disposed) {
      return;
    }
    final HabitReminder? endOfDayReminder = snapshot.settings.endOfDayReminder;
    if (endOfDayReminder == null) {
      return;
    }
    await _reminderService.syncEndOfDayReminder(
      endOfDayReminder,
      activeHabits: snapshot.activeHabits,
      resolvedTodayHabitIds: _resolvedTodayHabitIds(),
    );
  }

  Future<void> _syncReminderForTodayIfNeeded({
    required bool wasResolved,
    required LocalDate today,
  }) async {
    if (_disposed) {
      return;
    }
    final Habit? target = habit;
    if (target != null && !target.isArchived && target.reminder != null) {
      final bool isResolved =
          snapshot.statusOn(target.id, today) != HabitTodayStatus.pending;
      final bool rearmIfPast = wasResolved && !isResolved;
      await _reminderService.syncHabit(
        target,
        isResolvedToday: isResolved,
        rearmIfPastToday: rearmIfPast,
      );
    }
    await _syncEndOfDayReminderIfEnabled();
  }

  void _onSnapshotChanged() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _onCommandChanged() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _habitRepository.snapshot.removeListener(_onSnapshotChanged);
    retryLoadCommand
      ..removeListener(_onCommandChanged)
      ..dispose();
    resetCorruptedStorageCommand
      ..removeListener(_onCommandChanged)
      ..dispose();
    super.dispose();
  }
}
