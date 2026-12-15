import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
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
  });
}
