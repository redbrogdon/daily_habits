import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'config/app_dependencies.dart';
import 'config/app_env.dart';
import 'data/repositories/habit_repository.dart';
import 'data/repositories/local_habit_repository.dart';
import 'data/services/local_storage_service.dart';
import 'data/services/notification_action_bridge.dart';
import 'data/services/reminder_notification_service.dart';
import 'domain/errors/domain_error.dart';
import 'domain/logic/habit_validator.dart';
import 'domain/models/habit.dart';
import 'domain/models/habit_settings.dart';
import 'domain/models/habit_today_status.dart';
import 'domain/models/local_date.dart';
import 'routing/app_router.dart';
import 'routing/routes.dart';
import 'ui/core/themes/app_theme.dart';
import 'ui/history/view_models/history_view_model.dart';
import 'ui/settings/view_models/settings_view_model.dart';
import 'ui/today/view_models/today_view_model.dart';
import 'utils/result.dart';

/// Root Flutter widget configuring dependency scope, Material 3 themes,
/// lifecycle date/timezone/exact-alarm reconciliation, two-phase Android
/// native action replay, and declarative `go_router` navigation for Daily
/// Habits.
final class const DailyHabitsApp({
  /// On-device versioned JSON persistence service injected at startup.
  required final LocalStorageService localStorageService,

  /// Optional pre-built [HabitRepository] (defaults to [LocalHabitRepository]).
  final HabitRepository? habitRepository,

  /// Optional pre-built [ReminderNotificationService] (defaults to platform
  /// factory selecting mobile vs. unsupported no-op).
  final ReminderNotificationService? reminderNotificationService,

  /// Optional deterministic clock override for testing date rollovers.
  final DateTime Function()? clock,

  /// Optional theme mode override (defaults to persisted [HabitSettings]).
  final ThemeMode? themeMode,

  /// Initial route path opened when launching the router.
  final String initialLocation = Routes.home,
  super.key,
}) extends StatefulWidget {
  /// Creates a [DailyHabitsApp].
  this;

  @override
  State<DailyHabitsApp> createState() => _DailyHabitsAppState();
}

