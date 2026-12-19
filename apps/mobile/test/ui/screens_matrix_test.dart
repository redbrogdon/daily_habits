import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_detail_screen.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_form_screen.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/ui/history/widgets/history_screen.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/ui/settings/widgets/archived_habits_screen.dart';
import 'package:daily_habits/ui/settings/widgets/settings_screen.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:daily_habits/ui/today/widgets/today_screen.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/screen_matrix_harness.dart';

/// Fixed Monday `2026-06-15 09:00` used for deterministic widget tests.
DateTime _fixedMonday() => DateTime(2026, 6, 15, 9, 0);

Habit _sampleHabit({
  required String id,
  required String title,
  String note = '',
  HabitSchedule schedule = const HabitSchedule.daily(),
  HabitReminder? reminder,
  int sortOrder = 0,
  DateTime? archivedAt,
}) {
  return Habit(
    id: id,
    title: title,
    note: note,
    schedule: schedule,
    reminder: reminder,
    sortOrder: sortOrder,
    isArchived: archivedAt != null,
    createdAt: DateTime.utc(2026, 6, 1, 8, 0),
    updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
    archivedAt: archivedAt,
  );
}

Widget _wrapThemed(Widget child, ThemeMode themeMode) {
  return MaterialApp(
    themeMode: themeMode,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    home: child,
  );
}

