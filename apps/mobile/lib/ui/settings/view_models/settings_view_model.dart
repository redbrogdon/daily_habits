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
    resyncRemindersCommand = Command0<NotificationSyncOutcome>(
      _performResyncReminders,
    );

    retryLoadCommand.addListener(_onChildChanged);
    resetCorruptedStorageCommand.addListener(_onChildChanged);
    deleteHabitCommand.addListener(_onChildChanged);
    resyncRemindersCommand.addListener(_onChildChanged);
    _habitRepository.snapshot.addListener(_onChildChanged);

    unawaited(refreshEnvironmentStatus());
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

  /// Command reconciling all active reminders with the OS scheduler.
  late final Command0<NotificationSyncOutcome> resyncRemindersCommand;

  NotificationPermissionStatus _permissionStatus;
  ExactAlarmPermissionStatus _exactAlarmStatus =
      ExactAlarmPermissionStatus.notApplicable;
  String? _currentTimezone;
  String _archivedSearchQuery = '';
  bool _isRequestingPermission = false;
  bool _disposed = false;

  /// Latest reactive persistence snapshot.
  HabitStoreSnapshot get snapshot => _habitRepository.snapshot.value;

  /// Current storage health status.
  StorageHealthState get health => snapshot.health;

  /// Non-null when an initial or retried read failed with an IO error.
  AppException? get loadError => snapshot.loadError;

  /// Persisted device-local settings.
  HabitSettings get settings => snapshot.settings;

  /// Preferred brightness mode (`system`, `light`, or `dark`).
  AppThemeMode get themeMode => settings.themeMode;

  /// Active theme preset slug identifier.
  String get themePresetId => settings.themePresetId;

  /// All active (non-archived) habits ordered by `sortOrder`.
  List<Habit> get activeHabits => snapshot.activeHabits;

  /// All archived habits ordered by `archivedAt` descending.
  List<Habit> get archivedHabits => snapshot.archivedHabits;

  /// Current OS notification authorization state.
  NotificationPermissionStatus get permissionStatus => _permissionStatus;

  /// Current Android exact-alarm capability (`notApplicable` on iOS/Web/macOS).
  ExactAlarmPermissionStatus get exactAlarmStatus => _exactAlarmStatus;

  /// Whether this platform supports local reminder notifications.
  bool get remindersSupported =>
      _permissionStatus != NotificationPermissionStatus.unsupported;

  /// Latest observed device IANA timezone identifier, falling back to stored
  /// `lastKnownTimezone`.
  String? get currentTimezone => _currentTimezone ?? settings.lastKnownTimezone;

  /// Live search query filtering archived habits by title or note.
  String get archivedSearchQuery => _archivedSearchQuery;

  /// Whether a storage recovery operation is currently running.
  bool get isRecovering =>
      retryLoadCommand.running || resetCorruptedStorageCommand.running;

  /// Whether reminder resynchronization is currently running.
  bool get isResyncingReminders => resyncRemindersCommand.running;

  /// Whether an OS permission prompt is currently in flight.
  bool get isRequestingPermission => _isRequestingPermission;

  /// Archived habits filtered by [archivedSearchQuery].
  List<Habit> get visibleArchivedHabits {
    final String normalized = _archivedSearchQuery.trim().toLowerCase();
    if (normalized.isEmpty) {
      return archivedHabits;
    }
    return List<Habit>.unmodifiable(<Habit>[
      for (final Habit habit in archivedHabits)
        if (habit.title.toLowerCase().contains(normalized) ||
            habit.note.toLowerCase().contains(normalized))
          habit,
    ]);
  }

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

  /// Refreshes OS notification permission, exact-alarm status, and device
  /// timezone without prompting the user.
  Future<void> refreshEnvironmentStatus() async {
    final NotificationPermissionStatus nextPermission = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus nextExactAlarm = await _reminderService
        .getExactAlarmPermissionStatus();
    final String? nextTimezone = await _reminderService
        .currentTimezoneIdentifier();
    if (_disposed) {
      return;
    }

    final bool changed =
        _permissionStatus != nextPermission ||
        _exactAlarmStatus != nextExactAlarm ||
        _currentTimezone != nextTimezone;
    _permissionStatus = nextPermission;
    _exactAlarmStatus = nextExactAlarm;
    _currentTimezone = nextTimezone;
    if (changed) {
      notifyListeners();
    }
  }

  /// Persists a new [AppThemeMode] preference.
  Future<Result<HabitSettings>> setThemeMode(AppThemeMode mode) async {
    if (_disposed || settings.themeMode == mode) {
      return Result<HabitSettings>.ok(settings);
    }
    return _habitRepository.updateSettings(settings.copyWith(themeMode: mode));
  }

  /// Persists a new theme preset identifier [presetId].
  Future<Result<HabitSettings>> setThemePresetId(String presetId) async {
    if (_disposed || settings.themePresetId == presetId) {
      return Result<HabitSettings>.ok(settings);
    }
    return _habitRepository.updateSettings(
      settings.copyWith(themePresetId: presetId),
    );
  }

  /// Requests OS notification permission and reconciles reminders when granted.
  Future<NotificationPermissionStatus> requestNotificationPermission() async {
    if (_disposed || _isRequestingPermission) {
      return _permissionStatus;
    }
    _isRequestingPermission = true;
    notifyListeners();

    try {
      final NotificationPermissionStatus nextStatus = await _reminderService
          .requestPermission();
      if (_disposed) {
        return nextStatus;
      }

      if (health is StorageHealthReady &&
          !settings.notificationsPermissionPrompted) {
        await _habitRepository.updateSettings(
          settings.copyWith(notificationsPermissionPrompted: true),
        );
      }

      if (nextStatus == NotificationPermissionStatus.granted &&
          health is StorageHealthReady) {
        await _reminderService.reconcileAll(
          snapshot.activeHabits,
          resolvedTodayHabitIds: _resolvedTodayHabitIds(snapshot),
        );
      }
      await refreshEnvironmentStatus();
      return _permissionStatus;
    } finally {
      _isRequestingPermission = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  /// Opens Android exact-alarm settings or refreshes status, reconciling
  /// reminders when exact alarms become granted.
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() async {
    if (_disposed || _isRequestingPermission) {
      return _exactAlarmStatus;
    }
    _isRequestingPermission = true;
    notifyListeners();

    try {
      final ExactAlarmPermissionStatus nextStatus = await _reminderService
          .requestExactAlarmPermission();
      if (_disposed) {
        return nextStatus;
      }

      if (nextStatus == ExactAlarmPermissionStatus.granted &&
          _permissionStatus == NotificationPermissionStatus.granted &&
          health is StorageHealthReady) {
        await _reminderService.reconcileAll(
          snapshot.activeHabits,
          resolvedTodayHabitIds: _resolvedTodayHabitIds(snapshot),
        );
      }
      await refreshEnvironmentStatus();
      return _exactAlarmStatus;
    } finally {
      _isRequestingPermission = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  /// Manually reconciles all active habit reminders with the OS scheduler.
  Future<Result<NotificationSyncOutcome>> resyncReminders() async {
    if (resyncRemindersCommand.running || _disposed) {
      return Result<NotificationSyncOutcome>.error(
        AppException.fromCode(DomainErrorCode.notificationScheduleFailed),
      );
    }
    await resyncRemindersCommand.execute();
    return resyncRemindersCommand.result ??
        Result<NotificationSyncOutcome>.error(
          AppException.fromCode(DomainErrorCode.notificationScheduleFailed),
        );
  }

  /// Updates the live search query on the Archived Habits screen.
  void setArchivedSearchQuery(String query) {
    if (_disposed || _archivedSearchQuery == query) {
      return;
    }
    _archivedSearchQuery = query;
    notifyListeners();
  }

  /// Clears the active archived habits search query.
  void clearArchivedSearch() {
    if (_disposed || _archivedSearchQuery.isEmpty) {
      return;
    }
    _archivedSearchQuery = '';
    notifyListeners();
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

  Set<String> _resolvedTodayHabitIds(HabitStoreSnapshot snap) {
    final LocalDate today = LocalDate.today(_clock);
    return <String>{
      for (final Habit habit in snap.activeHabits)
        if (snap.statusOn(habit.id, today) != HabitTodayStatus.pending)
          habit.id,
    };
  }

  Future<Result<NotificationSyncOutcome>> _performResyncReminders() async {
    final NotificationSyncOutcome outcome = await _reminderService.reconcileAll(
      snapshot.activeHabits,
      resolvedTodayHabitIds: _resolvedTodayHabitIds(snapshot),
    );
    await refreshEnvironmentStatus();
    if (outcome.warning != null) {
      return Result<NotificationSyncOutcome>.error(outcome.warning!);
    }
    return Result<NotificationSyncOutcome>.ok(outcome);
  }

  Future<Result<void>> _performDeleteHabit(String habitId) async {
    final Result<void> result = await _habitRepository.deleteHabit(habitId);
    if (result is Ok<void>) {
      await _reminderService.cancelHabit(habitId);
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
      );
    }
    return result;
  }

  void _onChildChanged() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _habitRepository.snapshot.removeListener(_onChildChanged);
    retryLoadCommand
      ..removeListener(_onChildChanged)
      ..dispose();
    resetCorruptedStorageCommand
      ..removeListener(_onChildChanged)
      ..dispose();
    deleteHabitCommand
      ..removeListener(_onChildChanged)
      ..dispose();
    resyncRemindersCommand
      ..removeListener(_onChildChanged)
      ..dispose();
    super.dispose();
  }
}
