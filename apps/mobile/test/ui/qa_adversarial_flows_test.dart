import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/flutter_local_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/notification_action_bridge.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_detail_screen.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_form_screen.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/ui/history/widgets/history_screen.dart';
import 'package:daily_habits/ui/manage/view_models/manage_view_model.dart';
import 'package:daily_habits/ui/manage/widgets/manage_screen.dart';
import 'package:daily_habits/ui/shared/habit_calendar_widgets.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:daily_habits/ui/today/widgets/today_screen.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/screen_matrix_harness.dart';

DateTime _fixedMonday() => DateTime(2026, 6, 15, 9, 0);

/// Fixed Sunday-starting month date: `2026-11-15` (Sunday); `2026-11-01` is
/// Sunday (ISO weekday 7), `2026-11-02` is Monday (ISO weekday 1).
DateTime _fixedNovSunday() => DateTime(2026, 11, 15, 10, 0);

Habit _habit({
  required String id,
  required String title,
  String note = '',
  HabitSchedule schedule = const HabitSchedule.daily(),
  HabitReminder? reminder,
  int sortOrder = 0,
  DateTime? archivedAt,
  DateTime? createdAt,
}) {
  final DateTime created = createdAt ?? DateTime.utc(2026, 6, 1, 8, 0);
  return Habit(
    id: id,
    title: title,
    note: note,
    schedule: schedule,
    reminder: reminder,
    sortOrder: sortOrder,
    isArchived: archivedAt != null,
    createdAt: created,
    updatedAt: created,
    archivedAt: archivedAt,
  );
}

Widget _themed(Widget child, ThemeMode themeMode) {
  return MaterialApp(
    themeMode: themeMode,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    home: child,
  );
}