final class _DailyHabitsAppState extends State<DailyHabitsApp>
    with WidgetsBindingObserver {
  late final DateTime Function() _clock;
  late final HabitRepository _habitRepository;
  late final bool _ownsHabitRepository;
  late final ReminderNotificationService _reminderService;
  late final NotificationActionBridge _notificationActionBridge;
  late final TodayViewModel _todayViewModel;
  late final HistoryViewModel _historyViewModel;
  late final SettingsViewModel _settingsViewModel;
  late final GoRouter _router;

  NotificationPermissionStatus _lastObservedPermission =
      NotificationPermissionStatus.notDetermined;
  ExactAlarmPermissionStatus _lastObservedExactAlarmStatus =
      ExactAlarmPermissionStatus.notApplicable;
  LocalDate? _lastReconciledDate;
  late StorageHealthState _previousHealth;
  bool _hasBootstrapped = false;
  Future<void>? _activeReload;
  bool _pendingReload = false;
  Future<void>? _activePendingDrain;
  bool _pendingDrainQueued = false;
  bool _isHandlingResume = false;
  bool _resumePending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _clock = widget.clock ?? DateTime.now;
    _ownsHabitRepository = widget.habitRepository == null;
    _habitRepository =
        widget.habitRepository ??
        LocalHabitRepository(
          storage: widget.localStorageService,
          clock: _clock,
        );
    _previousHealth = _habitRepository.snapshot.value.health;
    _habitRepository.snapshot.addListener(_onRepositorySnapshotChanged);

    _reminderService =
        widget.reminderNotificationService ??
        createPlatformReminderNotificationService();

    _todayViewModel = TodayViewModel(
      habitRepository: _habitRepository,
      reminderService: _reminderService,
      clock: _clock,
    );
    _historyViewModel = HistoryViewModel(
      habitRepository: _habitRepository,
      reminderService: _reminderService,
      clock: _clock,
    );
    _settingsViewModel = SettingsViewModel(
      habitRepository: _habitRepository,
      reminderService: _reminderService,
      clock: _clock,
    );

    _router = createAppRouter(
      habitRepository: _habitRepository,
      reminderService: _reminderService,
      todayViewModel: _todayViewModel,
      historyViewModel: _historyViewModel,
      settingsViewModel: _settingsViewModel,
      clock: _clock,
      initialLocation: widget.initialLocation,
    );

    _notificationActionBridge = NotificationActionBridge(
      onHabitCompleted: _handleBackgroundHabitCompleted,
    );

    unawaited(_bootstrap());
  }

  void _onRepositorySnapshotChanged() {
    final StorageHealthState nextHealth =
        _habitRepository.snapshot.value.health;
    final bool transitionedToReady =
        _previousHealth is! StorageHealthReady &&
        nextHealth is StorageHealthReady;
    _previousHealth = nextHealth;

    if (transitionedToReady && _hasBootstrapped && !_isHandlingResume) {
      unawaited(_recoverAndReconcile());
    }
  }

  Future<void> _recoverAndReconcile() async {
    await _drainPendingNativeActions();
    if (!mounted) {
      return;
    }
    await _reconcileRemindersAndTimezone();
  }

  Future<void> _bootstrap() async {
    final Result<HabitStoreSnapshot> loadResult = await _habitRepository.load();
    if (!mounted) {
      return;
    }

    await _reminderService.initialize(
      onNotificationTap: _handleNotificationTap,
      onEndOfDayReminderTap: _handleEndOfDayReminderTap,
      onMarkHabitDone: _handleNotificationMarkDone,
      onSkipHabitToday: _handleNotificationSkipToday,
      onSnoozeHabit: _handleNotificationSnooze,
      onPendingNativeActions: _handlePendingNativeActions,
    );
    if (!mounted) {
      return;
    }

    _previousHealth = _habitRepository.snapshot.value.health;
    if (loadResult is Error<HabitStoreSnapshot>) {
      _hasBootstrapped = true;
      return;
    }

    // Two-phase drain MUST run before reconcileAll so offline native Done /
    // Skipped taps update HabitRepository before alarms are reconciled.
    await _drainPendingNativeActions();
    if (!mounted) {
      return;
    }

    await _reconcileRemindersAndTimezone();
    if (!mounted) {
      return;
    }
    _hasBootstrapped = true;
  }

  Future<void> _reloadRepositoryCoalesced() {
    final Future<void>? inFlight = _activeReload;
    if (inFlight != null) {
      _pendingReload = true;
      return inFlight;
    }
    final Future<void> run = _drainReloadQueue();
    _activeReload = run;
    return run;
  }

  Future<void> _drainReloadQueue() async {
    try {
      do {
        _pendingReload = false;
        if (!mounted) {
          return;
        }
        await _habitRepository.reload();
      } while (_pendingReload && mounted);
    } finally {
      _activeReload = null;
    }
  }

  Future<void> _drainPendingNativeActions() {
    final Future<void>? inFlight = _activePendingDrain;
    if (inFlight != null) {
      _pendingDrainQueued = true;
      return inFlight;
    }
    final Future<void> run = _runPendingNativeActionsDrain();
    _activePendingDrain = run;
    return run;
  }

  Future<void> _runPendingNativeActionsDrain() async {
    try {
      do {
        _pendingDrainQueued = false;
        if (!mounted) {
          return;
        }
        if (_habitRepository.snapshot.value.health is! StorageHealthReady) {
          // Fail-closed: never acknowledge or mutate while storage is corrupted.
          return;
        }
        final List<PendingNativeReminderAction> actions = await _reminderService
            .getPendingNativeActions();
        if (!mounted || actions.isEmpty) {
          return;
        }
        if (_habitRepository.snapshot.value.health is! StorageHealthReady) {
          return;
        }

        final List<String> ackIds = <String>[];
        for (final PendingNativeReminderAction action in actions) {
          if (!mounted) {
            return;
          }
          final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
          if (snap.health is! StorageHealthReady) {
            break;
          }
          if (!HabitValidator.isValidHabitId(action.habitId)) {
            ackIds.add(action.id);
            continue;
          }
          final Habit? habit = snap.habitById(action.habitId);
          if (habit == null || habit.isArchived) {
            ackIds.add(action.id);
            continue;
          }

          final bool shouldAck = await _replaySingleNativeAction(
            action: action,
            habit: habit,
            snapshot: snap,
          );
          if (shouldAck) {
            ackIds.add(action.id);
          }
        }

        if (!mounted) {
          return;
        }
        if (ackIds.isNotEmpty) {
          await _reminderService.acknowledgePendingNativeActions(ackIds);
          if (!mounted) {
            return;
          }
          final HabitStoreSnapshot freshSnap = _habitRepository.snapshot.value;
          if (freshSnap.health is StorageHealthReady &&
              freshSnap.settings.endOfDayReminder != null) {
            await _reminderService.syncEndOfDayReminder(
              freshSnap.settings.endOfDayReminder,
              activeHabits: freshSnap.activeHabits,
              resolvedTodayHabitIds: _resolvedTodayHabitIds(freshSnap),
            );
            if (!mounted) {
              return;
            }
          }
          _todayViewModel.refreshDate();
          _historyViewModel.refreshDate();
        }
      } while (_pendingDrainQueued && mounted);
    } finally {
      _activePendingDrain = null;
    }
  }

  Future<bool> _replaySingleNativeAction({
    required PendingNativeReminderAction action,
    required Habit habit,
    required HabitStoreSnapshot snapshot,
  }) async {
    if (action.actionId == kNotificationActionMarkDone) {
      final Result<HabitTodayStatus> result = await _habitRepository
          .setHabitDayStatus(
            habitId: action.habitId,
            date: action.date,
            status: HabitTodayStatus.completed,
          );
      return _shouldAcknowledgeReplayResult(result);
    }

    if (action.actionId == kNotificationActionSkipToday) {
      final LocalDate today = LocalDate.today(_clock);
      if (action.date == today) {
        if (!habit.schedule.isScheduledOn(today)) {
          return true;
        }
        final Result<HabitTodayStatus> result = await _habitRepository
            .setHabitDayStatus(
              habitId: action.habitId,
              date: today,
              status: HabitTodayStatus.skipped,
            );
        return _shouldAcknowledgeReplayResult(result);
      }
      if (action.date.isBefore(today) &&
          snapshot.isCompleted(action.habitId, action.date)) {
        final Result<HabitTodayStatus> result = await _habitRepository
            .setHabitDayStatus(
              habitId: action.habitId,
              date: action.date,
              status: HabitTodayStatus.pending,
            );
        return _shouldAcknowledgeReplayResult(result);
      }
      return true;
    }

    // Unknown action IDs are safely discarded.
    return true;
  }

  bool _shouldAcknowledgeReplayResult(Result<HabitTodayStatus> result) {
    switch (result) {
      case Ok<HabitTodayStatus>():
        return true;
      case Error<HabitTodayStatus>(:final Exception error):
        if (error is AppException) {
          final bool transientStorageFailure =
              error.code == DomainErrorCode.storageReadFailed ||
              error.code == DomainErrorCode.storageWriteFailed ||
              error.code == DomainErrorCode.storageCorrupted;
          return !transientStorageFailure;
        }
        return false;
    }
  }

  Set<String> _resolvedTodayHabitIds(HabitStoreSnapshot snap) {
    final LocalDate today = LocalDate.today(_clock);
    return <String>{
      for (final Habit habit in snap.activeHabits)
        if (snap.statusOn(habit.id, today) != HabitTodayStatus.pending)
          habit.id,
    };
  }

  Future<void> _reconcileRemindersAndTimezone() async {
    final NotificationPermissionStatus permission = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus exactAlarm = await _reminderService
        .getExactAlarmPermissionStatus();
    if (!mounted) {
      return;
    }
    _lastObservedPermission = permission;
    _lastObservedExactAlarmStatus = exactAlarm;

    final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
    if (snap.health is! StorageHealthReady) {
      return;
    }
    if (permission == NotificationPermissionStatus.granted) {
      await _reminderService.reconcileAll(
        snap.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(snap),
        endOfDayReminder: snap.settings.endOfDayReminder,
      );
      if (!mounted) {
        return;
      }
      _lastReconciledDate = LocalDate.today(_clock);
    }

    await _syncTimezoneSettingIfChanged();
  }

  Future<void> _handleAppResumed() async {
    _todayViewModel.refreshDate();
    _historyViewModel.refreshDate();

    if (!_hasBootstrapped) {
      return;
    }
    if (_isHandlingResume) {
      _resumePending = true;
      return;
    }
    _isHandlingResume = true;
    try {
      do {
        _resumePending = false;
        await _performResumeSync();
      } while (_resumePending && mounted);
    } finally {
      _isHandlingResume = false;
    }
  }

  Future<void> _performResumeSync() async {
    if (!mounted) {
      return;
    }
    _todayViewModel.refreshDate();
    _historyViewModel.refreshDate();

    final bool wasReady =
        _habitRepository.snapshot.value.health is StorageHealthReady;
    await _reloadRepositoryCoalesced();
    if (!mounted) {
      return;
    }
    if (_habitRepository.snapshot.value.health is! StorageHealthReady) {
      return;
    }
    final bool recoveredToReady = !wasReady;

    await _drainPendingNativeActions();
    if (!mounted) {
      return;
    }

    final NotificationPermissionStatus nextPermission = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus nextExactAlarm = await _reminderService
        .getExactAlarmPermissionStatus();
    if (!mounted) {
      return;
    }
    final bool permissionBecameGranted =
        _lastObservedPermission != NotificationPermissionStatus.granted &&
        nextPermission == NotificationPermissionStatus.granted;
    final bool exactAlarmBecameGranted =
        _lastObservedExactAlarmStatus != ExactAlarmPermissionStatus.granted &&
        nextExactAlarm == ExactAlarmPermissionStatus.granted;
    _lastObservedPermission = nextPermission;
    _lastObservedExactAlarmStatus = nextExactAlarm;

    final String? currentTz = await _reminderService
        .currentTimezoneIdentifier();
    if (!mounted) {
      return;
    }

    final HabitStoreSnapshot freshSnap = _habitRepository.snapshot.value;
    if (freshSnap.health is! StorageHealthReady) {
      return;
    }
    final String? previousTz = freshSnap.settings.lastKnownTimezone;
    final bool timezoneChanged = currentTz != null && currentTz != previousTz;
    final LocalDate today = LocalDate.today(_clock);
    final bool dateRolledOver =
        _lastReconciledDate != null && _lastReconciledDate != today;
    final bool shouldReconcile =
        timezoneChanged ||
        permissionBecameGranted ||
        exactAlarmBecameGranted ||
        recoveredToReady ||
        dateRolledOver;
    if (!shouldReconcile) {
      return;
    }

    if (nextPermission == NotificationPermissionStatus.granted) {
      await _reminderService.reconcileAll(
        freshSnap.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(freshSnap),
        endOfDayReminder: freshSnap.settings.endOfDayReminder,
      );
      if (!mounted) {
        return;
      }
      _lastReconciledDate = today;
    }
    if (!timezoneChanged) {
      return;
    }
    final HabitStoreSnapshot latestSnap = _habitRepository.snapshot.value;
    if (latestSnap.health is! StorageHealthReady) {
      return;
    }
    await _habitRepository.updateSettings(
      latestSnap.settings.copyWith(lastKnownTimezone: currentTz),
    );
  }

  Future<void> _syncTimezoneSettingIfChanged() async {
    if (_habitRepository.snapshot.value.health is! StorageHealthReady) {
      return;
    }
    final String? currentTz = await _reminderService
        .currentTimezoneIdentifier();
    if (!mounted || currentTz == null) {
      return;
    }
    final HabitStoreSnapshot freshSnap = _habitRepository.snapshot.value;
    if (freshSnap.health is! StorageHealthReady) {
      return;
    }
    final HabitSettings currentSettings = freshSnap.settings;
    if (currentTz != currentSettings.lastKnownTimezone) {
      await _habitRepository.updateSettings(
        currentSettings.copyWith(lastKnownTimezone: currentTz),
      );
    }
  }

  void _handleBackgroundHabitCompleted(String habitId) {
    if (!mounted) {
      return;
    }
    unawaited(_reloadFromBackgroundSync());
  }

  void _handlePendingNativeActions() {
    if (!mounted) {
      return;
    }
    unawaited(_drainPendingNativeActions());
  }

  Future<void> _reloadFromBackgroundSync() async {
    if (!mounted) {
      return;
    }
    _todayViewModel.refreshDate();
    _historyViewModel.refreshDate();
    await _reloadRepositoryCoalesced();
  }

  void _handleNotificationMarkDone(String habitId) {
    if (!mounted || !HabitValidator.isValidHabitId(habitId)) {
      return;
    }
    unawaited(
      _performNotificationAction(
        habitId: habitId,
        targetStatus: HabitTodayStatus.completed,
      ),
    );
  }

  void _handleNotificationSkipToday(String habitId) {
    if (!mounted || !HabitValidator.isValidHabitId(habitId)) {
      return;
    }
    unawaited(
      _performNotificationAction(
        habitId: habitId,
        targetStatus: HabitTodayStatus.skipped,
      ),
    );
  }

  void _handleNotificationSnooze(String habitId) {
    if (!mounted || !HabitValidator.isValidHabitId(habitId)) {
      return;
    }
    unawaited(_performNotificationSnooze(habitId));
  }

  Future<void> _performNotificationSnooze(String habitId) async {
    if (!mounted) {
      return;
    }
    final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
    if (snap.health is! StorageHealthReady) {
      return;
    }
    final Habit? habit = snap.habitById(habitId);
    if (habit == null || habit.isArchived || habit.reminder == null) {
      return;
    }
    await _reminderService.snoozeHabit(habit);
  }

  Future<void> _performNotificationAction({
    required String habitId,
    required HabitTodayStatus targetStatus,
  }) async {
    if (!mounted) {
      return;
    }
    final StorageHealthState initialHealth =
        _habitRepository.snapshot.value.health;
    if (initialHealth is StorageHealthCorrupted) {
      return;
    }
    if (initialHealth is StorageHealthReady) {
      await _reloadRepositoryCoalesced();
    } else {
      final Result<HabitStoreSnapshot> loadResult = await _habitRepository
          .load();
      if (!mounted || loadResult is! Ok<HabitStoreSnapshot>) {
        return;
      }
    }
    if (!mounted) {
      return;
    }
    final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
    if (snap.health is! StorageHealthReady) {
      return;
    }
    final Habit? habit = snap.habitById(habitId);
    if (habit == null || habit.isArchived) {
      return;
    }
    final LocalDate today = LocalDate.today(_clock);
    if (targetStatus == HabitTodayStatus.skipped &&
        !habit.schedule.isScheduledOn(today)) {
      return;
    }
    final Result<HabitTodayStatus> statusResult = await _habitRepository
        .setHabitDayStatus(habitId: habitId, date: today, status: targetStatus);
    if (!mounted) {
      return;
    }
    if (statusResult is Ok<HabitTodayStatus>) {
      if (habit.reminder != null) {
        await _reminderService.syncHabit(habit, isResolvedToday: true);
        if (!mounted) {
          return;
        }
      }
      final HabitStoreSnapshot updatedSnap = _habitRepository.snapshot.value;
      if (updatedSnap.settings.endOfDayReminder != null) {
        await _reminderService.syncEndOfDayReminder(
          updatedSnap.settings.endOfDayReminder,
          activeHabits: updatedSnap.activeHabits,
          resolvedTodayHabitIds: _resolvedTodayHabitIds(updatedSnap),
        );
        if (!mounted) {
          return;
        }
      }
    }
    _todayViewModel.refreshDate();
    _historyViewModel.refreshDate();
  }

  void _handleNotificationTap(String habitId) {
    if (!mounted) {
      return;
    }
    if (!HabitValidator.isValidHabitId(habitId)) {
      _router.go(Routes.home);
      return;
    }
    final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
    if (snap.health is StorageHealthReady && snap.habitById(habitId) != null) {
      _router.go(Routes.home);
      unawaited(_router.push(Routes.habitDetail(habitId)));
    } else {
      _router.go(Routes.home);
    }
  }

  void _handleEndOfDayReminderTap() {
    if (!mounted) {
      return;
    }
    _router.go(Routes.home);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_handleAppResumed());
    }
  }

  @override
  void dispose() {
    _notificationActionBridge.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _habitRepository.snapshot.removeListener(_onRepositorySnapshotChanged);
    _router.dispose();
    _todayViewModel.dispose();
    _historyViewModel.dispose();
    _settingsViewModel.dispose();
    if (_ownsHabitRepository) {
      _habitRepository.dispose();
    }
    super.dispose();
  }

  ThemeMode _toFlutterThemeMode(AppThemeMode mode) => switch (mode) {
    AppThemeMode.system => ThemeMode.system,
    AppThemeMode.light => ThemeMode.light,
    AppThemeMode.dark => ThemeMode.dark,
  };

  @override
  Widget build(BuildContext context) {
    return AppDependencies(
      localStorageService: widget.localStorageService,
      habitRepository: _habitRepository,
      reminderNotificationService: _reminderService,
      clock: _clock,
      child: ValueListenableBuilder<HabitStoreSnapshot>(
        valueListenable: _habitRepository.snapshot,
        builder: (BuildContext context, HabitStoreSnapshot snap, Widget? _) {
          final ThemeMode resolvedThemeMode =
              widget.themeMode ?? _toFlutterThemeMode(snap.settings.themeMode);
          final String presetId = snap.settings.themePresetId;

          return MaterialApp.router(
            title: AppEnv.appDisplayName,
            debugShowCheckedModeBanner: false,
            themeMode: resolvedThemeMode,
            theme: AppTheme.light(presetId: presetId),
            darkTheme: AppTheme.dark(presetId: presetId),
            routerConfig: _router,
          );
        },
      ),
    );
  }
}
