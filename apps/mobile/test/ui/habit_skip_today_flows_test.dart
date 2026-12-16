import 'dart:async';

import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/notification_action_bridge.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/ui/app_habit_appearance.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_detail_screen.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/ui/history/widgets/history_screen.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/ui/shared/habit_checkin_toggle.dart';
import 'package:daily_habits/ui/shared/habit_skip_toggle.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:daily_habits/ui/today/widgets/today_screen.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Fixed Monday `2026-06-15 09:00` (ISO weekday 1).
DateTime _fixedMonday() => DateTime(2026, 6, 15, 9, 0);

const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);

Habit _habit({
  required String id,
  required String title,
  HabitSchedule schedule = const HabitSchedule.daily(),
  HabitReminder? reminder,
  int sortOrder = 0,
}) => Habit(
  id: id,
  title: title,
  note: '',
  schedule: schedule,
  reminder: reminder,
  sortOrder: sortOrder,
  isArchived: false,
  createdAt: DateTime.utc(2026, 6, 1, 8, 0),
  updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
  archivedAt: null,
);

void main() {
  group('Habit Skip Today — End-to-End UI & App Flows', () {
    testWidgets(
      'TodayScreen renders inline Skip only on scheduled cards, applies muted '
      'styling + Skipped badge + streak drop + unchanged DailyProgressCard, '
      'and restores exact state across all 4 Undo transitions',
      (WidgetTester tester) async {
        // Seed an 8-day streak ending yesterday (Jun 7..Jun 14) on h1 so the
        // >6d streak pill is visible while pending and disappears when skipped.
        final Map<LocalDate, Set<String>> completions =
            <LocalDate, Set<String>>{
              for (int day = 7; day <= 14; day++)
                LocalDate(year: 2026, month: 6, day: day): <String>{'h1'},
              _monday: <String>{'h2'},
            };

        final Habit h1 = _habit(id: 'h1', title: 'Morning walk', sortOrder: 0);
        final Habit h2 = _habit(id: 'h2', title: 'Take meds', sortOrder: 1);
        final Habit h3 = _habit(
          id: 'h3',
          title: 'Tuesday gym',
          schedule: HabitSchedule.specificWeekdays(const <int>[2]),
          sortOrder: 2,
        );

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1, h2, h3],
          initialCompletions: completions,
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        final TodayViewModel viewModel = TodayViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );
        final SettingsViewModel settingsVm = SettingsViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          settingsVm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: TodayScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scheduled cards (2) each show HabitSkipToggle; unscheduled card does not.
        check(find.byType(HabitSkipToggle).evaluate().length).equals(2);
        check(find.text('1 of 2 done').evaluate()).isNotEmpty;
        check(find.text('50%').evaluate()).isNotEmpty;
        check(find.text('8d streak').evaluate()).isNotEmpty;
        check(settingsVm.streakSummaryFor(h1).currentStreak).equals(8);

        // Expand "Not scheduled today" and verify still only 2 HabitSkipToggles.
        await tester.tap(find.text('Not scheduled today (1)'));
        await tester.pumpAndSettle();
        check(find.text('Tuesday gym').evaluate()).isNotEmpty;
        check(find.byType(HabitSkipToggle).evaluate().length).equals(2);
        check(find.byType(HabitCheckInToggle).evaluate().length).equals(3);

        // 1) pending -> skipped on h1.
        await tester.tap(
          find.bySemanticsLabel("Skip 'Morning walk' for today"),
        );
        await tester.pumpAndSettle();

        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.skipped);
        check(find.text("Skipped 'Morning walk' for today").evaluate())
            .isNotEmpty;
        // No redundant "Skipped" chip on Today; filled Skip toggle + muted
        // badge convey skipped state.
        check(find.text('Skipped').evaluate()).isEmpty;
        check(
          tester
              .widgetList<HabitSkipToggle>(find.byType(HabitSkipToggle))
              .first
              .isSkipped,
        ).isTrue;
        // Streak pill drops immediately (currentStreak == 0) on Today & Settings.
        check(find.text('8d streak').evaluate()).isEmpty;
        check(settingsVm.streakSummaryFor(h1).currentStreak).equals(0);
        check(settingsVm.streakSummaryFor(h1).bestStreak).equals(8);
        // _DailyProgressCard stays strictly unchanged (no "1 skipped" badge).
        check(find.text('1 of 2 done').evaluate()).isNotEmpty;
        check(find.text('50%').evaluate()).isNotEmpty;
        check(find.textContaining('1 skipped').evaluate()).isEmpty;
        // HabitIconBadge for h1 is muted (zero Opacity widgets).
        final HabitIconBadge firstBadge = tester
            .widgetList<HabitIconBadge>(find.byType(HabitIconBadge))
            .first;
        check(firstBadge.muted).isTrue;
        check(find.byType(Opacity).evaluate()).isEmpty;

        // Undo (pending -> skipped) restores pending & 8d streak pill.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.pending);
        check(find.text('8d streak').evaluate()).isNotEmpty;
        check(
          tester
              .widgetList<HabitSkipToggle>(find.byType(HabitSkipToggle))
              .first
              .isSkipped,
        ).isFalse;

        // Re-skip h1, then 2) skipped -> pending via tapping Skip again + Undo.
        await tester.tap(
          find.bySemanticsLabel("Skip 'Morning walk' for today"),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.bySemanticsLabel("Undo skip for 'Morning walk' today"),
        );
        await tester.pumpAndSettle();
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.pending);
        check(find.text("Cleared skip for 'Morning walk'").evaluate())
            .isNotEmpty;
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.skipped);

        // 3) skipped -> completed via Checkmark + Undo restores skipped.
        await tester.tap(
          find.bySemanticsLabel("Mark 'Morning walk' as done for today"),
        );
        await tester.pumpAndSettle();
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.completed);
        check(find.text("Marked 'Morning walk' done").evaluate()).isNotEmpty;
        check(find.text('2 of 2 done').evaluate()).isNotEmpty;
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.skipped);
        check(find.text('1 of 2 done').evaluate()).isNotEmpty;

        // 4) completed -> skipped on h2 + Undo restores completed.
        await tester.tap(find.bySemanticsLabel("Skip 'Take meds' for today"));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.statusOn('h2', _monday))
            .equals(HabitTodayStatus.skipped);
        check(find.text('0 of 2 done').evaluate()).isNotEmpty;
        check(find.text("Skipped 'Take meds' for today").evaluate()).isNotEmpty;
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.statusOn('h2', _monday))
            .equals(HabitTodayStatus.completed);
        check(find.text('1 of 2 done').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'Undo degrades cleanly to pending if local midnight passes before tap',
      (WidgetTester tester) async {
        DateTime now = DateTime(2026, 6, 15, 23, 59);
        final Habit h1 = _habit(id: 'h1', title: 'Evening journal');
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1],
          initialSkippedDate: _monday,
          initialSkippedHabitIds: const <String>{'h1'},
          clock: () => now,
        );
        final TodayViewModel viewModel = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: () => now,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        // Mark done at 23:59 (was skipped on Monday).
        await viewModel.toggleHabitToday('h1');
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.completed);

        // Advance clock past midnight to Tuesday 00:01, then invoke Undo.
        now = DateTime(2026, 6, 16, 0, 1);
        final result = await viewModel.restoreHabitStatusOnDate(
          habitId: 'h1',
          date: _monday,
          previousStatus: HabitTodayStatus.skipped,
        );
        check(result).isNotNull();
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.pending);
      },
    );

    testWidgets('HistoryScreen and HabitDetailScreen render skipped today as missed '
        '(single-habit & all-skipped aggregate), zero Skipped text, and Undo '
        'restores skipped/missed cleanly', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1100, 1200);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final Habit h1 = _habit(id: 'h1', title: 'Morning walk', sortOrder: 0);
      final Habit h2 = _habit(id: 'h2', title: 'Take meds', sortOrder: 1);
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[h1, h2],
        initialCompletions: <LocalDate, Set<String>>{
          const LocalDate(year: 2026, month: 6, day: 13): <String>{'h1'},
          const LocalDate(year: 2026, month: 6, day: 14): <String>{'h1'},
        },
        initialSkippedDate: _monday,
        initialSkippedHabitIds: const <String>{'h1'},
        clock: _fixedMonday,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService();

      // 1) HistoryScreen — aggregate "All habits" with only 1 of 2 skipped
      //    keeps today as pending (not yet missed).
      final HistoryViewModel historyVm = HistoryViewModel(
        habitRepository: repository,
        reminderService: reminders,
        clock: _fixedMonday,
      );
      addTearDown(() {
        historyVm.dispose();
        repository.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: HistoryScreen(
            viewModel: historyVm,
            onCreateHabit: () {},
            onOpenHabitDetail: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Zero "Skipped" terminology anywhere on History.
      check(find.textContaining('Skipped').evaluate()).isEmpty;
      check(find.textContaining('skipped').evaluate()).isEmpty;
      // Only 1 of 2 scheduled habits skipped -> today stays pending (no ", missed").
      check(
        find
            .bySemanticsLabel(
              'Monday, June 15, today, 0 of 2 completed, selected',
            )
            .evaluate(),
      ).isNotEmpty;

      // Now skip h2 as well -> ALL scheduled habits today skipped -> aggregate
      // today transitions immediately to missed!
      await repository.setHabitDayStatus(
        habitId: 'h2',
        date: _monday,
        status: HabitTodayStatus.skipped,
      );
      await tester.pumpAndSettle();
      check(
        find
            .bySemanticsLabel(
              'Monday, June 15, today, 0 of 2 completed, missed, selected',
            )
            .evaluate(),
      ).isNotEmpty;

      // Tap today's check-in toggle for 'Morning walk' in Day Summary -> marks
      // Done (clears skip) and Undo restores skipped -> missed on HabitDetail!
      final Finder daySummaryToggle = find.bySemanticsLabel(
        "Mark 'Morning walk' as done for Monday, June 15",
      );
      await tester.tap(daySummaryToggle);
      await tester.pumpAndSettle();
      check(find.text("Marked 'Morning walk' done for today").evaluate())
          .isNotEmpty;
      check(repository.snapshot.value.statusOn('h1', _monday))
          .equals(HabitTodayStatus.completed);
      // Since h1 is now completed and h2 is skipped, aggregate today is no
      // longer all-missed (0 of 2 -> 1 of 2 completed).
      check(
        find
            .bySemanticsLabel(
              'Monday, June 15, today, 1 of 2 completed, selected',
            )
            .evaluate(),
      ).isNotEmpty;

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      check(repository.snapshot.value.statusOn('h1', _monday))
          .equals(HabitTodayStatus.skipped);
      check(
        find
            .bySemanticsLabel(
              'Monday, June 15, today, 0 of 2 completed, missed, selected',
            )
            .evaluate(),
      ).isNotEmpty;

      // 2) HabitDetailScreen — currentStreak == 0, bestStreak == 2, today
      //    renders as 'today, missed', zero 'Skipped' copy, Undo restores skipped.
      final HabitDetailViewModel detailVm = HabitDetailViewModel(
        habitId: 'h1',
        habitRepository: repository,
        reminderService: reminders,
        clock: _fixedMonday,
      );
      addTearDown(detailVm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: HabitDetailScreen(
            viewModel: detailVm,
            onBack: () {},
            onBackToToday: () {},
            onEdit: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      check(find.textContaining('Skipped').evaluate()).isEmpty;
      check(find.textContaining('skipped').evaluate()).isEmpty;
      check(find.text('0 days').evaluate()).isNotEmpty;
      check(find.text('2 days').evaluate()).isNotEmpty;
      final Finder todayMissedCells = find.bySemanticsLabel(
        'Monday, June 15, today, missed',
      );
      // Present in both 7-day strip and monthly calendar.
      check(todayMissedCells.evaluate().length).equals(2);

      // Tap today in 7-day strip -> marks done; Undo -> restores missed/skipped.
      await tester.tap(todayMissedCells.first);
      await tester.pumpAndSettle();
      check(find.text("Marked 'Morning walk' done for today").evaluate())
          .isNotEmpty;
      check(repository.snapshot.value.statusOn('h1', _monday))
          .equals(HabitTodayStatus.completed);
      check(find.text('3 days').evaluate()).isNotEmpty;

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      check(repository.snapshot.value.statusOn('h1', _monday))
          .equals(HabitTodayStatus.skipped);
      check(find.text('0 days').evaluate()).isNotEmpty;
      check(
        find
            .bySemanticsLabel('Monday, June 15, today, missed')
            .evaluate()
            .length,
      ).equals(2);
    });

    testWidgets(
      'DailyHabitsApp handles foreground onSkipHabitToday and background '
      'isolate skip sync reactively without flashing loading skeletons',
      (WidgetTester tester) async {
        final DateTime now = _fixedMonday();
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => now,
        );
        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        late final Habit habitA;
        late final Habit habitB;
        try {
          await seedRepo.load();
          habitA = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Morning vitamins',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          ) as Ok<Habit>).value;
          habitB = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Evening stretch',
              reminder: HabitReminder(hour: 20, minute: 0),
            ),
          ) as Ok<Habit>).value;
        } finally {
          seedRepo.dispose();
        }

        final LocalHabitRepository foregroundRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        addTearDown(foregroundRepo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();
        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: foregroundRepo,
            reminderNotificationService: reminderService,
            clock: () => now,
          ),
        );
        await tester.pumpAndSettle();

        final List<StorageHealthState> postBootHealth = <StorageHealthState>[];
        void recordHealth() {
          postBootHealth.add(foregroundRepo.snapshot.value.health);
        }

        foregroundRepo.snapshot.addListener(recordHealth);
        addTearDown(() => foregroundRepo.snapshot.removeListener(recordHealth));

        check(find.text('Morning vitamins').evaluate()).isNotEmpty;
        check(find.text('Skipped').evaluate()).isEmpty;

        // 1) Foreground "Skip" notification action marks habitA skipped live.
        reminderService.simulateNotificationAction(
          habitId: habitA.id,
          actionId: kNotificationActionSkipToday,
        );
        await tester.pumpAndSettle();
        check(find.text('Skipped').evaluate()).isEmpty;
        check(
          tester
              .widgetList<HabitSkipToggle>(find.byType(HabitSkipToggle))
              .where((HabitSkipToggle t) => t.isSkipped)
              .length,
        ).equals(1);

        // 2) Out-of-band background isolate skips habitB and signals bridge.
        final Completer<void> syncDone = Completer<void>();
        void awaitSync() {
          if (foregroundRepo.snapshot.value.isSkippedOn(habitB.id, _monday) &&
              !syncDone.isCompleted) {
            syncDone.complete();
          }
        }

        foregroundRepo.snapshot.addListener(awaitSync);
        try {
          final LocalHabitRepository bgRepo = LocalHabitRepository(
            storage: storage,
            clock: () => now,
          );
          try {
            await bgRepo.load();
            await bgRepo.setHabitDayStatus(
              habitId: habitB.id,
              date: _monday,
              status: HabitTodayStatus.skipped,
            );
          } finally {
            bgRepo.dispose();
          }
          check(notifyForegroundHabitCompleted(habitB.id)).isTrue;

          final Stopwatch deadline = Stopwatch()..start();
          while (!syncDone.isCompleted &&
              deadline.elapsed < const Duration(seconds: 2)) {
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
            await tester.pump();
          }
          check(syncDone.isCompleted).isTrue;
        } finally {
          foregroundRepo.snapshot.removeListener(awaitSync);
        }
        await tester.pumpAndSettle();

        check(find.text('Skipped').evaluate()).isEmpty;
        check(
          tester
              .widgetList<HabitSkipToggle>(find.byType(HabitSkipToggle))
              .where((HabitSkipToggle t) => t.isSkipped)
              .length,
        ).equals(2);
        check(
          postBootHealth.any(
            (StorageHealthState h) => h is StorageHealthLoading,
          ),
        ).isFalse;
      },
    );
  });
}
