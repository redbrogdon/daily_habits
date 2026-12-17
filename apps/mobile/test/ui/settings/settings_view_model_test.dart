import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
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

    test('end-of-day reminder defaults to 20:00 off, requests permission once, '
        'persists time changes, and cancels cleanly when disabled', () async {
      final FakeHabitRepository repository = FakeHabitRepository(
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.notDetermined,
            permissionAfterRequest: NotificationPermissionStatus.granted,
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
      check(vm.endOfDayReminderEnabled).isFalse;
      check(vm.endOfDayReminder).isNull;
      check(vm.effectiveEndOfDayReminderTime)
          .equals(const HabitReminder(hour: 20, minute: 0));

      // Enabling transitions permission notDetermined -> granted, persists 20:00,
      // and syncs the OS reminder.
      final Result<HabitSettings> enableResult = await vm
          .setEndOfDayReminderEnabled(enabled: true);
      check(enableResult).isA<Ok<HabitSettings>>();
      check(vm.endOfDayReminderEnabled).isTrue;
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(repository.snapshot.value.settings.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(repository.snapshot.value.settings.notificationsPermissionPrompted)
          .isTrue;
      check(reminderService.permissionRequestCount).equals(1);
      check(reminderService.syncEndOfDayCalls.length).equals(1);
      check(reminderService.syncEndOfDayCalls.last)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(reminderService.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 0));

      // Enabling again while already enabled is an idempotent no-op.
      final Result<HabitSettings> duplicateEnable = await vm
          .setEndOfDayReminderEnabled(enabled: true);
      check(duplicateEnable).isA<Ok<HabitSettings>>();
      check(reminderService.syncEndOfDayCalls.length).equals(1);

      // Changing time updates persisted reminder & reschedules.
      final Result<HabitSettings> timeResult = await vm.setEndOfDayReminderTime(
        hour: 21,
        minute: 30,
      );
      check(timeResult).isA<Ok<HabitSettings>>();
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 30));
      check(vm.effectiveEndOfDayReminderTime)
          .equals(const HabitReminder(hour: 21, minute: 30));
      check(reminderService.syncEndOfDayCalls.length).equals(2);
      check(reminderService.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 30));

      // Out-of-bounds time fails validation without modifying state or service.
      final Result<HabitSettings> invalidTime = await vm
          .setEndOfDayReminderTime(hour: 24, minute: 0);
      check(invalidTime)
          .isA<Error<HabitSettings>>()
          .has('error', (Error<HabitSettings> e) => e.error)
          .isA<AppException>()
          .has('code', (AppException a) => a.code)
          .equals(DomainErrorCode.validationReminderTimeInvalid);
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 30));
      check(reminderService.syncEndOfDayCalls.length).equals(2);

      // Disabling clears persisted reminder, cancels OS notification, and
      // preserves last selected time for re-enabling.
      final Result<HabitSettings> disableResult = await vm
          .setEndOfDayReminderEnabled(enabled: false);
      check(disableResult).isA<Ok<HabitSettings>>();
      check(vm.endOfDayReminderEnabled).isFalse;
      check(vm.endOfDayReminder).isNull;
      check(vm.effectiveEndOfDayReminderTime)
          .equals(const HabitReminder(hour: 21, minute: 30));
      check(repository.snapshot.value.settings.endOfDayReminder).isNull;
      check(reminderService.syncEndOfDayCalls.length).equals(3);
      check(reminderService.syncEndOfDayCalls.last).isNull;
      check(reminderService.endOfDayReminder).isNull;
      check(reminderService.cancelledIds).contains(kEndOfDayNotificationId);

      // Re-enabling restores 21:30 instead of resetting to 20:00.
      final Result<HabitSettings> reenableResult = await vm
          .setEndOfDayReminderEnabled(enabled: true);
      check(reenableResult).isA<Ok<HabitSettings>>();
      check(vm.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 30));
      check(reminderService.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 30));
    });

    test('reconcileAll forwards endOfDayReminder on permission/resume/reset, '
        'respects denied permission without re-prompting, and guards non-ready storage', () async {
      const HabitReminder savedTime = HabitReminder(hour: 19, minute: 45);
      final FakeHabitRepository repository = FakeHabitRepository(
        initialSettings: const HabitSettings(
          lastKnownTimezone: 'UTC',
          notificationsPermissionPrompted: true,
          endOfDayReminder: savedTime,
        ),
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.denied,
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
      check(vm.endOfDayReminderEnabled).isTrue;
      check(vm.endOfDayReminder).equals(savedTime);
      check(vm.effectiveEndOfDayReminderTime).equals(savedTime);

      // Toggling off & back on when permission is denied persists without
      // invoking requestPermission().
      await vm.setEndOfDayReminderEnabled(enabled: false);
      await vm.setEndOfDayReminderEnabled(enabled: true);
      check(reminderService.permissionRequestCount).equals(0);
      check(vm.endOfDayReminder).equals(savedTime);
      check(reminderService.endOfDayReminder).isNull;

      // requestNotificationPermission forwards endOfDayReminder to reconcileAll.
      await vm.requestNotificationPermission();
      check(reminderService.reconcileCallCount).equals(1);
      check(reminderService.endOfDayReminder).equals(savedTime);

      // requestExactAlarmPermission forwards endOfDayReminder to reconcileAll.
      await vm.requestExactAlarmPermission();
      check(reminderService.reconcileCallCount).equals(2);
      check(reminderService.endOfDayReminder).equals(savedTime);

      // recheckOnResume forwards endOfDayReminder when permission becomes granted.
      reminderService.permissionStatus = NotificationPermissionStatus.denied;
      await vm.recheckOnResume();
      reminderService.permissionStatus = NotificationPermissionStatus.granted;
      await vm.recheckOnResume();
      check(reminderService.reconcileCallCount).equals(3);
      check(reminderService.endOfDayReminder).equals(savedTime);

      // Non-ready storage guards end-of-day mutations.
      repository.simulateCorrupted();
      final Result<HabitSettings> corruptedToggle = await vm
          .setEndOfDayReminderEnabled(enabled: false);
      check(corruptedToggle).isA<Error<HabitSettings>>();
      final Result<HabitSettings> corruptedTime = await vm
          .setEndOfDayReminderTime(hour: 18, minute: 0);
      check(corruptedTime).isA<Error<HabitSettings>>();

      // resetCorruptedStorage reconciles with cleared endOfDayReminder (null).
      final Result<HabitStoreSnapshot> resetResult = await vm
          .resetCorruptedStorage();
      check(resetResult).isA<Ok<HabitStoreSnapshot>>();
      check(reminderService.reconcileCallCount).equals(4);
      check(reminderService.endOfDayReminder).isNull;
    });

    test(
      'setEndOfDayReminderEnabled requests OS permission when status is '
      'denied and notificationsPermissionPrompted is false (Android 13+)',
      () async {
        final FakeHabitRepository repository = FakeHabitRepository(
          initialSettings: const HabitSettings(
            notificationsPermissionPrompted: false,
          ),
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
              permissionAfterRequest: NotificationPermissionStatus.granted,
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
        final Result<HabitSettings> result = await vm
            .setEndOfDayReminderEnabled(enabled: true);
        check(result).isA<Ok<HabitSettings>>();
        check(reminderService.permissionRequestCount).equals(1);
        check(
          repository.snapshot.value.settings.notificationsPermissionPrompted,
        ).isTrue;
        check(reminderService.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 0));
      },
    );

    test('conditionally arms and cancels EoD trigger across enable, time edit, '
        'restore, and delete even for habits with reminder == null', () async {
      final Habit completedHabit = _sampleHabit(
        id: 'h_done',
        title: 'Morning stretch',
        reminder: null,
      );
      final Habit archivedNoReminder = _sampleHabit(
        id: 'h_arch_no_rem',
        title: 'Evening walk',
        reminder: null,
        archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
      );
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[completedHabit, archivedNoReminder],
        initialCompletions: <LocalDate, Set<String>>{
          _monday: <String>{'h_done'},
        },
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
            clock: _mondayClock,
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

      // Enabling EoD when the only active habit is already completed keeps
      // the OS trigger disarmed while persisting the setting.
      await vm.setEndOfDayReminderEnabled(enabled: true);
      check(reminderService.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(
        reminderService.scheduledTriggers.containsKey(kEndOfDayNotificationId),
      ).isFalse;
      check(reminderService.syncEndOfDayEligibleCalls.last).isFalse;

      // Updating EoD time while all active habits are resolved keeps it disarmed.
      await vm.setEndOfDayReminderTime(hour: 21, minute: 0);
      check(
        reminderService.scheduledTriggers.containsKey(kEndOfDayNotificationId),
      ).isFalse;

      // Restoring an unresolved reminder == null habit arms EoD trigger.
      await vm.restoreHabit('h_arch_no_rem');
      check(reminderService.syncCalls).isEmpty;
      check(
        reminderService.scheduledTriggers.containsKey(kEndOfDayNotificationId),
      ).isTrue;
      check(reminderService.syncEndOfDayEligibleCalls.last).isTrue;

      // Changing EoD time while an unresolved habit exists updates the armed trigger.
      await vm.setEndOfDayReminderTime(hour: 21, minute: 30);
      check(reminderService.scheduledTriggers[kEndOfDayNotificationId]!.hour)
          .equals(21);
      check(reminderService.scheduledTriggers[kEndOfDayNotificationId]!.minute)
          .equals(30);

      // Archiving then deleting the habit re-syncs EoD and leaves it cancelled.
      await repository.archiveHabit('h_arch_no_rem');
      final Result<void> deleteResult = await vm.deleteHabit('h_arch_no_rem');
      check(deleteResult).isA<Ok<void>>();
      check(
        reminderService.scheduledTriggers.containsKey(kEndOfDayNotificationId),
      ).isFalse;
      check(reminderService.syncEndOfDayEligibleCalls.last).isFalse;
    });
  });
}
