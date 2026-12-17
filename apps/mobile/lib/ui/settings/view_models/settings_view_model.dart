import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../data/services/unsupported_reminder_notification_service.dart';
import '../../../domain/errors/domain_error.dart';
import '../../../domain/logic/streak_calculator.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_settings.dart';
import '../../../domain/models/habit_streak_summary.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';

/// ViewModel powering the Settings (`/settings`) and Archived Habits
/// (`/settings/archived`) screens.
final class SettingsViewModel extends ChangeNotifier {
  /// Creates a [SettingsViewModel] observing [_habitRepository] and
  /// [_reminderService].
  SettingsViewModel({
    required this._habitRepository,
    required this._reminderService,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _permissionStatus =
           _reminderService is UnsupportedReminderNotificationService
           ? NotificationPermissionStatus.unsupported
           : NotificationPermissionStatus.notDetermined {
    retryLoadCommand = Command0<HabitStoreSnapshot>(_performRetryLoad);
    resetCorruptedStorageCommand = Command0<HabitStoreSnapshot>(
      _performResetCorruptedStorage,
    );
    deleteHabitCommand = Command1<void, String>(_performDeleteHabit);
    retryLoadCommand.addListener(_onCommandChanged);
    resetCorruptedStorageCommand.addListener(_onCommandChanged);
    deleteHabitCommand.addListener(_onCommandChanged);
    _habitRepository.snapshot.addListener(_onSnapshotChanged);
    _syncLastSelectedEndOfDayTime();
    unawaited(loadNotificationStatus());
  }

  final HabitRepository _habitRepository;
  final ReminderNotificationService _reminderService;
  final DateTime Function() _clock;

  /// Command retrying initial or failed storage hydration.
  late final Command0<HabitStoreSnapshot> retryLoadCommand;

  /// Command quarantining corrupted storage and reconciling OS reminders.
  late final Command0<HabitStoreSnapshot> resetCorruptedStorageCommand;

  /// Command permanently deleting an archived habit and cancelling its alarms.
  late final Command1<void, String> deleteHabitCommand;

  NotificationPermissionStatus _permissionStatus;
  ExactAlarmPermissionStatus _exactAlarmStatus =
      ExactAlarmPermissionStatus.notApplicable;
  HabitReminder _lastSelectedEndOfDayTime = const HabitReminder(
    hour: kDefaultEndOfDayHour,
    minute: kDefaultEndOfDayMinute,
  );
  String? _observedTimezone;
  bool _isRequestingPermission = false;
  bool _disposed = false;

  /// Latest reactive persistence snapshot.
  HabitStoreSnapshot get snapshot => _habitRepository.snapshot.value;

  /// Current storage health status.
  StorageHealthState get health => snapshot.health;

  /// Non-null when an initial or retried read failed with IO error.
  AppException? get loadError => snapshot.loadError;

  /// Whether a storage recovery operation is currently running.
  bool get isRecovering =>
      retryLoadCommand.running || resetCorruptedStorageCommand.running;

  /// Active habits ordered by `sortOrder`.
  List<Habit> get activeHabits => snapshot.activeHabits;

  /// Archived habits ordered by `archivedAt` descending.
  List<Habit> get archivedHabits => snapshot.archivedHabits;

  /// Number of active habits.
  int get activeHabitCount => activeHabits.length;

  /// Number of archived habits.
  int get archivedHabitCount => archivedHabits.length;

  /// User-selected app brightness mode (`system`, `light`, or `dark`).
  AppThemeMode get themeMode => snapshot.settings.themeMode;

  /// Selected design system preset slug (`nordic-calm` by default).
  String get themePresetId => snapshot.settings.themePresetId;

  /// Latest observed OS notification permission status.
  NotificationPermissionStatus get permissionStatus => _permissionStatus;

  /// Latest observed Android exact-alarm capability (`notApplicable` on iOS,
  /// Web, and macOS).
  ExactAlarmPermissionStatus get exactAlarmStatus => _exactAlarmStatus;

  /// Whether this platform supports local reminder notifications.
  bool get remindersSupported =>
      _permissionStatus != NotificationPermissionStatus.unsupported;

  /// Current device timezone identifier, falling back to the last persisted
  /// timezone from [HabitSettings].
  String? get currentTimezone =>
      _observedTimezone ?? snapshot.settings.lastKnownTimezone;

  /// Whether a notification permission prompt or re-check is in flight.
  bool get isRequestingPermission => _isRequestingPermission;

  /// Whether the optional daily end-of-day reminder is enabled.
  bool get endOfDayReminderEnabled =>
      snapshot.settings.endOfDayReminder != null;

  /// Persisted daily end-of-day reminder time, or `null` when disabled.
  HabitReminder? get endOfDayReminder => snapshot.settings.endOfDayReminder;

  /// Active end-of-day reminder time when enabled, or the most recently
  /// selected time (default `20:00`) when disabled.
  HabitReminder get effectiveEndOfDayReminderTime =>
      snapshot.settings.endOfDayReminder ?? _lastSelectedEndOfDayTime;

  /// Computes deterministic streak metrics for [habit].
  HabitStreakSummary streakSummaryFor(Habit habit) {
    final LocalDate today = LocalDate.today(_clock);
    return StreakCalculator.summarizeHabit(
      habit: habit,
      completedDates: snapshot.completedDatesForHabit(habit.id),
      today: today,
      isSkippedToday: snapshot.isSkippedOn(habit.id, today),
    );
  }

  /// Persists the selected [AppThemeMode] (`system`, `light`, or `dark`).
  Future<Result<HabitSettings>> setThemeMode(AppThemeMode nextMode) async {
    if (_disposed) {
      return Result<HabitSettings>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
    if (snapshot.settings.themeMode == nextMode) {
      return Result<HabitSettings>.ok(snapshot.settings);
    }
    return _habitRepository.updateSettings(
      snapshot.settings.copyWith(themeMode: nextMode),
    );
  }

  /// Persists the selected design system theme preset identifier [presetId].
  Future<Result<HabitSettings>> setThemePresetId(String presetId) async {
    if (_disposed) {
      return Result<HabitSettings>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
    if (snapshot.settings.themePresetId == presetId) {
      return Result<HabitSettings>.ok(snapshot.settings);
    }
    return _habitRepository.updateSettings(
      snapshot.settings.copyWith(themePresetId: presetId),
    );
  }

  /// Enables or disables the optional daily end-of-day reminder, persisting the
  /// preference and synchronizing or cancelling the OS reminder immediately.
  Future<Result<HabitSettings>> setEndOfDayReminderEnabled({
    required bool enabled,
  }) async {
    if (_disposed || snapshot.health is! StorageHealthReady) {
      return Result<HabitSettings>.error(
        AppException.fromCode(
          snapshot.health is StorageHealthCorrupted
              ? DomainErrorCode.storageCorrupted
              : DomainErrorCode.storageWriteFailed,
        ),
      );
    }
    if (enabled == endOfDayReminderEnabled) {
      return Result<HabitSettings>.ok(snapshot.settings);
    }

    final HabitReminder? nextReminder = enabled
        ? effectiveEndOfDayReminderTime
        : null;
    final Result<HabitSettings> result = await _habitRepository.updateSettings(
      snapshot.settings.copyWith(endOfDayReminder: nextReminder),
    );
    if (result case Error<HabitSettings>()) {
      return result;
    }

    if (!enabled) {
      await _reminderService.syncEndOfDayReminder(
        null,
        activeHabits: snapshot.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(),
      );
      return result;
    }

    if (_disposed) {
      return result;
    }

    final NotificationPermissionStatus currentPermission =
        await _reminderService.getPermissionStatus();
    if (_disposed) {
      return result;
    }
    _permissionStatus = currentPermission;

    HabitSettings latestSettings = snapshot.settings;
    final bool shouldRequestPermission =
        remindersSupported &&
        (currentPermission == NotificationPermissionStatus.notDetermined ||
            (currentPermission == NotificationPermissionStatus.denied &&
                !latestSettings.notificationsPermissionPrompted));
    if (shouldRequestPermission) {
      final NotificationPermissionStatus nextPermission = await _reminderService
          .requestPermission();
      if (_disposed) {
        return result;
      }
      _permissionStatus = nextPermission;
      latestSettings = snapshot.settings;
      if (!latestSettings.notificationsPermissionPrompted &&
          nextPermission != NotificationPermissionStatus.unsupported) {
        final Result<HabitSettings> promptUpdate = await _habitRepository
            .updateSettings(
              latestSettings.copyWith(notificationsPermissionPrompted: true),
            );
        if (promptUpdate case Ok<HabitSettings>(
          value: final HabitSettings updated,
        )) {
          latestSettings = updated;
        }
      }
    }

    if (_disposed) {
      return Result<HabitSettings>.ok(latestSettings);
    }
    final NotificationSyncOutcome syncOutcome = await _reminderService
        .syncEndOfDayReminder(
          nextReminder,
          activeHabits: snapshot.activeHabits,
          resolvedTodayHabitIds: _resolvedTodayHabitIds(),
        );
    if (!_disposed) {
      _permissionStatus = syncOutcome.permissionStatus;
      _exactAlarmStatus = syncOutcome.exactAlarmStatus;
      notifyListeners();
    }
    return Result<HabitSettings>.ok(latestSettings);
  }

  /// Updates and persists the daily end-of-day reminder time (`hour: 0..23`,
  /// `minute: 0..59`) and reschedules the OS reminder immediately.
  Future<Result<HabitSettings>> setEndOfDayReminderTime({
    required int hour,
    required int minute,
  }) async {
    if (_disposed || snapshot.health is! StorageHealthReady) {
      return Result<HabitSettings>.error(
        AppException.fromCode(
          snapshot.health is StorageHealthCorrupted
              ? DomainErrorCode.storageCorrupted
              : DomainErrorCode.storageWriteFailed,
        ),
      );
    }
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return Result<HabitSettings>.error(
        AppException.fromCode(DomainErrorCode.validationReminderTimeInvalid),
      );
    }

    final HabitReminder nextReminder = HabitReminder(
      hour: hour,
      minute: minute,
    );
    final Result<HabitSettings> result = await _habitRepository.updateSettings(
      snapshot.settings.copyWith(endOfDayReminder: nextReminder),
    );
    if (result case Error<HabitSettings>()) {
      return result;
    }

    _lastSelectedEndOfDayTime = nextReminder;
    if (_disposed) {
      return result;
    }

    final NotificationSyncOutcome syncOutcome = await _reminderService
        .syncEndOfDayReminder(
          nextReminder,
          activeHabits: snapshot.activeHabits,
          resolvedTodayHabitIds: _resolvedTodayHabitIds(),
        );
    if (!_disposed) {
      _permissionStatus = syncOutcome.permissionStatus;
      _exactAlarmStatus = syncOutcome.exactAlarmStatus;
      notifyListeners();
    }
    return result;
  }

  /// Reads current notification permission, exact-alarm status, and device
  /// timezone without prompting the user.
  Future<void> loadNotificationStatus() async {
    final NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    final String? timezone = await _reminderService.currentTimezoneIdentifier();
    if (_disposed) {
      return;
    }
    final bool changed =
        _permissionStatus != status ||
        _exactAlarmStatus != exactStatus ||
        _observedTimezone != timezone;
    _permissionStatus = status;
    _exactAlarmStatus = exactStatus;
    _observedTimezone = timezone;
    if (changed) {
      notifyListeners();
    }
  }

  /// Re-checks notification and exact-alarm permissions when returning from OS
  /// settings and reconciles reminders if newly granted.
  Future<void> recheckOnResume() async {
    final NotificationPermissionStatus previousPermission = _permissionStatus;
    final ExactAlarmPermissionStatus previousExact = _exactAlarmStatus;
    final NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    final String? timezone = await _reminderService.currentTimezoneIdentifier();
    if (_disposed) {
      return;
    }

    _permissionStatus = status;
    _exactAlarmStatus = exactStatus;
    _observedTimezone = timezone;

    final bool permissionBecameGranted =
        previousPermission != NotificationPermissionStatus.granted &&
        status == NotificationPermissionStatus.granted;
    final bool exactBecameGranted =
        previousExact != ExactAlarmPermissionStatus.granted &&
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

  /// Requests OS notification permission (or re-checks current authorization)
  /// and reconciles active habit reminders when granted.
  Future<NotificationPermissionStatus> requestNotificationPermission() async {
    if (_disposed) {
      return _permissionStatus;
    }
    _isRequestingPermission = true;
    notifyListeners();

    try {
      final NotificationPermissionStatus nextStatus = await _reminderService
          .requestPermission();
      final ExactAlarmPermissionStatus exactStatus = await _reminderService
          .getExactAlarmPermissionStatus();
      if (_disposed) {
        return nextStatus;
      }
      _permissionStatus = nextStatus;
      _exactAlarmStatus = exactStatus;

      if (snapshot.health is StorageHealthReady) {
        if (!snapshot.settings.notificationsPermissionPrompted) {
          await _habitRepository.updateSettings(
            snapshot.settings.copyWith(notificationsPermissionPrompted: true),
          );
          if (_disposed) {
            return nextStatus;
          }
        }
        if (nextStatus == NotificationPermissionStatus.granted) {
          await _reminderService.reconcileAll(
            snapshot.activeHabits,
            resolvedTodayHabitIds: _resolvedTodayHabitIds(),
            endOfDayReminder: snapshot.settings.endOfDayReminder,
          );
        }
      }
      return nextStatus;
    } finally {
      if (!_disposed) {
        _isRequestingPermission = false;
        notifyListeners();
      }
    }
  }

  /// Opens Android's `"Alarms & reminders"` settings screen when exact alarms
  /// are denied and reconciles reminders if granted.
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() async {
    final ExactAlarmPermissionStatus nextStatus = await _reminderService
        .requestExactAlarmPermission();
    if (_disposed) {
      return nextStatus;
    }
    _exactAlarmStatus = nextStatus;
    if (snapshot.health is StorageHealthReady &&
        _permissionStatus == NotificationPermissionStatus.granted &&
        nextStatus == ExactAlarmPermissionStatus.granted) {
      await _reminderService.reconcileAll(
        snapshot.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(),
        endOfDayReminder: snapshot.settings.endOfDayReminder,
      );
    }
    if (!_disposed) {
      notifyListeners();
    }
    return nextStatus;
  }

  /// Restores archived [habitId] and reschedules its reminder if configured.
  Future<Result<Habit>> restoreHabit(String habitId) async {
    final Result<Habit> result = await _habitRepository.unarchiveHabit(habitId);
    if (result case Ok<Habit>(value: final Habit restored)) {
      if (restored.reminder != null) {
        final LocalDate today = LocalDate.today(_clock);
        final bool isResolvedToday =
            snapshot.statusOn(restored.id, today) != HabitTodayStatus.pending;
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
  Future<Result<void>> deleteHabit(String habitId) async {
    if (deleteHabitCommand.running || _disposed) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
    await deleteHabitCommand.execute(habitId);
    return deleteHabitCommand.result ??
        Result<void>.error(
          AppException.fromCode(DomainErrorCode.storageWriteFailed),
        );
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

  /// Resets corrupted storage after confirmation and reconciles notifications.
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

  Set<String> _resolvedTodayHabitIds() {
    final LocalDate today = LocalDate.today(_clock);
    return <String>{
      for (final Habit habit in snapshot.activeHabits)
        if (snapshot.statusOn(habit.id, today) != HabitTodayStatus.pending)
          habit.id,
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

  Future<Result<void>> _performDeleteHabit(String habitId) async {
    final Result<void> result = await _habitRepository.deleteHabit(habitId);
    if (result is Ok<void>) {
      await _reminderService.cancelHabit(habitId);
      await _syncEndOfDayReminderIfEnabled();
    }
    return result;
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

  void _syncLastSelectedEndOfDayTime() {
    final HabitReminder? persisted = snapshot.settings.endOfDayReminder;
    if (persisted != null) {
      _lastSelectedEndOfDayTime = persisted;
    }
  }

  void _onSnapshotChanged() {
    if (!_disposed) {
      _syncLastSelectedEndOfDayTime();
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
    deleteHabitCommand
      ..removeListener(_onCommandChanged)
      ..dispose();
    super.dispose();
  }
}