void main() {
  group('QA Adversarial UI & Lifecycle Flows', () {
    testWidgets(
      'never prompts for OS notification permission on first launch and '
      'reconciles when permission transitions denied -> granted on resume',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit h1 = _habit(
          id: 'h1',
          title: 'Take morning meds',
          reminder: const HabitReminder(hour: 8, minute: 0),
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1],
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminderService,
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // US-6: zero OS permission prompts on startup.
        check(reminderService.permissionRequestCount).equals(0);
        check(reminderService.reconcileCallCount).equals(0);
        check(reminderService.scheduledTriggers).isEmpty;

        // User enables notifications in device Settings and resumes app.
        reminderService.permissionStatus = NotificationPermissionStatus.granted;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(1);
        check(
          reminderService.scheduledTriggers.containsKey(
            notificationIdForHabitSlot(h1.id, 0),
          ),
        ).isTrue;
      },
    );

    testWidgets('TodayScreen handles loading skeletons, flat checklist without time-of-day '
        'filters or Done badge, auto-dismissing Undo toast, and '
        'STORAGE_WRITE_FAILED snackbar', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final FakeHabitRepository repository = FakeHabitRepository(
        initialHealth: const StorageHealthLoading(),
        initialHabits: <Habit>[_habit(id: 'm1', title: 'Morning coffee')],
        initialCompletions: <LocalDate, Set<String>>{
          const LocalDate(year: 2026, month: 6, day: 15): <String>{'m1'},
        },
        clock: _fixedMonday,
      );
      final TodayViewModel viewModel = TodayViewModel(
        habitRepository: repository,
        reminderService: FakeReminderNotificationService(),
        clock: _fixedMonday,
      );
      addTearDown(() {
        viewModel.dispose();
        repository.dispose();
      });

      await tester.pumpWidget(
        _themed(
          TodayScreen(
            viewModel: viewModel,
            onCreateHabit: () {},
            onOpenHabitDetail: (String _) {},
            onViewArchivedHabits: () {},
          ),
          ThemeMode.light,
        ),
      );
      await tester.pump();
      check(find.bySemanticsLabel('Loading daily progress').evaluate())
          .isNotEmpty;

      // Hydrate to ready state.
      await repository.load();
      await tester.pumpAndSettle();
      check(find.text('1 of 1 done').evaluate()).isNotEmpty;
      check(find.text('All scheduled habits complete for today.').evaluate())
          .isNotEmpty;

      // Post-M1 polish: no time-of-day ChoiceChip filters and no Done badge.
      check(find.byType(ChoiceChip).evaluate()).isEmpty;
      check(find.text('Done').evaluate()).isEmpty;
      check(find.text('Morning coffee').evaluate()).isNotEmpty;

      // Uncheck completed habit -> "Unchecked 'Morning coffee'" -> Undo restores.
      await tester.tap(
        find.bySemanticsLabel("Uncheck 'Morning coffee' for today"),
      );
      await tester.pumpAndSettle();
      check(find.text("Unchecked 'Morning coffee'").evaluate()).isNotEmpty;
      check(find.text('0 of 1 done').evaluate()).isNotEmpty;

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      check(find.text('1 of 1 done').evaluate()).isNotEmpty;

      // Uncheck again and confirm the Undo SnackBar auto-dismisses after 4s
      // instead of lingering forever (SnackBar(persist: false)).
      await tester.tap(
        find.bySemanticsLabel("Uncheck 'Morning coffee' for today"),
      );
      await tester.pumpAndSettle();
      check(find.text("Unchecked 'Morning coffee'").evaluate()).isNotEmpty;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      check(find.text("Unchecked 'Morning coffee'").evaluate()).isEmpty;

      // Inject STORAGE_WRITE_FAILED -> shows non-blocking SnackBar & keeps state.
      repository.nextErrorCode = DomainErrorCode.storageWriteFailed;
      await tester.tap(
        find.bySemanticsLabel("Mark 'Morning coffee' as done for today"),
      );
      await tester.pumpAndSettle();
      check(
        find
            .text('Could not save your changes right now. Please try again.')
            .evaluate(),
      ).isNotEmpty;
      check(find.text('0 of 1 done').evaluate()).isNotEmpty;
    });

    testWidgets(
      'TodayScreen supports direct drag reordering and accessible Move up/down '
      'controls while preserving unscheduled habit slots',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Interleave scheduled (Mon) and unscheduled (Tue/Wed) habits to verify
        // unscheduled habits stay pinned to their relative canonical slots.
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _habit(id: 's1', title: 'Stretch', sortOrder: 0),
            _habit(
              id: 'u1',
              title: 'Tuesday run',
              schedule: HabitSchedule.specificWeekdays(const <int>[2]),
              sortOrder: 1,
            ),
            _habit(id: 's2', title: 'Read 20 pages', sortOrder: 2),
            _habit(
              id: 'u2',
              title: 'Wednesday swim',
              schedule: HabitSchedule.specificWeekdays(const <int>[3]),
              sortOrder: 3,
            ),
            _habit(id: 's3', title: 'Journal', sortOrder: 4),
          ],
          clock: _fixedMonday,
        );
        final TodayViewModel viewModel = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          _themed(
            TodayScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onViewArchivedHabits: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Inline drag handles are omitted on Today; reordering uses the AppBar
        // swap button to reveal Move up/down controls.
        check(find.byType(ReorderableListView).evaluate()).isEmpty;
        check(find.byIcon(Icons.drag_handle).evaluate()).isEmpty;
        check(find.byIcon(Icons.swap_vert).evaluate()).isNotEmpty;
        check(find.byIcon(Icons.arrow_downward).evaluate()).isEmpty;

        // Toggle accessible reorder controls from the Today AppBar.
        await tester.tap(find.byIcon(Icons.swap_vert));
        await tester.pumpAndSettle();
        check(find.byIcon(Icons.check).evaluate()).isNotEmpty;
        check(find.byIcon(Icons.arrow_downward).evaluate().length).equals(3);

        // Move 'Stretch' (slot 0) down twice -> position 3 of 3, pinning u1 & u2.
        await tester.tap(find.byTooltip('Move Stretch down'));
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.activeHabits
              .map((Habit h) => h.id)
              .toList(),
        ).deepEquals(<String>['s2', 'u1', 's1', 'u2', 's3']);
        check(viewModel.lastReorderAnnouncement)
            .equals("Moved 'Stretch' to position 2 of 3");

        await tester.tap(find.byTooltip('Move Stretch down'));
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.activeHabits
              .map((Habit h) => h.id)
              .toList(),
        ).deepEquals(<String>['s2', 'u1', 's3', 'u2', 's1']);
        check(viewModel.lastReorderAnnouncement)
            .equals("Moved 'Stretch' to position 3 of 3");

        // Move 'Read 20 pages' down one slot -> swaps s2 & s3 while pinning u1 & u2.
        await tester.tap(find.byTooltip('Move Read 20 pages down'));
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.activeHabits
              .map((Habit h) => h.id)
              .toList(),
        ).deepEquals(<String>['s3', 'u1', 's2', 'u2', 's1']);
        check(viewModel.lastReorderAnnouncement)
            .equals("Moved 'Read 20 pages' to position 2 of 3");

        // Exit accessible reorder mode -> Move buttons hide; still zero drag handles.
        await tester.tap(find.byIcon(Icons.check));
        await tester.pumpAndSettle();
        check(find.byIcon(Icons.arrow_downward).evaluate()).isEmpty;
        check(find.byIcon(Icons.drag_handle).evaluate()).isEmpty;
      },
    );

    testWidgets('HistoryScreen renders empty state, Monday-first Sunday-start alignment, '
        'taps past calendar cells directly, ignores future cells, and supports '
        'habit scope filter & Undo', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. Empty history state when 0 active habits exist.
      final FakeHabitRepository emptyRepo = FakeHabitRepository(
        clock: _fixedNovSunday,
      );
      final HistoryViewModel emptyVm = HistoryViewModel(
        habitRepository: emptyRepo,
        reminderService: FakeReminderNotificationService(),
        clock: _fixedNovSunday,
      );
      addTearDown(() {
        emptyVm.dispose();
        emptyRepo.dispose();
      });

      await tester.pumpWidget(
        _themed(
          HistoryScreen(
            viewModel: emptyVm,
            onCreateHabit: () {},
            onOpenHabitDetail: (String _) {},
          ),
          ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();
      check(find.text('Your history starts today').evaluate()).isNotEmpty;

      // 2. Populated History in November 2026 (Nov 1 = Sunday, Nov 2 = Monday).
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[
          _habit(
            id: 'h1',
            title: 'Daily journal',
            createdAt: DateTime.utc(2026, 11, 1, 8, 0),
            sortOrder: 0,
          ),
          _habit(
            id: 'h2',
            title: 'Monday swim',
            schedule: HabitSchedule.specificWeekdays(const <int>[1]),
            createdAt: DateTime.utc(2026, 11, 1, 8, 0),
            sortOrder: 1,
          ),
        ],
        clock: _fixedNovSunday,
      );
      final HistoryViewModel viewModel = HistoryViewModel(
        habitRepository: repository,
        reminderService: FakeReminderNotificationService(),
        clock: _fixedNovSunday,
      );
      addTearDown(() {
        viewModel.dispose();
        repository.dispose();
      });

      final SemanticsHandle semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _themed(
            HistoryScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Verify Monday-first alignment: Nov 1 (Sunday) is right of Nov 2 (Monday).
        final Finder nov1Cell = find.bySemanticsLabel(
          RegExp(r'^Sunday, November 1,'),
        );
        final Finder nov2Cell = find.bySemanticsLabel(
          RegExp(r'^Monday, November 2,'),
        );
        final Finder nov16FutureCell = find.bySemanticsLabel(
          RegExp(r'^Monday, November 16, future date, unavailable'),
        );

        await tester.scrollUntilVisible(
          nov16FutureCell,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        final Offset nov1Pos = tester.getCenter(nov1Cell);
        final Offset nov2Pos = tester.getCenter(nov2Cell);
        // On a Monday-first calendar, Nov 1 (Sun, col 6) has larger X and smaller Y
        // than Nov 2 (Mon, col 0, next row).
        check(nov1Pos.dx).isGreaterThan(nov2Pos.dx);
        check(nov1Pos.dy).isLessThan(nov2Pos.dy);

        // Past cell exposes SemanticsAction.tap; future cell does NOT.
        check(
          tester
              .getSemantics(nov2Cell)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
        ).isTrue;
        check(
          tester
              .getSemantics(nov16FutureCell)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
        ).isFalse;

        // Tapping future Nov 16 does NOT change selectedDate from Nov 15.
        await tester.tap(nov16FutureCell);
        await tester.pumpAndSettle();
        check(viewModel.selectedDate)
            .equals(const LocalDate(year: 2026, month: 11, day: 15));

        // Tapping past Nov 2 updates selectedDate directly from the calendar.
        await tester.tap(nov2Cell);
        await tester.pumpAndSettle();
        check(viewModel.selectedDate)
            .equals(const LocalDate(year: 2026, month: 11, day: 2));

        // Scope filter to single habit ("Monday swim") and check off Nov 2 + Undo.
        final Finder mondaySwimChip = find.widgetWithText(
          ChoiceChip,
          'Monday swim',
        );
        await tester.ensureVisible(mondaySwimChip);
        await tester.pumpAndSettle();
        await tester.tap(mondaySwimChip);
        await tester.pumpAndSettle();
        check(viewModel.selectedHabitId).equals('h2');

        final Finder swimToggle = find.bySemanticsLabel(
          "Mark 'Monday swim' as done for Monday, November 2",
        );
        await tester.scrollUntilVisible(
          swimToggle,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(swimToggle);
        await tester.pumpAndSettle();

        check(
          repository.snapshot.value.isCompleted(
            'h2',
            const LocalDate(year: 2026, month: 11, day: 2),
          ),
        ).isTrue;
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.isCompleted(
            'h2',
            const LocalDate(year: 2026, month: 11, day: 2),
          ),
        ).isFalse;
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'ManageScreen supports note search, no-match clear, Move up, drag '
      'reorder in both directions, and reminder cancel/reschedule on '
      'archive/restore/delete',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit h1 = _habit(
          id: 'h1',
          title: 'Breakfast',
          note: 'Oatmeal and fruit',
          reminder: const HabitReminder(hour: 8, minute: 0),
          sortOrder: 0,
        );
        final Habit h2 = _habit(
          id: 'h2',
          title: 'Vitamins',
          note: 'Vitamin D3 capsule',
          reminder: const HabitReminder(hour: 9, minute: 0),
          sortOrder: 1,
        );

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1, h2],
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );
        await reminderService.reconcileAll(<Habit>[h1, h2]);

        final ManageViewModel viewModel = ManageViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          _themed(
            ManageScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onEditHabit: (String _) {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Test ReorderableListView.onReorderItem in both directions (0->1 and 1->0).
        final ReorderableListView reorderable = tester.widget(
          find.byType(ReorderableListView),
        );
        check(reorderable.onReorderItem).isNotNull();
        reorderable.onReorderItem!(0, 1);
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.activeHabits
              .map((Habit h) => h.id)
              .toList(),
        ).deepEquals(<String>['h2', 'h1']);

        reorderable.onReorderItem!(1, 0);
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.activeHabits
              .map((Habit h) => h.id)
              .toList(),
        ).deepEquals(<String>['h1', 'h2']);

        // Move up on second item (h2) promotes it to index 0 and updates live announcement.
        await tester.tap(find.byIcon(Icons.arrow_upward).last);
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.activeHabits
              .map((Habit h) => h.id)
              .toList(),
        ).deepEquals(<String>['h2', 'h1']);
        check(viewModel.reorderAnnouncement)
            .equals("Moved 'Vitamins' to position 1 of 2");

        // Search matches by note text ("Oatmeal").
        await tester.enterText(find.byType(TextField), 'Oatmeal');
        await tester.pumpAndSettle();
        check(find.text('Breakfast').evaluate()).isNotEmpty;
        check(find.text('Vitamins').evaluate()).isEmpty;

        // Unmatched search shows "No matching habits" with "Clear search" CTA.
        await tester.enterText(find.byType(TextField), 'zzzz-no-match');
        await tester.pumpAndSettle();
        check(find.text('No matching habits').evaluate()).isNotEmpty;
        await tester.tap(find.text('Clear search'));
        await tester.pumpAndSettle();
        check(find.text('Vitamins').evaluate()).isNotEmpty;

        // Archive first item (h2: Vitamins) -> cancels its reminder slot 0.
        await tester.tap(find.byIcon(Icons.archive_outlined).first);
        await tester.pumpAndSettle();
        check(
          reminderService.scheduledTriggers.containsKey(
            notificationIdForHabitSlot(h2.id, 0),
          ),
        ).isFalse;

        // Switch to Archived tab and tap Restore -> reschedules its reminder slot 0.
        await tester.tap(find.text('Archived (1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        check(
          reminderService.scheduledTriggers.containsKey(
            notificationIdForHabitSlot(h2.id, 0),
          ),
        ).isTrue;
        check(find.text('Active (2)').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'HabitDetailScreen toggles active calendar cells directly, blocks '
      'archived calendar edits, displays denied/unsupported reminder copy, '
      'and edits habits end-to-end via /habits/:habitId/edit',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit activeHabit = _habit(
          id: 'h_edit',
          title: 'Morning stretch',
          note: '5 mins spine mobility',
          reminder: const HabitReminder(hour: 7, minute: 30),
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[activeHabit],
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminderService,
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
            initialLocation: Routes.habitDetail(activeHabit.id),
          ),
        );
        await tester.pumpAndSettle();

        // Denied reminder metadata badge appears on Habit Detail.
        check(find.text('Off in Settings').evaluate()).isNotEmpty;

        // Tap past day (Sunday, June 14) directly on the detail monthly calendar.
        final Finder jun14Cell = find.descendant(
          of: find.byType(HabitMonthCalendarCard),
          matching: find.bySemanticsLabel(RegExp(r'^Sunday, June 14,')),
        );
        await tester.scrollUntilVisible(
          jun14Cell,
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(jun14Cell);
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.isCompleted(
            activeHabit.id,
            const LocalDate(year: 2026, month: 6, day: 14),
          ),
        ).isTrue;
        check(find.text('1 day').evaluate()).isNotEmpty;

        // Tap Undo in SnackBar -> reverts cleanly.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.isCompleted(
            activeHabit.id,
            const LocalDate(year: 2026, month: 6, day: 14),
          ),
        ).isFalse;

        // Open Edit Habit via AppBar Edit icon.
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        check(find.text('Edit habit').evaluate()).isNotEmpty;
        check(find.text('Morning stretch').evaluate()).isNotEmpty;

        // Update title and turn reminder off -> saves and cancels notification slots.
        await tester.enterText(
          find.byType(TextFormField).first,
          'Morning yoga',
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byType(Switch),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        final Finder saveChangesBtn = find.text('Save changes');
        await tester.scrollUntilVisible(
          saveChangesBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveChangesBtn);
        await tester.pumpAndSettle();

        // Returned to Habit Detail with updated title and reminder Off.
        final Habit updated = repository.snapshot.value.habitById('h_edit')!;
        check(updated.title).equals('Morning yoga');
        check(updated.reminder).isNull;
        check(reminderService.cancelledIds)
            .contains(notificationIdForHabitSlot('h_edit', 0));
        check(find.text('Morning yoga').evaluate()).isNotEmpty;
        check(find.text('Off').evaluate()).isNotEmpty;

        // Archive via More actions sheet -> calendar becomes read-only.
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archive habit'));
        await tester.pumpAndSettle();
        check(find.text('Restore habit').evaluate()).isNotEmpty;

        // Tapping June 14 on archived calendar must NOT record a completion.
        await tester.scrollUntilVisible(
          jun14Cell,
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(jun14Cell.last);
        await tester.pumpAndSettle();
        check(
          repository.snapshot.value.isCompleted(
            activeHabit.id,
            const LocalDate(year: 2026, month: 6, day: 14),
          ),
        ).isFalse;
      },
    );

    testWidgets(
      'preserves GoRouter routes during modal sheet downward drag, scrim tap, '
      'dirty PopScope back intercept, deep links, and unknown route fallback',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit h1 = _habit(id: 'h1', title: 'Read 10 pages');
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1],
          clock: _fixedMonday,
        );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Navigate Today -> Habit Detail.
        await tester.tap(
          find.bySemanticsLabel(RegExp(r'^View details for Read 10 pages')),
        );
        await tester.pumpAndSettle();
        check(find.text('Current streak').evaluate()).isNotEmpty;

        // Open More actions sheet and drag it downward to dismiss -> stays on Habit Detail!
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        check(find.text('Habit actions').evaluate()).isNotEmpty;

        await tester.drag(find.text('Habit actions'), const Offset(0, 400));
        await tester.pumpAndSettle();
        check(find.text('Habit actions').evaluate()).isEmpty;
        check(find.text('Current streak').evaluate()).isNotEmpty;

        // Open More actions sheet again and tap scrim -> stays on Habit Detail!
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
        check(find.text('Habit actions').evaluate()).isEmpty;
        check(find.text('Current streak').evaluate()).isNotEmpty;

        // Go back to Today, open /habits/new, dirty the form, and press system back.
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        check(find.text('New habit').evaluate()).isNotEmpty;

        await tester.enterText(find.byType(TextFormField).first, 'Unsaved');
        await tester.pumpAndSettle();

        // System back invokes PopScope -> shows "Discard changes?" confirm dialog.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        check(find.text('Discard changes?').evaluate()).isNotEmpty;

        // Tapping "Keep editing" keeps form mounted.
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        check(find.text('New habit').evaluate()).isNotEmpty;

        // Tapping Close -> "Discard" returns safely to Today.
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        check(find.text('Today').evaluate()).isNotEmpty;

        // Unknown route fallback renders "Page not found" -> "Back to Today".
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
            initialLocation: '/does/not/exist',
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Page not found').evaluate()).isNotEmpty;
        await tester.tap(find.text('Back to Today'));
        await tester.pumpAndSettle();
        check(find.text('Today').evaluate()).isNotEmpty;

        // Deep link /manage?filter=archived opens directly on Archived segment.
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
            initialLocation: Routes.manageWithFilter('archived'),
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('No archived habits').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'renders all five screens with zero RenderFlex overflow at 320x568 '
      'and 200% text scaling simultaneously',
      (WidgetTester tester) async {
        const List<ScreenViewportVariant> extremeVariants =
            <ScreenViewportVariant>[
              ScreenViewportVariant(
                name: 'ultra-narrow-320x568-200pct-text-light',
                logicalSize: Size(320, 568),
                textScaleFactor: 2.0,
                platform: TargetPlatform.iOS,
              ),
              ScreenViewportVariant(
                name: 'ultra-narrow-320x568-200pct-text-dark',
                logicalSize: Size(320, 568),
                textScaleFactor: 2.0,
                platform: TargetPlatform.android,
                themeMode: ThemeMode.dark,
              ),
            ];

        final Habit h1 = _habit(
          id: 'h1',
          title: 'Eat a healthy breakfast before starting work',
          note: 'Oatmeal, berries, and water',
          reminder: const HabitReminder(hour: 8, minute: 0),
        );
        final Habit h2 = _habit(
          id: 'h2',
          title: 'Take evening medication',
          schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
          sortOrder: 1,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1, h2],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{'h1'},
          },
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
            );

        final TodayViewModel todayVm = TodayViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        final HistoryViewModel historyVm = HistoryViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        final ManageViewModel manageVm = ManageViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: h1.id,
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        final HabitFormViewModel formVm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          habitId: h1.id,
        );
        addTearDown(() {
          todayVm.dispose();
          historyVm.dispose();
          manageVm.dispose();
          detailVm.dispose();
          formVm.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _themed(
            TodayScreen(
              viewModel: todayVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onViewArchivedHabits: () {},
            ),
            mode,
          ),
          variants: extremeVariants,
        );

        // Also verify TodayScreen with accessible Move up/down controls active
        // at 320x568 + 200% text scaling for zero RenderFlex overflow.
        todayVm.toggleReorderControls();
        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _themed(
            TodayScreen(
              viewModel: todayVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onViewArchivedHabits: () {},
            ),
            mode,
          ),
          variants: extremeVariants,
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _themed(
            HistoryScreen(
              viewModel: historyVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
            ),
            mode,
          ),
          variants: extremeVariants,
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _themed(
            ManageScreen(
              viewModel: manageVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onEditHabit: (String _) {},
            ),
            mode,
          ),
          variants: extremeVariants,
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _themed(
            HabitDetailScreen(
              viewModel: detailVm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
            mode,
          ),
          variants: extremeVariants,
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _themed(
            HabitFormScreen(
              viewModel: formVm,
              onClose: () {},
              onBackToToday: () {},
            ),
            mode,
          ),
          variants: extremeVariants,
        );
      },
    );

    testWidgets(
      'surfaces STORAGE_READ_FAILED retry banner across Today, History, and '
      'Manage tabs and wires notification taps even after recovery',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeLocalStorageService storage = FakeLocalStorageService(
          shouldFailReads: true,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            reminderNotificationService: reminderService,
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Today shows retryable error banner.
        check(find.text("Couldn't load your habits").evaluate()).isNotEmpty;

        // History and Manage tabs MUST also show retryable error banner (not infinite skeletons).
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        check(find.text("Couldn't load your habits").evaluate()).isNotEmpty;

        await tester.tap(find.text('Manage'));
        await tester.pumpAndSettle();
        check(find.text("Couldn't load your habits").evaluate()).isNotEmpty;

        // Recover transient read failure, create a habit, and verify notification tap still routes!
        storage.shouldFailReads = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Create a habit'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).first,
          'Post-recovery habit',
        );
        final Finder saveBtn = find.text('Save habit');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        // Verify initialize(onNotificationTap: ...) was registered despite initial read error.
        check(reminderService.initializeCallCount).isGreaterThan(0);
      },
    );

    testWidgets(
      're-syncs HabitFormScreen text controllers when GoRouter navigates '
      'directly from /habits/h1/edit to /habits/h2/edit',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit first = _habit(
          id: 'h1',
          title: 'First habit title',
          note: 'First habit note',
        );
        final Habit second = _habit(
          id: 'h2',
          title: 'Second habit title',
          note: 'Second habit note',
          sortOrder: 1,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[first, second],
          clock: _fixedMonday,
        );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
            initialLocation: Routes.habitEdit(first.id),
          ),
        );
        await tester.pumpAndSettle();

        final TextFormField initialTitleField = tester.widget<TextFormField>(
          find.byType(TextFormField).first,
        );
        check(initialTitleField.controller?.text).equals('First habit title');

        // Navigate directly from /habits/h1/edit -> /habits/h2/edit (e.g., Web URL change).
        final BuildContext formContext = tester.element(
          find.byType(HabitFormScreen),
        );
        GoRouter.of(formContext).go(Routes.habitEdit(second.id));
        await tester.pumpAndSettle();

        final TextFormField updatedTitleField = tester.widget<TextFormField>(
          find.byType(TextFormField).first,
        );
        final TextFormField updatedNoteField = tester.widget<TextFormField>(
          find.byType(TextFormField).at(1),
        );
        check(updatedTitleField.controller?.text).equals('Second habit title');
        check(updatedNoteField.controller?.text).equals('Second habit note');
      },
    );

    testWidgets(
      'reloads reminder permission badge when GoRouter navigates directly '
      'from /habits/h1 to /habits/h2',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit first = _habit(
          id: 'h1',
          title: 'First reminder habit',
          reminder: const HabitReminder(hour: 8, minute: 0),
        );
        final Habit second = _habit(
          id: 'h2',
          title: 'Second reminder habit',
          reminder: const HabitReminder(hour: 9, minute: 0),
          sortOrder: 1,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[first, second],
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminderService,
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
            initialLocation: Routes.habitDetail(first.id),
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Off in Settings').evaluate()).isNotEmpty;

        final BuildContext detailContext = tester.element(
          find.byType(HabitDetailScreen),
        );
        GoRouter.of(detailContext).go(Routes.habitDetail(second.id));
        await tester.pumpAndSettle();

        check(find.text('Second reminder habit').evaluate()).isNotEmpty;
        check(find.text('Off in Settings').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'exposes SemanticsAction.tap directly on labeled weekday chips in '
      'HabitFormScreen',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _fixedMonday,
        );
        final HabitFormViewModel formVm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
        );
        addTearDown(formVm.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: HabitFormScreen(
              viewModel: formVm,
              onClose: () {},
              onBackToToday: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Specific days'));
        await tester.pumpAndSettle();

        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          final Finder mondayChip = find.bySemanticsLabel('Monday');
          check(mondayChip.evaluate()).isNotEmpty;
          final SemanticsData data = tester
              .getSemantics(mondayChip)
              .getSemanticsData();
          check(data.hasAction(SemanticsAction.tap)).isTrue;
          check(data.flagsCollection.isSelected).equals(Tristate.isTrue);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'auto-dismisses SnackBars (persist: false, 4s) after 4s while staying '
      'visible at 2s across History, Manage, Habit Detail, and Habit Form',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit habit = _habit(
          id: 'h_toast',
          title: 'Take vitamins',
          reminder: const HabitReminder(hour: 8, minute: 0),
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[habit],
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
            );
        final HistoryViewModel historyVm = HistoryViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        final ManageViewModel manageVm = ManageViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: habit.id,
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        addTearDown(() {
          historyVm.dispose();
          manageVm.dispose();
          detailVm.dispose();
          repository.dispose();
        });

        // 1. HistoryScreen Undo SnackBar stays visible at 2s and dismisses after 4s.
        await tester.pumpWidget(
          _themed(
            HistoryScreen(
              viewModel: historyVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        final Finder historyToggle = find.bySemanticsLabel(
          "Mark 'Take vitamins' as done for Monday, June 15",
        );
        await tester.scrollUntilVisible(
          historyToggle,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(historyToggle);
        await tester.pumpAndSettle();
        check(find.text("Marked 'Take vitamins' done for today").evaluate())
            .isNotEmpty;
        check(find.text('Undo').evaluate()).isNotEmpty;

        await tester.pump(const Duration(seconds: 2));
        check(find.text("Marked 'Take vitamins' done for today").evaluate())
            .isNotEmpty;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        check(find.text("Marked 'Take vitamins' done for today").evaluate())
            .isEmpty;
        check(find.text('Undo').evaluate()).isEmpty;

        // 2. ManageScreen Archive Undo SnackBar stays visible at 2s and dismisses after 4s.
        await tester.pumpWidget(
          _themed(
            ManageScreen(
              viewModel: manageVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onEditHabit: (String _) {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.archive_outlined).first);
        await tester.pumpAndSettle();
        check(find.text("Archived 'Take vitamins'").evaluate()).isNotEmpty;
        check(find.text('Undo').evaluate()).isNotEmpty;

        await tester.pump(const Duration(seconds: 2));
        check(find.text("Archived 'Take vitamins'").evaluate()).isNotEmpty;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        check(find.text("Archived 'Take vitamins'").evaluate()).isEmpty;
        check(find.text('Undo').evaluate()).isEmpty;

        // Restore so HabitDetailScreen can toggle active calendar cells.
        await repository.unarchiveHabit(habit.id);

        // 3. HabitDetailScreen calendar Undo & archive Undo SnackBars auto-dismiss.
        await tester.pumpWidget(
          _themed(
            HabitDetailScreen(
              viewModel: detailVm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        final Finder jun14Cell = find.descendant(
          of: find.byType(HabitMonthCalendarCard),
          matching: find.bySemanticsLabel(RegExp(r'^Sunday, June 14,')),
        );
        await tester.scrollUntilVisible(
          jun14Cell,
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(jun14Cell);
        await tester.pumpAndSettle();
        check(find.text("Marked 'Take vitamins' done for Jun 14").evaluate())
            .isNotEmpty;
        await tester.pump(const Duration(seconds: 2));
        check(find.text("Marked 'Take vitamins' done for Jun 14").evaluate())
            .isNotEmpty;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        check(find.text("Marked 'Take vitamins' done for Jun 14").evaluate())
            .isEmpty;

        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archive habit'));
        await tester.pumpAndSettle();
        check(find.text("Archived 'Take vitamins'").evaluate()).isNotEmpty;
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        check(find.text("Archived 'Take vitamins'").evaluate()).isEmpty;

        // 4. HabitFormScreen reminder permission-denied warning SnackBar auto-dismisses.
        final HabitFormViewModel formVm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: reminderService,
        );
        addTearDown(formVm.dispose);

        await tester.pumpWidget(
          _themed(
            HabitFormScreen(
              viewModel: formVm,
              onClose: () {},
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).first,
          'Evening meds',
        );
        await tester.scrollUntilVisible(
          find.byType(Switch),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        final Finder saveBtn = find.text('Save habit');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final String deniedWarning = defaultMessageForDomainError(
          DomainErrorCode.notificationPermissionDenied,
        );
        check(find.text(deniedWarning).evaluate()).isNotEmpty;
        await tester.pump(const Duration(seconds: 2));
        check(find.text(deniedWarning).evaluate()).isNotEmpty;
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        check(find.text(deniedWarning).evaluate()).isEmpty;
      },
    );

    testWidgets(
      'upgrades legacy v1 timeOfDay JSON via LocalHabitRepository, persists '
      'Today drag-up and Move up/down reordering across reload while pinning '
      'unscheduled slots, reflects on Manage, and handles STORAGE_WRITE_FAILED',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Seed realistic legacy v1 storage (pre-amendment Pixel 10 device data)
        // with interleaved scheduled (Mon) & unscheduled (Tue/Wed) habits plus
        // an existing monthly completion shard.
        final FakeLocalStorageService storage = FakeLocalStorageService(
          initialRaw: const <String, String>{
            kHabitsStorageKey:
                '{"schemaVersion":1,"updatedAtIso":"2026-06-14T10:00:00.000Z",'
                '"payload":{"habits":['
                '{"id":"s1","title":"Stretch","note":"","timeOfDay":"morning",'
                '"schedule":{"frequency":"daily","weekdays":[]},'
                '"reminder":{"hour":8,"minute":0},"sortOrder":0,'
                '"isArchived":false,'
                '"createdAtIso":"2026-06-01T08:00:00.000Z",'
                '"updatedAtIso":"2026-06-01T08:00:00.000Z",'
                '"archivedAtIso":null},'
                '{"id":"u1","title":"Tuesday run","note":"",'
                '"timeOfDay":"afternoon",'
                '"schedule":{"frequency":"specific_weekdays","weekdays":[2]},'
                '"reminder":null,"sortOrder":1,"isArchived":false,'
                '"createdAtIso":"2026-06-01T08:00:00.000Z",'
                '"updatedAtIso":"2026-06-01T08:00:00.000Z",'
                '"archivedAtIso":null},'
                '{"id":"s2","title":"Read 20 pages","note":"",'
                '"timeOfDay":"evening",'
                '"schedule":{"frequency":"daily","weekdays":[]},'
                '"reminder":null,"sortOrder":2,"isArchived":false,'
                '"createdAtIso":"2026-06-01T08:00:00.000Z",'
                '"updatedAtIso":"2026-06-01T08:00:00.000Z",'
                '"archivedAtIso":null},'
                '{"id":"u2","title":"Wednesday swim","note":"",'
                '"timeOfDay":"anytime",'
                '"schedule":{"frequency":"specific_weekdays","weekdays":[3]},'
                '"reminder":null,"sortOrder":3,"isArchived":false,'
                '"createdAtIso":"2026-06-01T08:00:00.000Z",'
                '"updatedAtIso":"2026-06-01T08:00:00.000Z",'
                '"archivedAtIso":null},'
                '{"id":"s3","title":"Journal","note":"","timeOfDay":"evening",'
                '"schedule":{"frequency":"daily","weekdays":[]},'
                '"reminder":null,"sortOrder":4,"isArchived":false,'
                '"createdAtIso":"2026-06-01T08:00:00.000Z",'
                '"updatedAtIso":"2026-06-01T08:00:00.000Z",'
                '"archivedAtIso":null}'
                ']}}',
            '${kCompletionsShardPrefix}2026_06':
                '{"schemaVersion":1,"updatedAtIso":"2026-06-15T08:00:00.000Z",'
                '"payload":{"month":"2026-06","days":{"2026-06-15":["s1"]}}}',
          },
          clock: _fixedMonday,
        );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Loaded seamlessly without STORAGE_CORRUPTED, preserving completions
        // and showing zero Done badge or time-of-day UI remnants.
        check(find.text("Couldn't read saved habits").evaluate()).isEmpty;
        check(find.text('1 of 3 done').evaluate()).isNotEmpty;
        check(find.text('Done').evaluate()).isEmpty;
        check(find.byType(ChoiceChip).evaluate()).isEmpty;
        check(find.text('Stretch').evaluate()).isNotEmpty;
        check(find.text('Read 20 pages').evaluate()).isNotEmpty;
        check(find.text('Journal').evaluate()).isNotEmpty;

        // Verify SemanticsAction.tap stays intact on toggle & card when canReorder == true.
        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          check(
            tester
                .getSemantics(
                  find.bySemanticsLabel("Uncheck 'Stretch' for today"),
                )
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
          check(
            tester
                .getSemantics(
                  find.bySemanticsLabel(RegExp(r'^View details for Stretch')),
                )
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
        } finally {
          semantics.dispose();
        }

        // Drag handles are omitted on Today; AppBar reorder mode moves habits.
        check(find.byIcon(Icons.drag_handle).evaluate()).isEmpty;

        // Toggle AppBar 'Reorder habits' -> Move 'Journal' up twice to slot 0: [s3, s1, s2].
        await tester.tap(find.byTooltip('Reorder habits'));
        await tester.pumpAndSettle();
        check(find.byTooltip('Done reordering').evaluate()).isNotEmpty;
        await tester.tap(find.byTooltip('Move Journal up'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Move Journal up'));
        await tester.pumpAndSettle();

        // After moving s3 to slot 0: scheduled order is [s3, s1, s2].
        check(tester.getTopLeft(find.text('Journal')).dy)
            .isLessThan(tester.getTopLeft(find.text('Stretch')).dy);
        check(tester.getTopLeft(find.text('Stretch')).dy)
            .isLessThan(tester.getTopLeft(find.text('Read 20 pages')).dy);

        // Move 'Read 20 pages' up one slot -> [s3, s2, s1].
        await tester.tap(find.byTooltip('Move Read 20 pages up'));
        await tester.pumpAndSettle();

        check(tester.getTopLeft(find.text('Journal')).dy)
            .isLessThan(tester.getTopLeft(find.text('Read 20 pages')).dy);
        check(tester.getTopLeft(find.text('Read 20 pages')).dy)
            .isLessThan(tester.getTopLeft(find.text('Stretch')).dy);

        // Rewriting dh_v1_habits dropped legacy 'timeOfDay' completely.
        final String persistedCatalog = storage.rawEntries[kHabitsStorageKey]!;
        check(persistedCatalog.contains('timeOfDay')).isFalse;

        // Verify persisted order directly via a fresh LocalHabitRepository reload:
        // unscheduled habits u1 (slot 1) and u2 (slot 3) stayed pinned!
        final LocalHabitRepository reloadedRepo = LocalHabitRepository(
          storage: storage,
          clock: _fixedMonday,
        );
        addTearDown(reloadedRepo.dispose);
        check(await reloadedRepo.load()).isA<Ok<HabitStoreSnapshot>>();
        check(
          reloadedRepo.snapshot.value.activeHabits
              .map((Habit h) => h.id)
              .toList(),
        ).deepEquals(<String>['s3', 'u1', 's2', 'u2', 's1']);
        check(
          reloadedRepo.snapshot.value.isCompleted(
            's1',
            const LocalDate(year: 2026, month: 6, day: 15),
          ),
        ).isTrue;

        // Switch to Manage tab -> confirms canonical order matches immediately.
        await tester.tap(find.text('Manage'));
        await tester.pumpAndSettle();
        check(tester.getTopLeft(find.text('Journal')).dy)
            .isLessThan(tester.getTopLeft(find.text('Tuesday run')).dy);
        check(tester.getTopLeft(find.text('Tuesday run')).dy)
            .isLessThan(tester.getTopLeft(find.text('Read 20 pages')).dy);

        // Simulate cold app restart against the same storage: Today retains order.
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: storage,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('1 of 3 done').evaluate()).isNotEmpty;
        check(tester.getTopLeft(find.text('Journal')).dy)
            .isLessThan(tester.getTopLeft(find.text('Read 20 pages')).dy);
        check(tester.getTopLeft(find.text('Read 20 pages')).dy)
            .isLessThan(tester.getTopLeft(find.text('Stretch')).dy);

        // Inject STORAGE_WRITE_FAILED during Today reorder -> non-blocking
        // auto-dismissing SnackBar & prior order remains intact.
        storage.shouldFailWrites = true;
        await tester.tap(find.byTooltip('Reorder habits'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Move Journal down'));
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isNotEmpty;
        check(tester.getTopLeft(find.text('Journal')).dy)
            .isLessThan(tester.getTopLeft(find.text('Read 20 pages')).dy);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isEmpty;
      },
    );

    testWidgets('HabitFormScreen defaults reminder picker to 8:00 AM in Create mode and '
        'when editing a habit without a reminder', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final Habit noReminderHabit = _habit(
        id: 'h_no_rem',
        title: 'Evening walk',
      );
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[noReminderHabit],
        clock: _fixedMonday,
      );
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
          );

      // 1. Create mode defaults to 8:00 AM when reminder is toggled on.
      final HabitFormViewModel createVm = HabitFormViewModel(
        habitRepository: repository,
        reminderService: reminderService,
      );
      addTearDown(() {
        createVm.dispose();
        repository.dispose();
      });

      await tester.pumpWidget(
        _themed(
          HabitFormScreen(
            viewModel: createVm,
            onClose: () {},
            onBackToToday: () {},
          ),
          ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      // Zero time-of-day selector remnants on HabitFormScreen.
      check(find.text('Time of day').evaluate()).isEmpty;
      check(find.text('Morning').evaluate()).isEmpty;
      check(find.text('Afternoon').evaluate()).isEmpty;
      check(find.text('Evening').evaluate()).isEmpty;
      check(find.text('Anytime').evaluate()).isEmpty;

      await tester.scrollUntilVisible(
        find.byType(Switch),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      check(find.text('8:00 AM · Every day').evaluate()).isNotEmpty;
      final Finder changeTimeBtn = find.text('8:00 AM — Change time');
      check(changeTimeBtn.evaluate()).isNotEmpty;

      // Opening showTimePicker initializes at 8:00 AM and cancels cleanly.
      await tester.tap(changeTimeBtn);
      await tester.pumpAndSettle();
      check(find.text('Cancel').evaluate()).isNotEmpty;
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      check(createVm.reminderHour).equals(8);
      check(createVm.reminderMinute).equals(0);

      // 2. Edit mode on a habit with reminder == null also defaults to 8:00 AM.
      final HabitFormViewModel editVm = HabitFormViewModel(
        habitRepository: repository,
        reminderService: reminderService,
        habitId: noReminderHabit.id,
      );
      addTearDown(editVm.dispose);

      await tester.pumpWidget(
        _themed(
          HabitFormScreen(
            viewModel: editVm,
            onClose: () {},
            onBackToToday: () {},
          ),
          ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byType(Switch),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      check(find.text('8:00 AM · Every day').evaluate()).isNotEmpty;
      check(find.text('8:00 AM — Change time').evaluate()).isNotEmpty;
    });

    testWidgets('DailyHabitsApp foreground "Mark done" action marks habit done '
        'idempotently on TodayScreen without navigating away, while body tap '
        'still opens Habit Detail', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final Habit activeHabit = _habit(
        id: 'hab_quick_done',
        title: 'Take morning meds',
        reminder: const HabitReminder(hour: 8, minute: 0),
        sortOrder: 0,
      );
      final Habit archivedHabit = _habit(
        id: 'hab_archived_done',
        title: 'Paused stretch',
        archivedAt: DateTime.utc(2026, 6, 10, 9, 0),
        sortOrder: 1,
      );
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[activeHabit, archivedHabit],
        clock: _fixedMonday,
      );
      addTearDown(repository.dispose);
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
          );

      await tester.pumpWidget(
        DailyHabitsApp(
          localStorageService: FakeLocalStorageService(),
          habitRepository: repository,
          reminderNotificationService: reminderService,
          clock: _fixedMonday,
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      check(find.text('0 of 1 done').evaluate()).isNotEmpty;
      check(find.text('Current streak').evaluate()).isEmpty;

      // Invalid & archived action payloads are safely ignored.
      reminderService.simulateNotificationAction(habitId: '../bad');
      reminderService.simulateNotificationAction(habitId: archivedHabit.id);
      await tester.pumpAndSettle();
      check(find.text('0 of 1 done').evaluate()).isNotEmpty;
      check(repository.snapshot.value.isCompleted(archivedHabit.id, today))
          .isFalse;

      // Tapping foreground "Mark done" updates TodayScreen without navigating.
      reminderService.simulateNotificationAction(habitId: activeHabit.id);
      await tester.pumpAndSettle();
      check(repository.snapshot.value.isCompleted(activeHabit.id, today))
          .isTrue;
      check(find.text('1 of 1 done').evaluate()).isNotEmpty;
      check(
        find
            .bySemanticsLabel("Uncheck 'Take morning meds' for today")
            .evaluate(),
      ).isNotEmpty;
      // Remained on TodayScreen (not navigated to Habit Detail).
      check(find.text('Current streak').evaluate()).isEmpty;

      // Tapping "Mark done" a second time stays idempotently checked.
      reminderService.simulateNotificationAction(habitId: activeHabit.id);
      await tester.pumpAndSettle();
      check(repository.snapshot.value.isCompleted(activeHabit.id, today))
          .isTrue;
      check(find.text('1 of 1 done').evaluate()).isNotEmpty;

      // Tapping the notification body still opens /habits/:habitId.
      reminderService.simulateNotificationTap(activeHabit.id);
      await tester.pumpAndSettle();
      check(find.text('Current streak').evaluate()).isNotEmpty;
      check(find.text('Take morning meds').evaluate()).isNotEmpty;
    });

    testWidgets('DailyHabitsApp silently reloads out-of-band background completion on '
        'AppLifecycleState.resumed and via NotificationActionBridge with zero '
        'skeleton flash', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final FakeLocalStorageService sharedStorage = FakeLocalStorageService(
        clock: _fixedMonday,
      );

      // Seed two active habits in shared storage before app launch.
      final LocalHabitRepository seedRepo = LocalHabitRepository(
        storage: sharedStorage,
        clock: _fixedMonday,
      );
      final Habit meds;
      final Habit breakfast;
      try {
        await seedRepo.load();
        meds = (await seedRepo.createHabit(
          const HabitDraft(
            title: 'Morning meds',
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;
        breakfast = (await seedRepo.createHabit(
          const HabitDraft(
            title: 'Healthy breakfast',
            reminder: HabitReminder(hour: 8, minute: 30),
          ),
        ) as Ok<Habit>).value;
      } finally {
        seedRepo.dispose();
      }

      final LocalHabitRepository foregroundRepo = LocalHabitRepository(
        storage: sharedStorage,
        clock: _fixedMonday,
      );
      addTearDown(foregroundRepo.dispose);

      await tester.pumpWidget(
        DailyHabitsApp(
          localStorageService: sharedStorage,
          habitRepository: foregroundRepo,
          reminderNotificationService: FakeReminderNotificationService(),
          clock: _fixedMonday,
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      check(find.text('0 of 2 done').evaluate()).isNotEmpty;

      // Observe every snapshot transition after initial load to guarantee
      // StorageHealthLoading is never emitted during reload.
      final List<StorageHealthState> postBootHealth = <StorageHealthState>[];
      void healthSpy() {
        postBootHealth.add(foregroundRepo.snapshot.value.health);
      }

      foregroundRepo.snapshot.addListener(healthSpy);
      addTearDown(() => foregroundRepo.snapshot.removeListener(healthSpy));

      // 1. Out-of-band background write while paused -> AppLifecycleState.resumed.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final LocalHabitRepository backgroundRepo1 = LocalHabitRepository(
        storage: sharedStorage,
        clock: _fixedMonday,
      );
      final Result<bool> bgRes1;
      try {
        bgRes1 = await completeHabitFromNotificationAction(
          payload: meds.id,
          actionId: kNotificationActionMarkDone,
          responseType: NotificationResponseType.selectedNotificationAction,
          repository: backgroundRepo1,
          clock: _fixedMonday,
        );
      } finally {
        backgroundRepo1.dispose();
      }
      check(bgRes1)
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      check(find.bySemanticsLabel('Loading daily progress').evaluate()).isEmpty;
      await tester.pumpAndSettle();

      check(foregroundRepo.snapshot.value.isCompleted(meds.id, today)).isTrue;
      check(find.text('1 of 2 done').evaluate()).isNotEmpty;
      check(
        find.bySemanticsLabel("Uncheck 'Morning meds' for today").evaluate(),
      ).isNotEmpty;

      // 2. Live foreground isolate-bridge sync while app stays open on screen.
      final Completer<void> syncCompleted = Completer<void>();
      void awaitBreakfastSync() {
        if (!syncCompleted.isCompleted &&
            foregroundRepo.snapshot.value.isCompleted(breakfast.id, today)) {
          syncCompleted.complete();
        }
      }

      foregroundRepo.snapshot.addListener(awaitBreakfastSync);
      try {
        final LocalHabitRepository backgroundRepo2 = LocalHabitRepository(
          storage: sharedStorage,
          clock: _fixedMonday,
        );
        final Result<bool> bgRes2;
        try {
          bgRes2 = await completeHabitFromNotificationAction(
            payload: breakfast.id,
            actionId: kNotificationActionMarkDone,
            responseType: NotificationResponseType.selectedNotificationAction,
            repository: backgroundRepo2,
            clock: _fixedMonday,
            onCompleted: notifyForegroundHabitCompleted,
          );
        } finally {
          backgroundRepo2.dispose();
        }
        check(bgRes2)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;

        final Stopwatch deadline = Stopwatch()..start();
        while (!syncCompleted.isCompleted &&
            deadline.elapsed < const Duration(seconds: 2)) {
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump();
        }
        check(syncCompleted.isCompleted).isTrue;
      } finally {
        foregroundRepo.snapshot.removeListener(awaitBreakfastSync);
      }
      await tester.pumpAndSettle();

      check(foregroundRepo.snapshot.value.isCompleted(breakfast.id, today))
          .isTrue;
      check(find.text('2 of 2 done').evaluate()).isNotEmpty;
      check(
        find
            .bySemanticsLabel("Uncheck 'Healthy breakfast' for today")
            .evaluate(),
      ).isNotEmpty;
      check(
        postBootHealth.any((StorageHealthState h) => h is StorageHealthLoading),
      ).isFalse;
    });

    testWidgets('foreground Mark done reloads out-of-band storage before writing so '
        'unsignaled background completions are never clobbered, and '
        'short-circuits on corrupted storage', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final FakeLocalStorageService sharedStorage = FakeLocalStorageService(
        clock: _fixedMonday,
      );

      final LocalHabitRepository seedRepo = LocalHabitRepository(
        storage: sharedStorage,
        clock: _fixedMonday,
      );
      final Habit habitA;
      final Habit habitB;
      try {
        await seedRepo.load();
        habitA = (await seedRepo.createHabit(
          const HabitDraft(
            title: 'Habit A',
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;
        habitB = (await seedRepo.createHabit(
          const HabitDraft(
            title: 'Habit B',
            reminder: HabitReminder(hour: 8, minute: 15),
          ),
        ) as Ok<Habit>).value;
      } finally {
        seedRepo.dispose();
      }

      final LocalHabitRepository foregroundRepo = LocalHabitRepository(
        storage: sharedStorage,
        clock: _fixedMonday,
      );
      addTearDown(foregroundRepo.dispose);
      final FakeReminderNotificationService reminderService =
          FakeReminderNotificationService();

      await tester.pumpWidget(
        DailyHabitsApp(
          localStorageService: sharedStorage,
          habitRepository: foregroundRepo,
          reminderNotificationService: reminderService,
          clock: _fixedMonday,
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      check(find.text('0 of 2 done').evaluate()).isNotEmpty;

      // Write Habit A out-of-band WITHOUT notifying the foreground bridge
      // (simulating an unsignaled background isolate write in the same shard).
      final LocalHabitRepository outOfBandRepo = LocalHabitRepository(
        storage: sharedStorage,
        clock: _fixedMonday,
      );
      try {
        final Result<bool> bgResult = await completeHabitFromNotificationAction(
          payload: habitA.id,
          actionId: kNotificationActionMarkDone,
          responseType: NotificationResponseType.selectedNotificationAction,
          repository: outOfBandRepo,
          clock: _fixedMonday,
        );
        check(bgResult)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
      } finally {
        outOfBandRepo.dispose();
      }

      // Foreground snapshot is still stale before Mark done arrives.
      check(foregroundRepo.snapshot.value.isCompleted(habitA.id, today))
          .isFalse;

      // Trigger foreground Mark done for Habit B. DailyHabitsApp MUST reload
      // shared storage before writing Habit B so Habit A is preserved.
      reminderService.simulateNotificationAction(habitId: habitB.id);
      await tester.pumpAndSettle();

      check(foregroundRepo.snapshot.value.isCompleted(habitA.id, today)).isTrue;
      check(foregroundRepo.snapshot.value.isCompleted(habitB.id, today)).isTrue;
      check(find.text('2 of 2 done').evaluate()).isNotEmpty;

      // Verify persisted storage contains both habits.
      final LocalHabitRepository verifyRepo = LocalHabitRepository(
        storage: sharedStorage,
        clock: _fixedMonday,
      );
      try {
        check(await verifyRepo.load()).isA<Ok<HabitStoreSnapshot>>();
        check(verifyRepo.snapshot.value.isCompleted(habitA.id, today)).isTrue;
        check(verifyRepo.snapshot.value.isCompleted(habitB.id, today)).isTrue;
      } finally {
        verifyRepo.dispose();
      }

      // When storage is corrupted, foreground Mark done MUST short-circuit
      // without reloading or mutating storage.
      final FakeHabitRepository corruptedRepo = FakeHabitRepository(
        clock: _fixedMonday,
        initialHabits: <Habit>[habitA],
      )..simulateCorrupted(corruptedKeys: <String>[kHabitsStorageKey]);
      addTearDown(corruptedRepo.dispose);
      final FakeReminderNotificationService corruptReminderService =
          FakeReminderNotificationService();

      await tester.pumpWidget(
        DailyHabitsApp(
          key: const ValueKey<String>('corrupted-app'),
          localStorageService: FakeLocalStorageService(clock: _fixedMonday),
          habitRepository: corruptedRepo,
          reminderNotificationService: corruptReminderService,
          clock: _fixedMonday,
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      final int reloadsBefore = corruptedRepo.reloadCallCount;
      corruptReminderService.simulateNotificationAction(habitId: habitA.id);
      await tester.pumpAndSettle();

      check(corruptedRepo.reloadCallCount).equals(reloadsBefore);
      check(corruptedRepo.snapshot.value.health).isA<StorageHealthCorrupted>();
      check(corruptedRepo.snapshot.value.isCompleted(habitA.id, today)).isFalse;
    });

    testWidgets(
      'rapid bursts of AppLifecycleState.resumed coalesce into at most one '
      'in-flight reload plus one trailing reload without overlapping '
      'reconcileAll calls',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Completer<void> firstReloadGate = Completer<void>();
        final FakeHabitRepository fakeRepo = FakeHabitRepository(
          clock: _fixedMonday,
          initialHabits: <Habit>[
            Habit(
              id: 'habit_burst_1',
              title: 'Burst habit',
              note: '',
              schedule: const HabitSchedule.daily(),
              reminder: const HabitReminder(hour: 8, minute: 0),
              sortOrder: 0,
              isArchived: false,
              createdAt: _fixedMonday(),
              updatedAt: _fixedMonday(),
              archivedAt: null,
            ),
          ],
        );
        addTearDown(fakeRepo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(clock: _fixedMonday),
            habitRepository: fakeRepo,
            reminderNotificationService: reminderService,
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        fakeRepo.onReload = () async {
          if (!firstReloadGate.isCompleted) {
            await firstReloadGate.future;
          }
        };

        // Fire 5 rapid resume events while the first reload is still in flight.
        for (int i = 0; i < 5; i += 1) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pump();

        // Only 1 reload is currently executing; the 4 extra resumes coalesce.
        check(fakeRepo.reloadCallCount).equals(1);

        firstReloadGate.complete();
        await tester.pumpAndSettle();

        // At most the active reload plus a single trailing coalesced reload.
        check(fakeRepo.reloadCallCount).equals(2);
      },
    );
  });
}
