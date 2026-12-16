import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);
const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);

Habit _sampleHabit({
  required String id,
  required String title,
  HabitReminder? reminder,
  DateTime? archivedAt,
}) => Habit(
  id: id,
  title: title,
  note: '',
  schedule: const HabitSchedule.daily(),
  reminder: reminder,
  sortOrder: 0,
  isArchived: archivedAt != null,
  createdAt: DateTime.utc(2026, 6, 1, 8, 0),
  updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
  archivedAt: archivedAt,
);

void main() {
  group('SettingsViewModel', () {
    test(
      'exposes appearance defaults and persists themeMode & themePresetId',
      () async {
        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        check(vm.themeMode).equals(AppThemeMode.system);
        check(vm.themePresetId).equals(kDefaultThemePresetId);

        // Persist dark mode.
        final Result<HabitSettings> modeResult = await vm.setThemeMode(
          AppThemeMode.dark,
        );
        check(modeResult).isA<Ok<HabitSettings>>();
        check(vm.themeMode).equals(AppThemeMode.dark);
        check(repository.snapshot.value.settings.themeMode)
            .equals(AppThemeMode.dark);

        // Persist preset ID.
        final Result<HabitSettings> presetResult = await vm.setThemePresetId(
          'midnight-obsidian',
        );
        check(presetResult).isA<Ok<HabitSettings>>();
        check(vm.themePresetId).equals('midnight-obsidian');
        check(repository.snapshot.value.settings.themePresetId)
            .equals('midnight-obsidian');

        // Invalid preset ID fails validation.
        final Result<HabitSettings> badPresetResult = await vm.setThemePresetId(
          'Bad Preset!',
        );
        check(badPresetResult)
            .isA<Error<HabitSettings>>()
            .has('error', (Error<HabitSettings> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException a) => a.code)
            .equals(DomainErrorCode.storageWriteFailed);
        check(vm.themePresetId).equals('midnight-obsidian');
      },
    );

    test('requests notification & exact alarm permissions, persists prompted flag, '
        'and reconciles active unresolved habits', () async {
      final Habit h1 = _sampleHabit(
        id: 'h1',
        title: 'Morning stretch',
        reminder: const HabitReminder(hour: 8, minute: 0),
      );
      final Habit h2 = _sampleHabit(
        id: 'h2',
        title: 'Read book',
        reminder: const HabitReminder(hour: 21, minute: 0),
      );
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[h1, h2],
        initialCompletions: <LocalDate, Set<String>>{
          _monday: <String>{'h1'},
        },
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.notDetermined,
            permissionAfterRequest: NotificationPermissionStatus.granted,
            exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            exactAlarmAfterRequest: ExactAlarmPermissionStatus.granted,
            timezoneIdentifier: 'America/New_York',
          );
      final SettingsViewModel vm = SettingsViewModel(
        habitRepository: repository,
        reminderService: reminderService,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repository.dispose();
      });

      await Future<void>.delayed(Duration.zero);
      check(vm.remindersSupported).isTrue;
      check(vm.permissionStatus)
          .equals(NotificationPermissionStatus.notDetermined);
      check(vm.exactAlarmStatus).equals(ExactAlarmPermissionStatus.denied);
      check(vm.currentTimezone).equals('America/New_York');

      // Request notifications -> granted, marks prompted=true, reconciles with h1 resolved today.
      final NotificationPermissionStatus granted = await vm
          .requestNotificationPermission();
      check(granted).equals(NotificationPermissionStatus.granted);
      check(repository.snapshot.value.settings.notificationsPermissionPrompted)
          .isTrue;
      check(reminderService.reconcileCallCount).equals(1);
      check(reminderService.reconcileResolvedSets.last.toList())
          .deepEquals(<String>['h1']);

      // Request exact alarms -> granted and reconciles again.
      final ExactAlarmPermissionStatus exact = await vm
          .requestExactAlarmPermission();
      check(exact).equals(ExactAlarmPermissionStatus.granted);
      check(reminderService.reconcileCallCount).equals(2);
    });

    test('recheckOnResume reconciles when OS notification permission becomes granted', () async {
      final Habit h1 = _sampleHabit(
        id: 'h1',
        title: 'Morning stretch',
        reminder: const HabitReminder(hour: 8, minute: 0),
      );
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[h1],
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.denied,
          );
      final SettingsViewModel vm = SettingsViewModel(
        habitRepository: repository,
        reminderService: reminderService,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repository.dispose();
      });

      await Future<void>.delayed(Duration.zero);
      check(reminderService.reconcileCallCount).equals(0);

      reminderService.permissionStatus = NotificationPermissionStatus.granted;
      await vm.recheckOnResume();

      check(vm.permissionStatus).equals(NotificationPermissionStatus.granted);
      check(reminderService.reconcileCallCount).equals(1);
    });

    test(
      'restoreHabit and deleteHabit sync/cancel reminders cleanly',
      () async {
        final Habit archived = _sampleHabit(
          id: 'h_arch',
          title: 'Evening walk',
          reminder: const HabitReminder(hour: 19, minute: 0),
          archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[archived],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        check(vm.activeHabitCount).equals(0);
        check(vm.archivedHabitCount).equals(1);

        final Result<Habit> restoreResult = await vm.restoreHabit('h_arch');
        check(restoreResult).isA<Ok<Habit>>();
        check(vm.activeHabitCount).equals(1);
        check(vm.archivedHabitCount).equals(0);
        check(reminderService.syncCalls.length).equals(1);
        check(reminderService.syncCalls.last.isResolvedToday).isFalse;

        await repository.archiveHabit('h_arch');
        final Result<void> deleteResult = await vm.deleteHabit('h_arch');
        check(deleteResult).isA<Ok<void>>();
        check(repository.snapshot.value.habitById('h_arch')).isNull;
        check(reminderService.cancelledIds)
            .contains(notificationIdForHabitSlot('h_arch', 0));
      },
    );

    test(
      'recheckOnResume reconciles when exactAlarm transitions denied -> granted '
      'and AppTheme.presetForId falls back safely on unknown slugs',
      () async {
        final Habit h1 = _sampleHabit(
          id: 'h1',
          title: 'Morning stretch',
          reminder: const HabitReminder(hour: 8, minute: 0),
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        await Future<void>.delayed(Duration.zero);
        check(reminderService.reconcileCallCount).equals(0);

        reminderService.exactAlarmStatus = ExactAlarmPermissionStatus.granted;
        await vm.recheckOnResume();

        check(vm.exactAlarmStatus).equals(ExactAlarmPermissionStatus.granted);
        check(reminderService.reconcileCallCount).equals(1);

        check(AppTheme.presetForId(null).id).equals(AppTheme.defaultPreset.id);
        check(AppTheme.presetForId('nonexistent-preset').id)
            .equals(AppTheme.defaultPreset.id);
        check(AppTheme.presetForId('midnight-obsidian').id)
            .equals('midnight-obsidian');
      },
    );

    test('toggles and configures end-of-day reminder, prompts permission when '
        'notDetermined, remembers chosen time across off/on, and forwards to reconcileAll', () async {
      final FakeHabitRepository repository = FakeHabitRepository(
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.notDetermined,
            permissionAfterRequest: NotificationPermissionStatus.granted,
            exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            exactAlarmAfterRequest: ExactAlarmPermissionStatus.granted,
          );
      final SettingsViewModel vm = SettingsViewModel(
        habitRepository: repository,
        reminderService: reminderService,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repository.dispose();
      });

      await Future<void>.delayed(Duration.zero);
      check(vm.isEndOfDayReminderEnabled).isFalse;
      check(vm.endOfDayReminder).isNull;
      check(vm.effectiveEndOfDayReminderTime)
          .equals(const HabitReminder(hour: 20, minute: 0));

      // Enabling requests notDetermined permission, persists 20:00, and syncs.
      final Result<HabitSettings> enableResult = await vm
          .setEndOfDayReminderEnabled(enabled: true);
      check(enableResult).isA<Ok<HabitSettings>>();
      check(reminderService.permissionRequestCount).equals(1);
      check(repository.snapshot.value.settings.notificationsPermissionPrompted)
          .isTrue;
      check(vm.isEndOfDayReminderEnabled).isTrue;
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(reminderService.scheduledEndOfDayTrigger).isNotNull();
      check(reminderService.scheduledEndOfDayTrigger!.hour).equals(20);
      check(reminderService.scheduledEndOfDayTrigger!.minute).equals(0);

      // Update activation time to 21:45.
      final Result<HabitSettings> timeResult = await vm.setEndOfDayReminderTime(
        hour: 21,
        minute: 45,
      );
      check(timeResult).isA<Ok<HabitSettings>>();
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 45));
      check(reminderService.scheduledEndOfDayTrigger).isNotNull();
      check(reminderService.scheduledEndOfDayTrigger!.hour).equals(21);
      check(reminderService.scheduledEndOfDayTrigger!.minute).equals(45);

      // Disable -> persists null and cancels platform schedule, while
      // remembering 21:45 if re-enabled in the same session.
      final Result<HabitSettings> disableResult = await vm
          .setEndOfDayReminderEnabled(enabled: false);
      check(disableResult).isA<Ok<HabitSettings>>();
      check(vm.isEndOfDayReminderEnabled).isFalse;
      check(vm.endOfDayReminder).isNull;
      check(reminderService.scheduledEndOfDayTrigger).isNull;
      check(vm.effectiveEndOfDayReminderTime)
          .equals(const HabitReminder(hour: 21, minute: 45));

      // Re-enable -> restores 21:45 without re-prompting OS permission.
      check(await vm.setEndOfDayReminderEnabled(enabled: true))
          .isA<Ok<HabitSettings>>();
      check(reminderService.permissionRequestCount).equals(1);
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 45));

      // Permission/resume/reset reconciliations forward endOfDayReminder.
      reminderService.exactAlarmStatus = ExactAlarmPermissionStatus.granted;
      await vm.recheckOnResume();
      check(reminderService.reconcileEndOfDayReminders.last)
          .equals(const HabitReminder(hour: 21, minute: 45));

      await vm.requestExactAlarmPermission();
      check(reminderService.reconcileEndOfDayReminders.last)
          .equals(const HabitReminder(hour: 21, minute: 45));

      // Storage write failure rolls back cleanly without syncing platform.
      repository.nextErrorCode = DomainErrorCode.storageWriteFailed;
      final Result<HabitSettings> failedTime = await vm.setEndOfDayReminderTime(
        hour: 19,
        minute: 0,
      );
      check(failedTime).isA<Error<HabitSettings>>();
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 45));
      check(reminderService.scheduledEndOfDayTrigger).isNotNull();
      check(reminderService.scheduledEndOfDayTrigger!.hour).equals(21);
      check(reminderService.scheduledEndOfDayTrigger!.minute).equals(45);
    });

    test('rejects invalid end-of-day times, falls back to reconcileAll when '
        'syncEndOfDayReminder yields 0 slots while granted, and avoids re-prompting denied permission', () async {
      final Habit h1 = _sampleHabit(
        id: 'h1',
        title: 'Morning stretch',
        reminder: const HabitReminder(hour: 8, minute: 0),
      );
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[h1],
        clock: _mondayClock,
      );
      final FakeReminderNotificationService innerZeroSlot =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
          );
      final _ZeroSlotEndOfDayReminderService zeroSlotService =
          _ZeroSlotEndOfDayReminderService(innerZeroSlot);
      final SettingsViewModel vm = SettingsViewModel(
        habitRepository: repository,
        reminderService: zeroSlotService,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repository.dispose();
      });

      await Future<void>.delayed(Duration.zero);

      // Invalid wall-clock times fail cleanly without updating settings.
      for (final (int hour, int minute) in const <(int, int)>[
        (-1, 0),
        (24, 0),
        (20, -1),
        (20, 60),
      ]) {
        final Result<HabitSettings> bad = await vm.setEndOfDayReminderTime(
          hour: hour,
          minute: minute,
        );
        check(bad).isA<Error<HabitSettings>>();
        check(vm.endOfDayReminder).isNull;
      }

      // When syncEndOfDayReminder returns 0 slots without warning while
      // granted (simulating iOS 64-slot cap), SettingsViewModel falls back to
      // reconcileAll so the end-of-day reminder claims its reserved slot.
      final Result<HabitSettings> enabled = await vm.setEndOfDayReminderEnabled(
        enabled: true,
      );
      check(enabled).isA<Ok<HabitSettings>>();
      check(innerZeroSlot.reconcileCallCount).equals(1);
      check(innerZeroSlot.reconcileEndOfDayReminders.last)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(innerZeroSlot.scheduledEndOfDayTrigger).isNotNull();

      // When permission is denied and already prompted, enabling persists
      // preference without re-prompting OS dialog.
      final FakeHabitRepository deniedRepo = FakeHabitRepository(
        initialSettings: const HabitSettings(
          notificationsPermissionPrompted: true,
          lastKnownTimezone: 'UTC',
        ),
        clock: _mondayClock,
      );
      final FakeReminderNotificationService deniedService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.denied,
            permissionAfterRequest: NotificationPermissionStatus.denied,
          );
      final SettingsViewModel deniedVm = SettingsViewModel(
        habitRepository: deniedRepo,
        reminderService: deniedService,
        clock: _mondayClock,
      );
      addTearDown(() {
        deniedVm.dispose();
        deniedRepo.dispose();
      });

      await Future<void>.delayed(Duration.zero);
      check(await deniedVm.setEndOfDayReminderEnabled(enabled: true))
          .isA<Ok<HabitSettings>>();
      check(deniedService.permissionRequestCount).equals(0);
      check(deniedVm.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(deniedService.scheduledEndOfDayTrigger).isNull;
    });
  });
}