void main() {
  group('TodayScreen', () {
    testWidgets(
      'renders populated flat reorderable checklist with no Done chip across full viewport matrix',
      (WidgetTester tester) async {
        final List<Habit> habits = <Habit>[
          _sampleHabit(
            id: 'h1',
            title: 'Morning hydration',
            note: 'Large glass of water before coffee',
            reminder: const HabitReminder(hour: 7, minute: 30),
            sortOrder: 0,
          ),
          _sampleHabit(id: 'h2', title: 'Midday walk', sortOrder: 1),
          _sampleHabit(
            id: 'h3',
            title: 'Weekend deep clean',
            schedule: HabitSchedule.specificWeekdays(<int>[6, 7]),
            sortOrder: 2,
          ),
        ];

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: habits,
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{'h1'},
            const LocalDate(year: 2026, month: 6, day: 14): <String>{'h1'},
          },
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();
        final TodayViewModel viewModel = TodayViewModel(
          habitRepository: repository,
          reminderService: reminderService,
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode themeMode) => _wrapThemed(
            TodayScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onViewArchivedHabits: () {},
            ),
            themeMode,
          ),
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.text('1 of 2 done').evaluate()).isNotEmpty;
            check(find.text('50%').evaluate()).isNotEmpty;
            check(find.text('Morning hydration').evaluate()).isNotEmpty;
            // Completed cards rely on the filled checkmark toggle (no "Done" chip).
            check(find.text('Done').evaluate()).isEmpty;
            // Today omits inline drag handles and uses AppBar Reorder habits mode.
            check(find.byIcon(Icons.drag_handle).evaluate()).isEmpty;
            check(find.byTooltip('Reorder habits').evaluate()).isNotEmpty;
            final LinearProgressIndicator indicator = tester.widget(
              find.byType(LinearProgressIndicator),
            );
            check(indicator.semanticsValue).equals('50');
          },
        );
      },
    );

    testWidgets(
      'preserves SemanticsAction.tap on check-in toggle and card body and expands Not scheduled today',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String? openedDetailId;
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(id: 'h1', title: 'Read 10 pages', sortOrder: 0),
            _sampleHabit(
              id: 'h2',
              title: 'Sunday meal prep',
              schedule: HabitSchedule.specificWeekdays(<int>[7]),
              sortOrder: 1,
            ),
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

        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapThemed(
              TodayScreen(
                viewModel: viewModel,
                onCreateHabit: () {},
                onOpenHabitDetail: (String id) => openedDetailId = id,
                onViewArchivedHabits: () {},
              ),
              ThemeMode.light,
            ),
          );
          await tester.pumpAndSettle();

          final Finder toggleFinder = find.bySemanticsLabel(
            "Mark 'Read 10 pages' as done for today",
          );
          check(toggleFinder.evaluate()).isNotEmpty;
          final SemanticsNode toggleNode = tester.getSemantics(toggleFinder);
          check(toggleNode.getSemanticsData().hasAction(SemanticsAction.tap))
              .isTrue;

          final Finder cardFinder = find.bySemanticsLabel(
            RegExp(r'^View details for Read 10 pages'),
          );
          check(cardFinder.evaluate()).isNotEmpty;
          final SemanticsNode cardNode = tester.getSemantics(cardFinder);
          check(cardNode.getSemanticsData().hasAction(SemanticsAction.tap))
              .isTrue;

          // Tap toggle -> 1 of 1 done (100%).
          await tester.tap(toggleFinder);
          await tester.pumpAndSettle();
          check(find.text('1 of 1 done').evaluate()).isNotEmpty;
          check(find.text('100%').evaluate()).isNotEmpty;

          // Expand collapsed "Not scheduled today (1)" section and log bonus.
          await tester.tap(find.text('Not scheduled today (1)'));
          await tester.pumpAndSettle();
          check(find.text('Sunday meal prep').evaluate()).isNotEmpty;

          await tester.tap(
            find.bySemanticsLabel("Mark 'Sunday meal prep' as done for today"),
          );
          await tester.pumpAndSettle();
          check(find.text('+1 bonus').evaluate()).isNotEmpty;

          // Tap card body to open detail.
          await tester.tap(
            find.bySemanticsLabel(RegExp(r'^View details for Read 10 pages')),
          );
          await tester.pumpAndSettle();
          check(openedDetailId).equals('h1');
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'displays rest day, all-archived empty state, and STORAGE_CORRUPTED recovery flow',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1. Rest day state (only Saturday habit on a Monday).
        final FakeHabitRepository restRepo = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'sat',
              title: 'Saturday run',
              schedule: HabitSchedule.specificWeekdays(<int>[6]),
            ),
          ],
          clock: _fixedMonday,
        );
        final TodayViewModel restVm = TodayViewModel(
          habitRepository: restRepo,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          restVm.dispose();
          restRepo.dispose();
        });

        await tester.pumpWidget(
          _wrapThemed(
            TodayScreen(
              viewModel: restVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onViewArchivedHabits: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Rest day').evaluate()).isNotEmpty;
        check(find.text('No habits scheduled for today.').evaluate())
            .isNotEmpty;

        // 2. All-archived empty state.
        bool viewedArchived = false;
        final FakeHabitRepository archivedRepo = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'arch',
              title: 'Archived habit',
              archivedAt: DateTime.utc(2026, 6, 10, 10, 0),
            ),
          ],
          clock: _fixedMonday,
        );
        final TodayViewModel archivedVm = TodayViewModel(
          habitRepository: archivedRepo,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          archivedVm.dispose();
          archivedRepo.dispose();
        });

        await tester.pumpWidget(
          _wrapThemed(
            TodayScreen(
              viewModel: archivedVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onViewArchivedHabits: () => viewedArchived = true,
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('No active habits').evaluate()).isNotEmpty;
        check(find.text('Create a habit').evaluate()).isEmpty;
        check(find.textContaining('top right').evaluate()).isNotEmpty;
        await tester.tap(find.text('View archived habits'));
        await tester.pumpAndSettle();
        check(viewedArchived).isTrue;

        // 3. Corrupted storage non-destructive recovery flow.
        final FakeHabitRepository corruptRepo = FakeHabitRepository(
          initialHealth: const StorageHealthCorrupted(
            corruptedKeys: <String>['dh_v1_habits'],
          ),
          clock: _fixedMonday,
        );
        final TodayViewModel corruptVm = TodayViewModel(
          habitRepository: corruptRepo,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          corruptVm.dispose();
          corruptRepo.dispose();
        });

        await tester.pumpWidget(
          _wrapThemed(
            TodayScreen(
              viewModel: corruptVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
              onViewArchivedHabits: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text("Couldn't read saved habits").evaluate()).isNotEmpty;
        check(find.text('Retry loading').evaluate()).isNotEmpty;

        await tester.tap(find.text('Reset local data'));
        await tester.pumpAndSettle();
        check(find.text('Reset local data?').evaluate()).isNotEmpty;

        // Confirm destructive reset -> recovers cleanly to first-run state.
        await tester.tap(find.text('Reset local data').last);
        await tester.pumpAndSettle();
        check(find.text('Start your daily rhythm').evaluate()).isNotEmpty;
        check(find.text('Create a habit').evaluate()).isEmpty;
        check(find.textContaining('top right').evaluate()).isNotEmpty;
      },
    );
  });

  group('HistoryScreen', () {
    testWidgets(
      'renders Monday-first calendar and 2-pane split cleanly across full viewport matrix',
      (WidgetTester tester) async {
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(id: 'h1', title: 'Daily stretch', sortOrder: 0),
            _sampleHabit(id: 'h2', title: 'Evening walk', sortOrder: 1),
          ],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{'h1'},
            const LocalDate(year: 2026, month: 6, day: 14): <String>{
              'h1',
              'h2',
            },
          },
          clock: _fixedMonday,
        );
        final HistoryViewModel viewModel = HistoryViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode themeMode) => _wrapThemed(
            HistoryScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
            ),
            themeMode,
          ),
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.text('History').evaluate()).isNotEmpty;
            check(find.text('June 2026').evaluate()).isNotEmpty;
            // Monday-first weekday headers are present.
            check(find.text('Mon').evaluate()).isNotEmpty;
            check(find.text('Sun').evaluate()).isNotEmpty;
          },
        );
      },
    );

    testWidgets(
      'supports retroactive past-day check-in toggle and prevents navigating past current month',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(id: 'h1', title: 'Daily stretch', sortOrder: 0),
          ],
          clock: _fixedMonday,
        );
        final HistoryViewModel viewModel = HistoryViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          _wrapThemed(
            HistoryScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (String _) {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Next month button is disabled on current month (June 2026).
        await tester.tap(find.byIcon(Icons.chevron_right));
        await tester.pumpAndSettle();
        check(find.text('June 2026').evaluate()).isNotEmpty;

        // Previous month navigates to May 2026, then Next returns to June 2026.
        await tester.tap(find.byIcon(Icons.chevron_left));
        await tester.pumpAndSettle();
        check(find.text('May 2026').evaluate()).isNotEmpty;

        await tester.tap(find.byIcon(Icons.chevron_right));
        await tester.pumpAndSettle();
        check(find.text('June 2026').evaluate()).isNotEmpty;

        // Select yesterday (Sunday, Jun 14, 2026) and toggle retroactively.
        viewModel.selectDate(const LocalDate(year: 2026, month: 6, day: 14));
        await tester.pumpAndSettle();

        final Finder toggleYesterday = find.bySemanticsLabel(
          "Mark 'Daily stretch' as done for Sunday, June 14",
        );
        await tester.scrollUntilVisible(
          toggleYesterday,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(toggleYesterday);
        await tester.pumpAndSettle();

        check(
          repository.snapshot.value.isCompleted(
            'h1',
            const LocalDate(year: 2026, month: 6, day: 14),
          ),
        ).isTrue;
        check(find.text("Marked 'Daily stretch' done for Jun 14").evaluate())
            .isNotEmpty;
      },
    );
  });

  group('SettingsScreen & ArchivedHabitsScreen', () {
    testWidgets('renders SettingsScreen across full viewport matrix', (
      WidgetTester tester,
    ) async {
      final FakeHabitRepository repository = FakeHabitRepository(
        initialHabits: <Habit>[
          _sampleHabit(
            id: 'h1',
            title: 'Morning stretch',
            reminder: const HabitReminder(hour: 7, minute: 0),
            sortOrder: 0,
          ),
          _sampleHabit(id: 'h2', title: 'Evening reading', sortOrder: 1),
          _sampleHabit(
            id: 'h3',
            title: 'Old cold shower',
            sortOrder: 2,
            archivedAt: DateTime.utc(2026, 6, 10, 12, 0),
          ),
        ],
        clock: _fixedMonday,
      );
      final SettingsViewModel viewModel = SettingsViewModel(
        habitRepository: repository,
        reminderService: FakeReminderNotificationService(
          permissionStatus: NotificationPermissionStatus.granted,
          timezoneIdentifier: 'America/New_York',
        ),
        clock: _fixedMonday,
      );
      addTearDown(() {
        viewModel.dispose();
        repository.dispose();
      });

      await pumpScreenMatrix(
        tester,
        (ThemeMode themeMode) => _wrapThemed(
          SettingsScreen(
            viewModel: viewModel,
            onOpenArchivedHabits: () {},
            onOpenDesignSystem: () {},
          ),
          themeMode,
        ),
        verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
          final Finder settingsScrollable = find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          );
          tester.state<ScrollableState>(settingsScrollable).position.jumpTo(0);
          await tester.pumpAndSettle();
          check(find.text('Settings').evaluate()).isNotEmpty;
          check(find.text('Appearance').evaluate()).isNotEmpty;
          check(find.text('Theme mode').evaluate()).isNotEmpty;
          await tester.scrollUntilVisible(
            find.text('Archived habits'),
            200,
            scrollable: settingsScrollable,
          );
          check(find.text('Archived habits').evaluate()).isNotEmpty;
        },
      );
    });

    testWidgets(
      'ArchivedHabitsScreen renders across viewport matrix and supports restore and permanent delete confirm',
      (WidgetTester tester) async {
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h1',
              title: 'Alpha habit',
              sortOrder: 0,
              archivedAt: DateTime.utc(2026, 6, 10, 12, 0),
            ),
            _sampleHabit(
              id: 'h2',
              title: 'Beta habit',
              sortOrder: 1,
              archivedAt: DateTime.utc(2026, 6, 11, 12, 0),
            ),
          ],
          clock: _fixedMonday,
        );
        final SettingsViewModel viewModel = SettingsViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode themeMode) => _wrapThemed(
            ArchivedHabitsScreen(
              viewModel: viewModel,
              onBack: () {},
              onOpenHabitDetail: (String _) {},
            ),
            themeMode,
          ),
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.text('Archived habits').evaluate()).isNotEmpty;
            check(find.text('Beta habit').evaluate()).isNotEmpty;
          },
        );

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _wrapThemed(
            ArchivedHabitsScreen(
              viewModel: viewModel,
              onBack: () {},
              onOpenHabitDetail: (String _) {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Restore first archived habit (Beta habit, most recently archived).
        await tester.tap(find.text('Restore').first);
        await tester.pumpAndSettle();
        check(find.text("Restored 'Beta habit'").evaluate()).isNotEmpty;
        check(repository.snapshot.value.activeHabits.length).equals(1);
        check(repository.snapshot.value.archivedHabits.length).equals(1);

        // Permanently delete remaining archived habit (Alpha habit).
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();
        check(find.text('Delete habit permanently?').evaluate()).isNotEmpty;

        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.habitById('h1')).isNull;
        check(repository.snapshot.value.habitById('h2')).isNotNull();
        check(find.text('No archived habits').evaluate()).isNotEmpty;
      },
    );
  });

  group('HabitDetailScreen', () {
    testWidgets(
      'renders active habit detail cleanly across full viewport matrix',
      (WidgetTester tester) async {
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h1',
              title: 'Morning mobility',
              note: '10 minutes of hip and shoulder drills',
              reminder: const HabitReminder(hour: 7, minute: 15),
            ),
          ],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{'h1'},
            const LocalDate(year: 2026, month: 6, day: 14): <String>{'h1'},
          },
          clock: _fixedMonday,
        );
        final HabitDetailViewModel viewModel = HabitDetailViewModel(
          habitId: 'h1',
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
          ),
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode themeMode) => _wrapThemed(
            HabitDetailScreen(
              viewModel: viewModel,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
            themeMode,
          ),
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.text('Morning mobility').evaluate()).isNotEmpty;
            check(find.text('Current streak').evaluate()).isNotEmpty;
            check(find.text('Best streak').evaluate()).isNotEmpty;
          },
        );
      },
    );

    testWidgets(
      'handles archived read-only banner + restore, unknown habit not found, and More sheet delete flow',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        bool navigatedBack = false;
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'arch-1',
              title: 'Evening stretch',
              archivedAt: DateTime.utc(2026, 6, 10, 20, 0),
            ),
          ],
          clock: _fixedMonday,
        );
        final HabitDetailViewModel archivedVm = HabitDetailViewModel(
          habitId: 'arch-1',
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          archivedVm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          _wrapThemed(
            HabitDetailScreen(
              viewModel: archivedVm,
              onBack: () => navigatedBack = true,
              onBackToToday: () {},
              onEdit: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Archived habit shows read-only warning & Restore habit button.
        check(find.text('Restore habit').evaluate()).isNotEmpty;
        check(find.byIcon(Icons.edit_outlined).evaluate()).isEmpty;

        // Restore habit -> becomes active and Edit icon appears.
        await tester.tap(find.text('Restore habit'));
        await tester.pumpAndSettle();
        check(find.byIcon(Icons.edit_outlined).evaluate()).isNotEmpty;

        // Open More actions sheet -> Delete habit -> Confirm -> navigates back.
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        check(find.text('Habit actions').evaluate()).isNotEmpty;
        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();
        check(find.text('Delete habit permanently?').evaluate()).isNotEmpty;
        await tester.tap(find.text('Delete permanently').last);
        await tester.pumpAndSettle();
        check(navigatedBack).isTrue;
        check(repository.snapshot.value.habitById('arch-1')).isNull;

        // Unknown habit ID renders HABIT_NOT_FOUND recovery state.
        final HabitDetailViewModel missingVm = HabitDetailViewModel(
          habitId: 'does-not-exist',
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(missingVm.dispose);

        await tester.pumpWidget(
          _wrapThemed(
            HabitDetailScreen(
              viewModel: missingVm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Habit not found').evaluate()).isNotEmpty;
        check(find.text('Back to Today').evaluate()).isNotEmpty;
      },
    );
  });

  group('HabitFormScreen', () {
    testWidgets(
      'renders create form cleanly across full viewport matrix including keyboard and 200% text',
      (WidgetTester tester) async {
        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );
        final HabitFormViewModel viewModel = HabitFormViewModel(
          habitRepository: repository,
          reminderService: reminderService,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode themeMode) => _wrapThemed(
            HabitFormScreen(
              viewModel: viewModel,
              onClose: () {},
              onBackToToday: () {},
            ),
            themeMode,
          ),
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.text('New habit').evaluate()).isNotEmpty;
            check(find.text('Habit name').evaluate()).isNotEmpty;
          },
        );
      },
    );

    testWidgets(
      'validates inline, preserves reminder draft time, shows denied/unsupported banners, and guards dirty discard',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        bool closed = false;
        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService deniedService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
            );
        final HabitFormViewModel viewModel = HabitFormViewModel(
          habitRepository: repository,
          reminderService: deniedService,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          _wrapThemed(
            HabitFormScreen(
              viewModel: viewModel,
              onClose: () => closed = true,
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Submit empty form -> inline title validation error.
        final Finder saveBtn = find.text('Save habit');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        check(find.text('Enter a habit name.').evaluate()).isNotEmpty;

        // Switch to Specific days and toggle off all selected days -> weekdays error.
        await tester.scrollUntilVisible(
          find.text('Specific days'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Specific days'));
        await tester.pumpAndSettle();
        // Verify Monday-first chips exist (Mon..Sun).
        check(find.text('Mon').evaluate()).isNotEmpty;
        check(find.text('Sun').evaluate()).isNotEmpty;
        // Clear all weekdays via ViewModel to exercise empty-days validation.
        for (final int day in <int>[1, 2, 3, 4, 5]) {
          viewModel.toggleWeekday(day);
        }
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        check(find.text('Choose at least one day of the week.').evaluate())
            .isNotEmpty;

        // Toggle Daily reminder on -> shows denied permission warning banner with Check again & Dismiss.
        viewModel.setReminderTime(hour: 19, minute: 45);
        await tester.scrollUntilVisible(
          find.text('Daily reminder'),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        check(find.text('Check again').evaluate()).isNotEmpty;
        check(find.text('Dismiss').evaluate()).isNotEmpty;

        // Toggle reminder off and back on -> preserves 19:45 draft time.
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        check(viewModel.reminderHour).equals(19);
        check(viewModel.reminderMinute).equals(45);

        // Dismiss denied banner -> hides banner.
        await tester.ensureVisible(find.text('Dismiss'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dismiss'));
        await tester.pumpAndSettle();
        check(find.text('Check again').evaluate()).isEmpty;

        // Dirty form cancel prompts "Discard changes?" confirm dialog.
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        check(find.text('Discard changes?').evaluate()).isNotEmpty;

        // Confirm Discard closes screen.
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        check(closed).isTrue;

        // Unsupported platform omits the entire reminder section card cleanly
        // while preserving any pre-existing reminder untouched in the ViewModel.
        final HabitFormViewModel unsupportedVm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.unsupported,
          ),
        );
        addTearDown(unsupportedVm.dispose);
        await unsupportedVm.setReminderEnabled(enabled: true);

        await tester.pumpWidget(
          _wrapThemed(
            HabitFormScreen(
              viewModel: unsupportedVm,
              onClose: () {},
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Daily reminder').evaluate()).isEmpty;
        check(find.byType(Switch).evaluate()).isEmpty;
      },
    );
  });
}
