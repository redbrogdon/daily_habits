import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);
const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);
const LocalDate _sunday = LocalDate(year: 2026, month: 6, day: 14);

void main() {
  group('HabitDetailViewModel & HabitFormViewModel — Reminder & Exact-Alarm Sync', () {
    test('HabitDetailViewModel syncs today toggles, ignores past dates, and '
        'rechecks exact-alarm status on resume', () async {
      final Habit habit = Habit(
        id: 'h_det',
        title: 'Take morning meds',
        note: '',
        schedule: const HabitSchedule.daily(),
        reminder: const HabitReminder(hour: 8, minute: 0),
        sortOrder: 0,
        isArchived: false,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
        archivedAt: null,
      );
      final FakeHabitRepository repo = FakeHabitRepository(
        initialHabits: <Habit>[habit],
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
            exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            exactAlarmAfterRequest: ExactAlarmPermissionStatus.granted,
          );
      final HabitDetailViewModel vm = HabitDetailViewModel(
        habitId: 'h_det',
        habitRepository: repo,
        reminderService: reminders,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      await vm.loadPermissionStatus();
      check(vm.exactAlarmStatus).equals(ExactAlarmPermissionStatus.denied);

      // Tapping today marks done -> isResolvedToday: true.
      await vm.toggleDate(_monday);
      check(reminders.syncCalls.length).equals(1);
      check(reminders.syncCalls.last.isResolvedToday).isTrue;
      check(reminders.syncCalls.last.rearmIfPastToday).isFalse;

      // Undo back to pending -> isResolvedToday: false, rearmIfPastToday: true.
      await vm.restoreDateStatus(
        date: _monday,
        previousStatus: HabitTodayStatus.pending,
      );
      check(reminders.syncCalls.length).equals(2);
      check(reminders.syncCalls.last.isResolvedToday).isFalse;
      check(reminders.syncCalls.last.rearmIfPastToday).isTrue;

      // Past-date tap never disturbs today's reminder!
      await vm.toggleDate(_sunday);
      check(reminders.syncCalls.length).equals(2);

      // Request exact alarms opens settings (still denied until user toggles).
      reminders.exactAlarmAfterRequest = null;
      await vm.requestExactAlarmPermission();
      check(reminders.exactAlarmRequestCount).equals(1);
      check(vm.exactAlarmStatus).equals(ExactAlarmPermissionStatus.denied);

      // Resume while still denied -> does NOT reconcile.
      await vm.recheckPermissionsOnResume();
      check(reminders.reconcileCallCount).equals(0);

      // User toggles exact alarms ON in Android Settings and resumes -> transitions denied -> granted and reconciles!
      reminders.exactAlarmStatus = ExactAlarmPermissionStatus.granted;
      await vm.recheckPermissionsOnResume();
      check(vm.exactAlarmStatus).equals(ExactAlarmPermissionStatus.granted);
      check(reminders.reconcileCallCount).equals(1);

      // Resuming again while already granted does NOT redundantly reconcile!
      await vm.recheckPermissionsOnResume();
      check(reminders.reconcileCallCount).equals(1);

      // StorageHealthCorrupted blocks reconcileAll even on denied -> granted transition.
      repo.simulateCorrupted(corruptedKeys: const <String>['dh_v1_habits']);
      reminders.exactAlarmStatus = ExactAlarmPermissionStatus.denied;
      await vm.loadPermissionStatus();
      reminders.exactAlarmStatus = ExactAlarmPermissionStatus.granted;
      await vm.recheckPermissionsOnResume();
      check(reminders.reconcileCallCount).equals(1);
    });

    test('HabitFormViewModel passes accurate isResolvedToday on edit save and '
        'never returns SnackBar warning when only exact alarms are denied', () async {
      final Habit habit = Habit(
        id: 'h_form',
        title: 'Take vitamins',
        note: '',
        schedule: const HabitSchedule.daily(),
        reminder: const HabitReminder(hour: 8, minute: 0),
        sortOrder: 0,
        isArchived: false,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
        archivedAt: null,
      );
      final FakeHabitRepository repo = FakeHabitRepository(
        initialHabits: <Habit>[habit],
        initialCompletions: <LocalDate, Set<String>>{
          _monday: <String>{'h_form'},
        },
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
            exactAlarmStatus: ExactAlarmPermissionStatus.denied,
          );
      final HabitFormViewModel vm = HabitFormViewModel(
        habitRepository: repo,
        reminderService: reminders,
        habitId: 'h_form',
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      await vm.loadPermissionStatus();
      check(vm.exactAlarmStatus).equals(ExactAlarmPermissionStatus.denied);

      vm.setTitle('Take daily vitamins');
      final Result<HabitFormSaveOutcome> result = await vm.submit();
      check(reminders.syncCalls.length).equals(1);
      check(reminders.syncCalls.last.isResolvedToday).isTrue;
      check(reminders.syncCalls.last.rearmIfPastToday).isFalse;
      // Non-blocking save: zero SnackBar warning when exact alarms are denied.
      check(result)
          .isA<Ok<HabitFormSaveOutcome>>()
          .has(
            'reminderWarning',
            (Ok<HabitFormSaveOutcome> r) => r.value.reminderWarning,
          )
          .isNull;
    });

    test(
      'HabitDetailViewModel syncs EoD across toggle, undo, archive, restore, '
      'and delete even when habit.reminder == null',
      () async {
        final Habit habit = Habit(
          id: 'h_det_no_rem',
          title: 'Journal',
          note: '',
          schedule: const HabitSchedule.daily(),
          reminder: null,
          sortOrder: 0,
          isArchived: false,
          createdAt: DateTime.utc(2026, 6, 1, 8, 0),
          updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
          archivedAt: null,
        );
        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[habit],
          initialSettings: const HabitSettings(
            endOfDayReminder: HabitReminder(hour: 20, minute: 0),
          ),
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(clock: _mondayClock);
        final HabitDetailViewModel vm = HabitDetailViewModel(
          habitId: 'h_det_no_rem',
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        // Completing today cancels EoD.
        await vm.toggleDate(_monday);
        check(reminders.syncCalls).isEmpty;
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isFalse;

        // Undo back to pending re-arms EoD.
        await vm.restoreDateStatus(
          date: _monday,
          previousStatus: HabitTodayStatus.pending,
        );
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isTrue;

        // Past-date toggle does not disturb EoD sync count.
        final int eodCallsBeforePast = reminders.syncEndOfDayCalls.length;
        await vm.toggleDate(_sunday);
        check(reminders.syncEndOfDayCalls.length).equals(eodCallsBeforePast);

        // Archiving the last unresolved habit cancels EoD.
        await vm.archiveHabit();
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isFalse;

        // Restoring the habit re-arms EoD.
        await vm.restoreHabit();
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isTrue;

        // Archiving then permanently deleting keeps EoD cancelled and invokes sync.
        await vm.archiveHabit();
        final int callsBeforeDelete = reminders.syncEndOfDayCalls.length;
        await vm.deleteHabit();
        check(reminders.syncEndOfDayCalls.length).equals(callsBeforeDelete + 1);
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isFalse;

        // Reconciling when remaining active habit is resolved today keeps EoD
        // disarmed while preserving the setting.
        await repo.createHabit(const HabitDraft(title: 'Hydrate'));
        final String hydrateId = repo.snapshot.value.activeHabits.single.id;
        await repo.setHabitDayStatus(
          habitId: hydrateId,
          date: _monday,
          status: HabitTodayStatus.skipped,
        );
        await vm.recheckPermissionAndReconcile();
        check(reminders.reconcileResolvedSets.last).contains(hydrateId);
        check(reminders.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 0));
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isFalse;
      },
    );
  });
}
