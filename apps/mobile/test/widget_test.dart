import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/screen_matrix_harness.dart';

void main() {
  group('DailyHabitsApp', () {
    testWidgets(
      'renders first-run empty Today screen with no starter chips across viewport matrix',
      (WidgetTester tester) async {
        final FakeLocalStorageService storageService =
            FakeLocalStorageService();
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();

        await pumpScreenMatrix(
          tester,
          (ThemeMode themeMode) => DailyHabitsApp(
            localStorageService: storageService,
            reminderNotificationService: reminderService,
            clock: () => DateTime(2026, 6, 15, 9, 0),
            themeMode: themeMode,
          ),
          verifyVariant:
              (WidgetTester tester, ScreenViewportVariant variant) async {
                check(find.text('Today').evaluate()).isNotEmpty;
                check(find.text('Start your daily rhythm').evaluate())
                    .isNotEmpty;
                check(find.textContaining('top right').evaluate()).isNotEmpty;
                check(find.text('Create a habit').evaluate()).isEmpty;
                final bool expectsLabeledAppBarButton =
                    variant.logicalSize.width >= 600 &&
                    variant.textScaleFactor == 1.0;
                if (expectsLabeledAppBarButton) {
                  check(find.text('New habit').evaluate().length).equals(1);
                  check(find.byTooltip('New habit').evaluate()).isEmpty;
                } else {
                  check(find.byTooltip('New habit').evaluate().length)
                      .equals(1);
                  check(find.text('New habit').evaluate()).isEmpty;
                }
                check(find.byType(FloatingActionButton).evaluate()).isEmpty;
                // Locked Gate 2 decision: zero starter suggestion chips.
                check(find.text('Drink water').evaluate()).isEmpty;
                check(find.text('Morning walk').evaluate()).isEmpty;
              },
        );
      },
    );

    testWidgets(
      'creates a habit, checks in on Today with Undo, and switches shell tabs',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeLocalStorageService storageService =
            FakeLocalStorageService();
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storageService,
            reminderNotificationService: reminderService,
            clock: () => DateTime(2026, 6, 15, 9, 0),
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Tap top-right New habit button -> opens blank /habits/new form.
        await tester.tap(find.byTooltip('New habit'));
        await tester.pumpAndSettle();
        check(find.text('New habit').evaluate()).isNotEmpty;

        // Enter habit title and save.
        await tester.enterText(
          find.byType(TextFormField).first,
          'Morning stretch',
        );
        await tester.pumpAndSettle();

        final Finder saveBtn = find.text('Save habit');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        // Returned to Today showing the new habit and 0 of 1 done.
        check(find.text('Morning stretch').evaluate()).isNotEmpty;
        check(find.text('0 of 1 done').evaluate()).isNotEmpty;

        // Tap check-in toggle -> marks done (no redundant "Done" chip) and shows Undo SnackBar.
        await tester.tap(
          find.bySemanticsLabel("Mark 'Morning stretch' as done for today"),
        );
        await tester.pumpAndSettle();
        check(find.text('1 of 1 done').evaluate()).isNotEmpty;
        check(find.text('Done').evaluate()).isEmpty;
        check(find.text("Marked 'Morning stretch' done").evaluate()).isNotEmpty;

        // Tap Undo in SnackBar -> reverts to 0 of 1 done.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        check(find.text('0 of 1 done').evaluate()).isNotEmpty;

        // Check in again and verify Undo SnackBar auto-dismisses after 4 seconds.
        await tester.tap(
          find.bySemanticsLabel("Mark 'Morning stretch' as done for today"),
        );
        await tester.pumpAndSettle();
        check(find.text("Marked 'Morning stretch' done").evaluate()).isNotEmpty;
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        check(find.text("Marked 'Morning stretch' done").evaluate()).isEmpty;
        check(find.text('Undo').evaluate()).isEmpty;

        // Switch to History and Settings tabs via NavigationBar.
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        check(find.text('June 2026').evaluate()).isNotEmpty;

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        check(find.text('Appearance').evaluate()).isNotEmpty;
        await tester.scrollUntilVisible(
          find.text('1 active · 0 archived'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        check(find.text('Archived habits').evaluate()).isNotEmpty;
        check(find.text('1 active · 0 archived').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'deep-links to Habit Detail when tapping a scheduled reminder notification',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final DateTime now = DateTime(2026, 6, 15, 9, 0);
        final Habit habit = Habit(
          id: 'habit-deep-link',
          title: 'Take vitamins',
          note: 'With breakfast',
          schedule: const HabitSchedule.daily(),
          reminder: const HabitReminder(hour: 8, minute: 30),
          sortOrder: 0,
          isArchived: false,
          createdAt: now.toUtc(),
          updatedAt: now.toUtc(),
          archivedAt: null,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[habit],
          clock: () => now,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminderService,
            clock: () => now,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Simulate tapping notification for known habit.
        reminderService.simulateNotificationTap(habit.id);
        await tester.pumpAndSettle();

        check(find.text('Take vitamins').evaluate()).isNotEmpty;
        check(find.text('With breakfast').evaluate()).isNotEmpty;
        check(find.text('Current streak').evaluate()).isNotEmpty;

        // Unknown habit ID safely routes back to Today without error.
        reminderService.simulateNotificationTap('deleted-habit-id');
        await tester.pumpAndSettle();
        check(find.text('Today').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'rolls over date at midnight and reconciles reminders on timezone change upon AppLifecycleState.resumed',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        DateTime currentTime = DateTime(2026, 6, 15, 23, 55);
        final Habit habit = Habit(
          id: 'habit-tz',
          title: 'Evening journal',
          note: '',
          schedule: const HabitSchedule.daily(),
          reminder: const HabitReminder(hour: 21, minute: 0),
          sortOrder: 0,
          isArchived: false,
          createdAt: DateTime.utc(2026, 6, 1, 9, 0),
          updatedAt: DateTime.utc(2026, 6, 1, 9, 0),
          archivedAt: null,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[habit],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{habit.id},
          },
          clock: () => currentTime,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              timezoneIdentifier: 'America/New_York',
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminderService,
            clock: () => currentTime,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Monday, Jun 15').evaluate()).isNotEmpty;
        check(find.text('1 of 1 done').evaluate()).isNotEmpty;
        final int initialReconcileCount = reminderService.reconcileCallCount;
        check(initialReconcileCount).equals(1);
        check(repository.snapshot.value.settings.lastKnownTimezone)
            .equals('America/New_York');

        // Advance past midnight AND switch device timezone.
        currentTime = DateTime(2026, 6, 16, 8, 5);
        reminderService.timezoneIdentifier = 'America/Los_Angeles';

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        // Header rolled over to Tuesday, Jun 16 and check-in reset to 0 of 1 done.
        check(find.text('Tuesday, Jun 16').evaluate()).isNotEmpty;
        check(find.text('0 of 1 done').evaluate()).isNotEmpty;
        check(reminderService.reconcileCallCount)
            .equals(initialReconcileCount + 1);
        check(repository.snapshot.value.settings.lastKnownTimezone)
            .equals('America/Los_Angeles');
      },
    );

    testWidgets(
      'renders strictly one top-right New habit button on desktop across '
      'first-run and all-archived empty states',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1440, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1. First-run empty state on wide desktop.
        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            reminderNotificationService: FakeReminderNotificationService(),
            clock: () => DateTime(2026, 6, 15, 9, 0),
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Start your daily rhythm').evaluate()).isNotEmpty;
        check(find.textContaining('top right').evaluate()).isNotEmpty;
        check(find.text('Create a habit').evaluate()).isEmpty;
        check(find.byType(FloatingActionButton).evaluate()).isEmpty;
        check(find.text('New habit').evaluate().length).equals(1);

        // Verify the single top-right button lives inside the AppBar and opens /habits/new.
        final Finder appBarNewButton = find.descendant(
          of: find.byType(AppBar),
          matching: find.text('New habit'),
        );
        check(appBarNewButton.evaluate().length).equals(1);
        await tester.tap(appBarNewButton);
        await tester.pumpAndSettle();
        check(find.text('Habit name').evaluate()).isNotEmpty;

        // 2. All-archived empty state on wide desktop.
        final DateTime now = DateTime(2026, 6, 15, 9, 0);
        final FakeHabitRepository archivedOnlyRepo = FakeHabitRepository(
          initialHabits: <Habit>[
            Habit(
              id: 'arch-1',
              title: 'Archived walk',
              note: '',
              schedule: const HabitSchedule.daily(),
              reminder: null,
              sortOrder: 0,
              isArchived: true,
              createdAt: now.toUtc(),
              updatedAt: now.toUtc(),
              archivedAt: now.toUtc(),
            ),
          ],
          clock: () => now,
        );
        addTearDown(archivedOnlyRepo.dispose);

        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: FakeLocalStorageService(),
            habitRepository: archivedOnlyRepo,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: () => now,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('No active habits').evaluate()).isNotEmpty;
        check(find.textContaining('top right').evaluate()).isNotEmpty;
        check(find.text('Create a habit').evaluate()).isEmpty;
        check(find.text('View archived habits').evaluate()).isNotEmpty;
        check(find.byType(FloatingActionButton).evaluate()).isEmpty;
        check(find.text('New habit').evaluate().length).equals(1);
      },
    );

    testWidgets(
      'renders strictly one top-right New habit button on desktop when populated '
      'and falls back to an accessible icon button at 200% text scaling',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1440, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final DateTime now = DateTime(2026, 6, 15, 9, 0);
        final FakeHabitRepository populatedRepo = FakeHabitRepository(
          initialHabits: <Habit>[
            Habit(
              id: 'h-desktop-1',
              title: 'Morning stretch',
              note: '',
              schedule: const HabitSchedule.daily(),
              reminder: null,
              sortOrder: 0,
              isArchived: false,
              createdAt: now.toUtc(),
              updatedAt: now.toUtc(),
              archivedAt: null,
            ),
          ],
          clock: () => now,
        );
        addTearDown(populatedRepo.dispose);

        // 1. Populated desktop at 1.0x text scale -> single labeled AppBar CTA.
        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: populatedRepo,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: () => now,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Morning stretch').evaluate()).isNotEmpty;
        check(find.byType(FloatingActionButton).evaluate()).isEmpty;
        check(find.text('New habit').evaluate().length).equals(1);
        check(
          find
              .descendant(
                of: find.byType(AppBar),
                matching: find.text('New habit'),
              )
              .evaluate()
              .length,
        ).equals(1);

        // 2. Desktop at 200% text scale -> single compact AppBar icon button with SemanticsAction.tap.
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: FakeLocalStorageService(),
            reminderNotificationService: FakeReminderNotificationService(),
            clock: () => now,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('New habit').evaluate()).isEmpty;
        check(find.byTooltip('New habit').evaluate().length).equals(1);
        check(find.byType(FloatingActionButton).evaluate()).isEmpty;

        final Finder appBarNewIcon = find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('New habit'),
        );
        check(appBarNewIcon.evaluate().length).equals(1);

        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          final SemanticsNode node = tester.getSemantics(appBarNewIcon);
          check(node.getSemanticsData().hasAction(SemanticsAction.tap)).isTrue;
        } finally {
          semantics.dispose();
        }

        await tester.tap(appBarNewIcon);
        await tester.pumpAndSettle();
        check(find.text('Habit name').evaluate()).isNotEmpty;
      },
    );
  });
}