final class _ZeroSlotEndOfDayReminderService
    implements ReminderNotificationService {
  _ZeroSlotEndOfDayReminderService(this._inner);

  final FakeReminderNotificationService _inner;

  @override
  Future<Result<void>> acknowledgePendingNativeActions(
    List<String> actionIds,
  ) => _inner.acknowledgePendingNativeActions(actionIds);

  @override
  Future<Result<void>> cancelHabit(String habitId) =>
      _inner.cancelHabit(habitId);

  @override
  Future<String?> currentTimezoneIdentifier() =>
      _inner.currentTimezoneIdentifier();

  @override
  Future<ExactAlarmPermissionStatus> getExactAlarmPermissionStatus() =>
      _inner.getExactAlarmPermissionStatus();

  @override
  Future<List<PendingNativeReminderAction>> getPendingNativeActions() =>
      _inner.getPendingNativeActions();

  @override
  Future<NotificationPermissionStatus> getPermissionStatus() =>
      _inner.getPermissionStatus();

  @override
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  }) => _inner.initialize(
    onNotificationTap: onNotificationTap,
    onMarkHabitDone: onMarkHabitDone,
    onSkipHabitToday: onSkipHabitToday,
    onSnoozeHabit: onSnoozeHabit,
    onPendingNativeActions: onPendingNativeActions,
  );

  @override
  Future<NotificationSyncOutcome> reconcileAll(
    List<Habit> habits, {
    Set<String> resolvedTodayHabitIds = const <String>{},
    HabitReminder? endOfDayReminder,
  }) => _inner.reconcileAll(
    habits,
    resolvedTodayHabitIds: resolvedTodayHabitIds,
    endOfDayReminder: endOfDayReminder,
  );

  @override
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() =>
      _inner.requestExactAlarmPermission();

  @override
  Future<NotificationPermissionStatus> requestPermission() =>
      _inner.requestPermission();

  @override
  Future<Result<void>> snoozeHabit(Habit habit) => _inner.snoozeHabit(habit);

  @override
  Future<NotificationSyncOutcome> syncHabit(
    Habit habit, {
    bool isResolvedToday = false,
    bool rearmIfPastToday = false,
  }) => _inner.syncHabit(
    habit,
    isResolvedToday: isResolvedToday,
    rearmIfPastToday: rearmIfPastToday,
  );

  @override
  Future<NotificationSyncOutcome> syncEndOfDayReminder(
    HabitReminder? reminder,
  ) async {
    if (reminder == null) {
      return _inner.syncEndOfDayReminder(null);
    }
    return NotificationSyncOutcome(
      permissionStatus: _inner.permissionStatus,
      scheduledTriggerCount: 0,
      exactAlarmStatus: _inner.exactAlarmStatus,
    );
  }
}
