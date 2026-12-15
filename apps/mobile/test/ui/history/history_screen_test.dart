import 'dart:ui' show Tristate;

import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/ui/history/widgets/history_screen.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);
const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);

Habit _habit({
  required String id,
  required String title,
  HabitSchedule schedule = const HabitSchedule.daily(),
  int sortOrder = 0,
}) {
  final DateTime created = DateTime.utc(2026, 6, 1, 8, 0);
  return Habit(
    id: id,
    title: title,
    note: '',
    schedule: schedule,
    reminder: null,
    sortOrder: sortOrder,
    isArchived: false,
    createdAt: created,
    updatedAt: created,
    archivedAt: null,
  );
}

void main() {
  group('HistoryScreen — Permanent All-Habits & Navigation', () {
    testWidgets(
      'deep-linking to /history renders all-habits view with zero ChoiceChips, '
      'updates reactively on new habit creation, and navigates to HabitDetail '
      'from Day Summary',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit walk = _habit(
          id: 'h_walk',
          title: 'Morning walk',
          sortOrder: 0,
        );
        final Habit swim = _habit(
          id: 'h_swim',
          title: 'Wednesday swim',
          schedule: HabitSchedule.specificWeekdays(const <int>[
            DateTime.wednesday,
          ]),
          sortOrder: 1,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[walk, swim],
          initialCompletions: <LocalDate, Set<String>>{
            _monday: <String>{'h_walk'},
          },
          clock: _mondayClock,
        );
        addTearDown(repository.dispose);

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(clock: _mondayClock),
            habitRepository: repository,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            themeMode: ThemeMode.light,
            initialLocation: Routes.history,
          ),
        );
        await tester.pumpAndSettle();

        // Zero habit filter chips on /history.
        check(find.byType(ChoiceChip).evaluate()).isEmpty;
        check(find.text('All habits').evaluate()).isEmpty;
        check(find.text('History').evaluate()).isNotEmpty;
        await tester.scrollUntilVisible(
          find.text('1 of 1 scheduled'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        check(find.text('1 of 1 scheduled').evaluate()).isNotEmpty;

        // Creating another daily habit updates Day Summary reactively without
        // introducing filter chips.
        await repository.createHabit(
          const HabitDraft(title: 'Evening stretch'),
        );
        await tester.pumpAndSettle();
        check(find.byType(ChoiceChip).evaluate()).isEmpty;
        check(find.text('1 of 2 scheduled').evaluate()).isNotEmpty;

        // Verify SemanticsAction.tap on Day Summary row & disclosure control.
        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          final Finder disclosure = find.bySemanticsLabel(
            'Other active habits, 1, expand',
          );
          await tester.scrollUntilVisible(
            disclosure,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          final SemanticsData disclosureData = tester
              .getSemantics(disclosure)
              .getSemanticsData();
          check(disclosureData.hasAction(SemanticsAction.tap)).isTrue;
          check(disclosureData.flagsCollection.isExpanded)
              .equals(Tristate.isFalse);

          await tester.tap(disclosure);
          await tester.pumpAndSettle();
          final Finder collapseDisclosure = find.bySemanticsLabel(
            'Other active habits, 1, collapse',
          );
          check(
            tester
                .getSemantics(collapseDisclosure)
                .getSemanticsData()
                .flagsCollection
                .isExpanded,
          ).equals(Tristate.isTrue);
          check(find.text('Wednesday swim').evaluate()).isNotEmpty;

          // Tapping a habit row in Day Summary opens its dedicated HabitDetail.
          final Finder detailRow = find.bySemanticsLabel(
            RegExp(r'^View details for Morning walk, completed$'),
          );
          check(
            tester
                .getSemantics(detailRow)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
          await tester.tap(detailRow);
          await tester.pumpAndSettle();
        } finally {
          semantics.dispose();
        }

        check(find.text('Current streak').evaluate()).isNotEmpty;
        check(find.text('Morning walk').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'HistoryScreen displays corrupted storage recovery UI and resets '
      'cleanly to empty state after confirmation',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _mondayClock,
        )..simulateCorrupted();
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        final HistoryViewModel vm = HistoryViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: HistoryScreen(
              viewModel: vm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        check(find.text("Couldn't read saved habits").evaluate()).isNotEmpty;
        await tester.tap(find.text('Reset local data'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset local data').last);
        await tester.pumpAndSettle();

        check(find.text('Your history starts today').evaluate()).isNotEmpty;
        check(reminders.reconcileCallCount).equals(1);
      },
    );
  });
}
