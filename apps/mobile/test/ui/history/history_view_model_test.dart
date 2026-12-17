import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);
const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);
const LocalDate _sunday = LocalDate(year: 2026, month: 6, day: 14);

void main() {
  group('HistoryViewModel — In-App Reminder Resolution Sync', () {
    test('syncs reminder on today mutations and leaves today undisturbed on '
        'past-date mutations', () async {
      final Habit habit = Habit(
        id: 'h_hist',
        title: 'Drink water',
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
          FakeReminderNotificationService();
      final HistoryViewModel vm = HistoryViewModel(
        habitRepository: repo,
        reminderService: reminders,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      // Selected date defaults to today -> marking done cancels today's nudges.
      await vm.toggleHabitOnSelectedDate('h_hist');
      check(reminders.syncCalls.length).equals(1);
      check(reminders.syncCalls.last.isResolvedToday).isTrue;
      check(reminders.syncCalls.last.rearmIfPastToday).isFalse;

      // Undo back to pending today -> rearmIfPastToday: true.
      await vm.restoreHabitStatusOnDate(
        habitId: 'h_hist',
        date: _monday,
        previousStatus: HabitTodayStatus.pending,
      );
      check(reminders.syncCalls.length).equals(2);
      check(reminders.syncCalls.last.isResolvedToday).isFalse;
      check(reminders.syncCalls.last.rearmIfPastToday).isTrue;

      // Select yesterday -> toggling/setting/restoring past date NEVER calls syncHabit!
      vm.selectDate(_sunday);
      await vm.toggleHabitOnSelectedDate('h_hist');
      await vm.setHabitOnDate(
        habitId: 'h_hist',
        date: _sunday,
        isCompleted: false,
      );
      await vm.restoreHabitStatusOnDate(
        habitId: 'h_hist',
        date: _sunday,
        previousStatus: HabitTodayStatus.completed,
      );
      check(reminders.syncCalls.length).equals(2);
    });

    test('cancels EoD when reminder == null habit is completed today, re-arms '
        'when unchecked or undone, and ignores past-date edits', () async {
      final Habit habit = Habit(
        id: 'h_hist_no_rem',
        title: 'Stretch',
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
      final HistoryViewModel vm = HistoryViewModel(
        habitRepository: repo,
        reminderService: reminders,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      // Completing today's reminder == null habit cancels EoD trigger.
      await vm.toggleHabitOnSelectedDate('h_hist_no_rem');
      check(reminders.syncCalls).isEmpty;
      check(reminders.syncEndOfDayCalls.length).equals(1);
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      // Undo back to pending re-arms EoD trigger.
      await vm.restoreHabitStatusOnDate(
        habitId: 'h_hist_no_rem',
        date: _monday,
        previousStatus: HabitTodayStatus.pending,
      );
      check(reminders.syncEndOfDayCalls.length).equals(2);
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isTrue;

      // Explicit setHabitOnDate on today toggles EoD off then on.
      await vm.setHabitOnDate(
        habitId: 'h_hist_no_rem',
        date: _monday,
        isCompleted: true,
      );
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      await vm.setHabitOnDate(
        habitId: 'h_hist_no_rem',
        date: _monday,
        isCompleted: false,
      );
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isTrue;

      // Past-date edits on Sunday do not call syncEndOfDayReminder.
      final int eodCallsBeforePast = reminders.syncEndOfDayCalls.length;
      vm.selectDate(_sunday);
      await vm.toggleHabitOnSelectedDate('h_hist_no_rem');
      await vm.setHabitOnDate(
        habitId: 'h_hist_no_rem',
        date: _sunday,
        isCompleted: false,
      );
      await vm.restoreHabitStatusOnDate(
        habitId: 'h_hist_no_rem',
        date: _sunday,
        previousStatus: HabitTodayStatus.completed,
      );
      check(reminders.syncEndOfDayCalls.length).equals(eodCallsBeforePast);
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isTrue;
    });
  });

  group('HistoryViewModel — Permanent All-Habits Aggregation', () {
    test('computes metrics and Day Summary across all active habits and '
        'updates reactively on habit changes', () async {
      final Habit dailyWalk = Habit(
        id: 'h_walk',
        title: 'Morning walk',
        note: '',
        schedule: const HabitSchedule.daily(),
        reminder: null,
        sortOrder: 0,
        isArchived: false,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
        archivedAt: null,
      );
      final Habit wednesdaySwim = Habit(
        id: 'h_swim',
        title: 'Wednesday swim',
        note: '',
        schedule: HabitSchedule.specificWeekdays(const <int>[
          DateTime.wednesday,
        ]),
        reminder: null,
        sortOrder: 1,
        isArchived: false,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
        archivedAt: null,
      );
      final Habit archivedHabit = Habit(
        id: 'h_arch',
        title: 'Archived reading',
        note: '',
        schedule: const HabitSchedule.daily(),
        reminder: null,
        sortOrder: 2,
        isArchived: true,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 5, 8, 0),
        archivedAt: DateTime.utc(2026, 6, 5, 8, 0),
      );

      final FakeHabitRepository repo = FakeHabitRepository(
        initialHabits: <Habit>[dailyWalk, wednesdaySwim, archivedHabit],
        initialCompletions: <LocalDate, Set<String>>{
          const LocalDate(year: 2026, month: 6, day: 13): <String>{'h_walk'},
          const LocalDate(year: 2026, month: 6, day: 14): <String>{'h_walk'},
          _monday: <String>{'h_walk'},
        },
        clock: _mondayClock,
      );
      final HistoryViewModel vm = HistoryViewModel(
        habitRepository: repo,
        reminderService: FakeReminderNotificationService(),
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      // Only active habits appear; archived habit is excluded.
      check(vm.activeHabits.map((Habit h) => h.id))
          .deepEquals(<String>['h_walk', 'h_swim']);
      check(vm.bestStreakDays).equals(3);
      check(vm.displayedMonthCheckIns).equals(3);
      // Last 7 days (Jun 9..15): dailyWalk (7 scheduled, 3 done) +
      // wednesdaySwim (Jun 10, 1 scheduled, 0 done) => 3 / 8 = 38%.
      check(vm.sevenDayRatePercent).equals(38);

      // Selected date is Monday Jun 15: dailyWalk is scheduled & done;
      // wednesdaySwim is unscheduled & not done -> under otherSelectedDayHabits.
      check(vm.selectedDateSummary.scheduledCount).equals(1);
      check(vm.selectedDateSummary.completedScheduledCount).equals(1);
      check(vm.selectedDateSummary.bonusCompletedCount).equals(0);
      check(vm.primarySelectedDayHabits.map((Habit h) => h.id))
          .deepEquals(<String>['h_walk']);
      check(vm.otherSelectedDayHabits.map((Habit h) => h.id))
          .deepEquals(<String>['h_swim']);

      // Toggling unscheduled habit on Monday promotes it to primary as bonus.
      await vm.toggleHabitOnSelectedDate('h_swim');
      check(vm.selectedDateSummary.bonusCompletedCount).equals(1);
      check(vm.displayedMonthCheckIns).equals(4);
      check(vm.primarySelectedDayHabits.map((Habit h) => h.id))
          .deepEquals(<String>['h_walk', 'h_swim']);
      check(vm.otherSelectedDayHabits).isEmpty;

      // Creating a new daily habit updates aggregate metrics & Day Summary
      // reactively without any per-habit filter state.
      final Habit newHabit = (await repo.createHabit(
        const HabitDraft(title: 'Evening journal'),
      ) as Ok<Habit>).value;
      check(vm.activeHabits.map((Habit h) => h.id))
          .deepEquals(<String>['h_walk', 'h_swim', newHabit.id]);
      check(vm.selectedDateSummary.scheduledCount).equals(2);
      check(vm.primarySelectedDayHabits.map((Habit h) => h.id))
          .deepEquals(<String>['h_walk', 'h_swim', newHabit.id]);

      // Archiving a habit removes it from active aggregation immediately.
      await repo.archiveHabit('h_swim');
      check(vm.activeHabits.map((Habit h) => h.id))
          .deepEquals(<String>['h_walk', newHabit.id]);
      check(vm.displayedMonthCheckIns).equals(3);
    });

    test('refreshDate advances selectedDate from old today at midnight while '
        'preserving explicitly selected past dates', () {
      DateTime now = DateTime(2026, 6, 15, 23, 59);
      final FakeHabitRepository repo = FakeHabitRepository(clock: () => now);
      final HistoryViewModel vm = HistoryViewModel(
        habitRepository: repo,
        reminderService: FakeReminderNotificationService(),
        clock: () => now,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      // When viewing old today, midnight rollover advances selectedDate & month.
      check(vm.selectedDate).equals(_monday);
      now = DateTime(2026, 6, 16, 0, 1);
      vm.refreshDate();
      check(vm.today).equals(const LocalDate(year: 2026, month: 6, day: 16));
      check(vm.selectedDate)
          .equals(const LocalDate(year: 2026, month: 6, day: 16));

      // When user explicitly selected a past date, midnight rollover preserves it.
      vm.selectDate(_sunday);
      now = DateTime(2026, 7, 1, 0, 1);
      vm.refreshDate();
      check(vm.today).equals(const LocalDate(year: 2026, month: 7, day: 1));
      check(vm.selectedDate).equals(_sunday);
      check(vm.displayedYear).equals(2026);
      check(vm.displayedMonth).equals(6);
    });

    test(
      'resetCorruptedStorage quarantines data and reconciles reminders',
      () async {
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayClock,
        )..simulateCorrupted();
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        final HistoryViewModel vm = HistoryViewModel(
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        check(vm.health).isA<StorageHealthCorrupted>();
        await vm.resetCorruptedStorage();
        check(vm.health).isA<StorageHealthReady>();
        check(reminders.reconcileCallCount).equals(1);
      },
    );
  });
}
