import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);
const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);
const LocalDate _sunday = LocalDate(year: 2026, month: 6, day: 14);

Habit _reminderHabit({
  String id = 'h_meds',
  HabitReminder? reminder = const HabitReminder(hour: 8, minute: 0),
  DateTime? archivedAt,
}) => Habit(
  id: id,
  title: 'Take meds',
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
  group('TodayViewModel — In-App Reminder Resolution Sync', () {
    test('toggleHabitToday, toggleSkipToday, and Undo/restore sync '
        'isResolvedToday and rearmIfPastToday accurately', () async {
      final FakeHabitRepository repo = FakeHabitRepository(
        initialHabits: <Habit>[_reminderHabit()],
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService();
      final TodayViewModel vm = TodayViewModel(
        habitRepository: repo,
        reminderService: reminders,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      // 1. Mark done -> isResolvedToday: true, rearmIfPastToday: false.
      await vm.toggleHabitToday('h_meds');
      check(reminders.syncCalls.length).equals(1);
      check(reminders.syncCalls.last.isResolvedToday).isTrue;
      check(reminders.syncCalls.last.rearmIfPastToday).isFalse;

      // 2. Uncheck back to pending -> isResolvedToday: false, rearmIfPastToday: true.
      await vm.toggleHabitToday('h_meds');
      check(reminders.syncCalls.length).equals(2);
      check(reminders.syncCalls.last.isResolvedToday).isFalse;
      check(reminders.syncCalls.last.rearmIfPastToday).isTrue;

      // 3. Skip today -> isResolvedToday: true, rearmIfPastToday: false.
      await vm.toggleSkipToday('h_meds');
      check(reminders.syncCalls.length).equals(3);
      check(reminders.syncCalls.last.isResolvedToday).isTrue;
      check(reminders.syncCalls.last.rearmIfPastToday).isFalse;

      // 4. Undo skip back to pending -> isResolvedToday: false, rearmIfPastToday: true.
      await vm.restoreHabitStatusOnDate(
        habitId: 'h_meds',
        date: _monday,
        previousStatus: HabitTodayStatus.pending,
      );
      check(reminders.syncCalls.length).equals(4);
      check(reminders.syncCalls.last.isResolvedToday).isFalse;
      check(reminders.syncCalls.last.rearmIfPastToday).isTrue;

      // 5. Past-date setHabitOnDate does NOT disturb today's reminder!
      await vm.setHabitOnDate(
        habitId: 'h_meds',
        date: _sunday,
        isCompleted: true,
      );
      check(reminders.syncCalls.length).equals(4);
    });

    test(
      'SettingsViewModel.restoreHabit passes accurate isResolvedToday',
      () async {
        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[
            _reminderHabit(
              id: 'h_arch',
              archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
            ),
          ],
          initialCompletions: <LocalDate, Set<String>>{
            _monday: <String>{'h_arch'},
          },
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        final SettingsViewModel settingsVm = SettingsViewModel(
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          settingsVm.dispose();
          repo.dispose();
        });

        await settingsVm.restoreHabit('h_arch');
        check(reminders.syncCalls.length).equals(1);
        check(reminders.syncCalls.last.habitId).equals('h_arch');
        check(reminders.syncCalls.last.isResolvedToday).isTrue;
        check(reminders.syncCalls.last.rearmIfPastToday).isFalse;
      },
    );

    test(
      'remindersSupported reflects NotificationPermissionStatus.unsupported',
      () async {
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayClock,
        );
        final FakeReminderNotificationService unsupported =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.unsupported,
            );
        final TodayViewModel todayVm = TodayViewModel(
          habitRepository: repo,
          reminderService: unsupported,
          clock: _mondayClock,
        );
        final SettingsViewModel settingsVm = SettingsViewModel(
          habitRepository: repo,
          reminderService: unsupported,
          clock: _mondayClock,
        );
        addTearDown(() {
          todayVm.dispose();
          settingsVm.dispose();
          repo.dispose();
        });

        await Future<void>.delayed(Duration.zero);
        check(todayVm.remindersSupported).isFalse;
        check(settingsVm.remindersSupported).isFalse;
      },
    );

    test('cancels EoD when all scheduled-today habits (including reminder == null) '
        'are completed or skipped and re-arms on uncheck, unskip, or undo', () async {
      final Habit withReminder = _reminderHabit(id: 'h_rem');
      final Habit withoutReminder = _reminderHabit(
        id: 'h_no_rem',
        reminder: null,
      );
      final Habit wednesdayOnly = Habit(
        id: 'h_wed',
        title: 'Wednesday swim',
        note: '',
        schedule: HabitSchedule.specificWeekdays(const <int>[
          DateTime.wednesday,
        ]),
        reminder: null,
        sortOrder: 2,
        isArchived: false,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
        archivedAt: null,
      );
      final FakeHabitRepository repo = FakeHabitRepository(
        initialHabits: <Habit>[withReminder, withoutReminder, wednesdayOnly],
        initialSettings: const HabitSettings(
          endOfDayReminder: HabitReminder(hour: 20, minute: 0),
        ),
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService(clock: _mondayClock);
      final TodayViewModel vm = TodayViewModel(
        habitRepository: repo,
        reminderService: reminders,
        clock: _mondayClock,
      );
      addTearDown(() {
        vm.dispose();
        repo.dispose();
      });

      // Completing h_rem leaves h_no_rem pending -> EoD stays armed.
      await vm.toggleHabitToday('h_rem');
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isTrue;

      // Completing the reminder == null habit resolves all scheduled today ->
      // EoD is cancelled even though wednesdayOnly is pending (not scheduled).
      await vm.toggleHabitToday('h_no_rem');
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;
      check(reminders.syncCalls.length).equals(1);

      // Unchecking the reminder == null habit re-arms EoD.
      await vm.toggleHabitToday('h_no_rem');
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isTrue;

      // Skipping the reminder == null habit cancels EoD again.
      await vm.toggleSkipToday('h_no_rem');
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      // Unskipping via toggleSkipToday re-arms EoD.
      await vm.toggleSkipToday('h_no_rem');
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isTrue;

      // Skipping then undoing via restoreHabitStatusOnDate cancels then re-arms EoD.
      await vm.toggleSkipToday('h_no_rem');
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;
      await vm.restoreHabitStatusOnDate(
        habitId: 'h_no_rem',
        date: _monday,
        previousStatus: HabitTodayStatus.pending,
      );
      check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isTrue;

      // Past-date completion on Sunday leaves EoD sync untouched.
      final int eodCallsBeforePastEdit = reminders.syncEndOfDayCalls.length;
      await vm.setHabitOnDate(
        habitId: 'h_no_rem',
        date: _sunday,
        isCompleted: true,
      );
      check(reminders.syncEndOfDayCalls.length).equals(eodCallsBeforePastEdit);
    });
  });
}
