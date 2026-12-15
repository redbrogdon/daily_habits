import 'dart:ui' show Tristate;

import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_appearance.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/themes/design_tokens.dart';
import 'package:daily_habits/ui/core/themes/habit_appearance_tokens.dart';
import 'package:daily_habits/ui/core/ui/app_habit_appearance.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_detail_screen.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_form_screen.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/ui/history/widgets/history_screen.dart';
import 'package:daily_habits/ui/manage/view_models/manage_view_model.dart';
import 'package:daily_habits/ui/manage/widgets/manage_screen.dart';
import 'package:daily_habits/ui/shared/habit_calendar_widgets.dart';
import 'package:daily_habits/ui/shared/habit_checkin_toggle.dart';
import 'package:daily_habits/ui/shared/habit_skip_toggle.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:daily_habits/ui/today/widgets/today_screen.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DateTime _fixedMonday() => DateTime(2026, 6, 15, 9, 0);

Habit _sampleHabit({
  required String id,
  required String title,
  int sortOrder = 0,
}) => Habit(
  id: id,
  title: title,
  note: 'Short cue',
  schedule: const HabitSchedule.daily(),
  reminder: const HabitReminder(hour: 8, minute: 0),
  sortOrder: sortOrder,
  isArchived: false,
  createdAt: DateTime.utc(2026, 6, 1, 8, 0),
  updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
  archivedAt: null,
);

void main() {
  group('Accessibility, Lifecycle & Layout Hardening', () {
    testWidgets(
      'keeps 7-day strip and monthly calendar day cells >= 48x48dp on 360px '
      'compact phones in HistoryScreen and HabitDetailScreen',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit habit = _sampleHabit(id: 'h1', title: 'Morning walk');
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[habit],
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();

        final HistoryViewModel historyVm = HistoryViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );
        addTearDown(historyVm.dispose);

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

        final Finder stripCells = find.descendant(
          of: find.byType(HabitSevenDayStripCard),
          matching: find.byType(InkWell),
        );
        check(stripCells.evaluate().length).equals(7);
        for (final Element element in stripCells.evaluate()) {
          final Size size = element.renderObject!.paintBounds.size;
          check(size.width).isGreaterOrEqual(48.0);
          check(size.height).isGreaterOrEqual(48.0);
        }

        final Finder monthCells = find.descendant(
          of: find.byType(HabitMonthCalendarCard),
          matching: find.byType(InkWell),
        );
        check(monthCells.evaluate()).isNotEmpty;
        for (final Element element in monthCells.evaluate()) {
          final Size size = element.renderObject!.paintBounds.size;
          check(size.width).isGreaterOrEqual(48.0);
          check(size.height).isGreaterOrEqual(48.0);
        }

        // Verify HabitDetailScreen at 360px also preserves >= 48x48dp cells.
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: habit.id,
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

        final Finder detailStripCells = find.descendant(
          of: find.byType(HabitSevenDayStripCard),
          matching: find.byType(InkWell),
        );
        check(detailStripCells.evaluate().length).equals(7);
        for (final Element element in detailStripCells.evaluate()) {
          final Size size = element.renderObject!.paintBounds.size;
          check(size.width).isGreaterOrEqual(48.0);
          check(size.height).isGreaterOrEqual(48.0);
        }
      },
    );

    testWidgets(
      'ManageScreen emits SemanticsService announcement on accessible reorder',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final List<String> announcements = <String>[];
        tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<
          Object?
        >(SystemChannels.accessibility, (Object? message) async {
          if (message is Map<Object?, Object?> &&
              message['type'] == 'announce') {
            final Object? data = message['data'];
            if (data is Map<Object?, Object?> && data['message'] is String) {
              announcements.add(data['message']! as String);
            }
          }
          return null;
        });
        addTearDown(() {
          tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<Object?>(
                SystemChannels.accessibility,
                null,
              );
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(id: 'h1', title: 'First habit', sortOrder: 0),
            _sampleHabit(id: 'h2', title: 'Second habit', sortOrder: 1),
          ],
          clock: _fixedMonday,
        );
        final ManageViewModel manageVm = ManageViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(manageVm.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ManageScreen(
              viewModel: manageVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onEditHabit: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Move First habit down'));
        await tester.pumpAndSettle();

        check(announcements).contains("Moved 'First habit' to position 2 of 2");
      },
    );

    testWidgets(
      'TodayScreen emits SemanticsService announcement on accessible reorder '
      'and preserves >= 48x48dp drag handle and move button targets',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final List<String> announcements = <String>[];
        tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<
          Object?
        >(SystemChannels.accessibility, (Object? message) async {
          if (message is Map<Object?, Object?> &&
              message['type'] == 'announce') {
            final Object? data = message['data'];
            if (data is Map<Object?, Object?> && data['message'] is String) {
              announcements.add(data['message']! as String);
            }
          }
          return null;
        });
        addTearDown(() {
          tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<Object?>(
                SystemChannels.accessibility,
                null,
              );
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(id: 'h1', title: 'First habit', sortOrder: 0),
            _sampleHabit(id: 'h2', title: 'Second habit', sortOrder: 1),
          ],
          clock: _fixedMonday,
        );
        final TodayViewModel todayVm = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          todayVm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: TodayScreen(
              viewModel: todayVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Today omits inline drag handles; reordering uses AppBar Move controls.
        check(find.byType(ReorderableDragStartListener).evaluate()).isEmpty;
        check(find.byIcon(Icons.drag_handle).evaluate()).isEmpty;

        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          check(find.bySemanticsLabel(RegExp('Drag to reorder')).evaluate())
              .isEmpty;

          // Toggle accessible Move up / Move down controls from AppBar.
          await tester.tap(find.byTooltip('Reorder habits'));
          await tester.pumpAndSettle();
          check(find.byTooltip('Done reordering').evaluate()).isNotEmpty;
          check(find.bySemanticsLabel(RegExp('Drag to reorder')).evaluate())
              .isEmpty;

          final Finder moveDownFinder = find.byTooltip('Move First habit down');
          check(moveDownFinder.evaluate()).isNotEmpty;
          final Size moveDownSize = tester.getSize(moveDownFinder);
          check(moveDownSize.width).isGreaterOrEqual(48.0);
          check(moveDownSize.height).isGreaterOrEqual(48.0);

          await tester.tap(moveDownFinder);
          await tester.pumpAndSettle();

          check(announcements)
              .contains("Moved 'First habit' to position 2 of 2");
          check(
            repository.snapshot.value.activeHabits
                .map((Habit h) => h.id)
                .toList(),
          ).deepEquals(<String>['h2', 'h1']);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'HabitFormScreen renders weekdays validation error with error icon, '
      'liveRegion semantics, and accessibility announcement on failed submit',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final List<String> announcements = <String>[];
        tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<
          Object?
        >(SystemChannels.accessibility, (Object? message) async {
          if (message is Map<Object?, Object?> &&
              message['type'] == 'announce') {
            final Object? data = message['data'];
            if (data is Map<Object?, Object?> && data['message'] is String) {
              announcements.add(data['message']! as String);
            }
          }
          return null;
        });
        addTearDown(() {
          tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<Object?>(
                SystemChannels.accessibility,
                null,
              );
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

        await tester.enterText(
          find.byType(TextFormField).first,
          'Strength workout',
        );
        final Finder specificDaysFinder = find.text('Specific days');
        await tester.scrollUntilVisible(
          specificDaysFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(specificDaysFinder);
        await tester.pumpAndSettle();

        for (final String shortDay in const <String>[
          'Mon',
          'Tue',
          'Wed',
          'Thu',
          'Fri',
        ]) {
          await tester.ensureVisible(find.text(shortDay));
          await tester.tap(find.text(shortDay));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        final Finder saveBtn = find.text('Save habit');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        check(find.byIcon(Icons.error_outline).evaluate()).isNotEmpty;
        final Finder errorFinder = find.text(
          'Choose at least one day of the week.',
        );
        check(errorFinder.evaluate()).isNotEmpty;
        final SemanticsHandle semanticsHandle = tester.ensureSemantics();
        try {
          check(tester.getSemantics(errorFinder).flagsCollection.isLiveRegion)
              .isTrue;
        } finally {
          semanticsHandle.dispose();
        }
        check(announcements.any((String m) => m.contains('day'))).isTrue;
      },
    );

    testWidgets(
      'HabitDetailScreen displays STORAGE_READ_FAILED retry banner and '
      'reconciles reminders after recovery',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeLocalStorageService storage = FakeLocalStorageService(
          shouldFailReads: true,
          clock: _fixedMonday,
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
            initialLocation: Routes.habitDetail('h1'),
          ),
        );
        await tester.pumpAndSettle();

        check(find.text("Couldn't load your habits").evaluate()).isNotEmpty;
        check(reminderService.reconcileCallCount).equals(0);

        storage.shouldFailReads = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        // Storage recovered to Ready (habit h1 absent in empty store ->
        // Habit not found) AND app reconciled reminders on recovery!
        check(find.text('Habit not found').evaluate()).isNotEmpty;
        check(reminderService.reconcileCallCount).isGreaterThan(0);
      },
    );

    testWidgets(
      'TodayScreen Undo reverts captured targetDate even after midnight '
      'rollover',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        DateTime now = DateTime(2026, 6, 15, 23, 59);
        DateTime clock() => now;
        final Habit habit = _sampleHabit(id: 'h1', title: 'Read 10 pages');
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[habit],
          clock: clock,
        );
        final TodayViewModel todayVm = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: clock,
        );
        addTearDown(todayVm.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: TodayScreen(
              viewModel: todayVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final LocalDate monday = const LocalDate(year: 2026, month: 6, day: 15);
        final LocalDate tuesday = const LocalDate(
          year: 2026,
          month: 6,
          day: 16,
        );

        await tester.tap(
          find.bySemanticsLabel("Mark 'Read 10 pages' as done for today"),
        );
        await tester.pumpAndSettle();
        check(repository.snapshot.value.isCompleted('h1', monday)).isTrue;

        // Advance clock past midnight before tapping Undo.
        now = DateTime(2026, 6, 16, 0, 1);
        todayVm.refreshDate();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        check(repository.snapshot.value.isCompleted('h1', monday)).isFalse;
        check(repository.snapshot.value.isCompleted('h1', tuesday)).isFalse;
      },
    );

    test(
      'ViewModels tolerate disposal while recovery commands are in flight',
      () async {
        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();

        final TodayViewModel todayVm = TodayViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );
        final HistoryViewModel historyVm = HistoryViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );
        final ManageViewModel manageVm = ManageViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );

        final Future<Object?> f1 = todayVm.retryLoad();
        final Future<Object?> f2 = historyVm.retryLoad();
        final Future<Object?> f3 = manageVm.retryLoad();

        todayVm.dispose();
        historyVm.dispose();
        manageVm.dispose();

        // Completing in-flight futures after dispose must not throw.
        await Future.wait<Object?>(<Future<Object?>>[f1, f2, f3]);
      },
    );

    testWidgets(
      'HabitIconPicker and HabitColorPicker enforce >= 48x48dp targets, '
      'SemanticsAction.tap, non-color cues, and reduced-motion transitions',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        HabitIcon pickedIcon = HabitIcon.general;
        HabitColor pickedColor = HabitColor.pine;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 800),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: StatefulBuilder(
                    builder: (BuildContext context, StateSetter setState) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          HabitIconPicker(
                            selectedIcon: pickedIcon,
                            activeColor: pickedColor,
                            onSelected: (HabitIcon next) {
                              setState(() => pickedIcon = next);
                            },
                          ),
                          const SizedBox(height: 16),
                          HabitColorPicker(
                            selectedColor: pickedColor,
                            onSelected: (HabitColor next) {
                              setState(() => pickedColor = next);
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All 12 icon tiles and 10 color swatches enforce >= 48x48dp targets.
        final Finder iconTiles = find.descendant(
          of: find.byType(HabitIconPicker),
          matching: find.byType(InkWell),
        );
        check(iconTiles.evaluate().length).equals(HabitIcon.values.length);
        for (final Element el in iconTiles.evaluate()) {
          final Size size = el.renderObject!.paintBounds.size;
          check(size.width).isGreaterOrEqual(48.0);
          check(size.height).isGreaterOrEqual(48.0);
        }

        final Finder colorSwatches = find.descendant(
          of: find.byType(HabitColorPicker),
          matching: find.byType(InkWell),
        );
        check(colorSwatches.evaluate().length).equals(HabitColor.values.length);
        for (final Element el in colorSwatches.evaluate()) {
          final Size size = el.renderObject!.paintBounds.size;
          check(size.width).isGreaterOrEqual(48.0);
          check(size.height).isGreaterOrEqual(48.0);
        }

        // Verify Semantics labels, selected flags, and SemanticsAction.tap
        // using try/finally disposal of SemanticsHandle.
        final SemanticsHandle semanticsHandle = tester.ensureSemantics();
        try {
          for (final HabitIcon icon in HabitIcon.values) {
            final Finder tile = find.bySemanticsLabel('${icon.label} icon');
            check(tile.evaluate()).isNotEmpty;
            final SemanticsNode node = tester.getSemantics(tile);
            check(node.flagsCollection.isButton).isTrue;
            check(node.flagsCollection.isSelected).equals(
              icon == HabitIcon.general ? Tristate.isTrue : Tristate.isFalse,
            );
            check(node.getSemanticsData().hasAction(SemanticsAction.tap))
                .isTrue;
          }

          for (final HabitColor color in HabitColor.values) {
            final Finder swatch = find.bySemanticsLabel('${color.label} color');
            check(swatch.evaluate()).isNotEmpty;
            final SemanticsNode node = tester.getSemantics(swatch);
            check(node.flagsCollection.isButton).isTrue;
            check(node.flagsCollection.isSelected).equals(
              color == HabitColor.pine ? Tristate.isTrue : Tristate.isFalse,
            );
            check(node.getSemanticsData().hasAction(SemanticsAction.tap))
                .isTrue;
          }

          // Tap Walk icon & Ocean color under reduced motion (Duration.zero).
          await tester.tap(find.bySemanticsLabel('Walk icon'));
          await tester.pump();
          await tester.tap(find.bySemanticsLabel('Ocean color'));
          await tester.pump();

          check(pickedIcon).equals(HabitIcon.walk);
          check(pickedColor).equals(HabitColor.ocean);
          check(find.text('· Walk').evaluate()).isNotEmpty;
          check(find.text('· Ocean').evaluate()).isNotEmpty;

          // Selected color swatch renders inner Icons.check AND 2px onSurface ring.
          final Finder oceanSwatch = find.bySemanticsLabel('Ocean color');
          check(
            find
                .descendant(of: oceanSwatch, matching: find.byIcon(Icons.check))
                .evaluate(),
          ).isNotEmpty;
          final AnimatedContainer ringContainer = tester
              .widget<AnimatedContainer>(
                find.descendant(
                  of: oceanSwatch,
                  matching: find.byType(AnimatedContainer),
                ),
              );
          check(ringContainer.duration).equals(Duration.zero);
          final BoxDecoration decoration =
              ringContainer.decoration! as BoxDecoration;
          final Border border = decoration.border! as Border;
          check(border.top.color)
              .equals(AppTheme.light().colorScheme.onSurface);
          check(border.top.width).equals(2.0);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'HabitSkipToggle satisfies >= 48x48dp target, SemanticsAction.tap, '
      'reduced motion, tooltips, WCAG AA Light/Dark contrast, and Today '
      '320px + 200% text-scale action-footer reflow with zero overflows',
      (WidgetTester tester) async {
        // 1) WCAG 2.1 AA contrast check in both Light & Dark Nordic Calm themes.
        for (final ThemeData theme in <ThemeData>[
          AppTheme.light(),
          AppTheme.dark(),
        ]) {
          final ColorScheme scheme = theme.colorScheme;
          // Selected secondary fill vs onSecondary icon >= 4.5:1.
          check(wcagContrastRatio(scheme.onSecondary, scheme.secondary))
              .isGreaterOrEqual(4.5);
          // Unselected outline border vs card surface >= 3.0:1 (WCAG 1.4.11).
          check(
            wcagContrastRatio(scheme.outline, scheme.surfaceContainerLowest),
          ).isGreaterOrEqual(3.0);
          // Unselected icon vs fill >= 4.5:1.
          check(
            wcagContrastRatio(
              scheme.onSurfaceVariant,
              scheme.surfaceContainerLowest,
            ),
          ).isGreaterOrEqual(4.5);
        }

        // 2) HabitSkipToggle hit target, Semantics, tooltip, & disableAnimations.
        bool isSkipped = false;
        final SemanticsHandle semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: Scaffold(
                  body: StatefulBuilder(
                    builder: (BuildContext context, StateSetter setState) {
                      return Center(
                        child: HabitSkipToggle(
                          isSkipped: isSkipped,
                          semanticLabel: isSkipped
                              ? "Undo skip for 'Morning walk' today"
                              : "Skip 'Morning walk' for today",
                          onTap: () => setState(() => isSkipped = !isSkipped),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final Size hitSize = tester.getSize(find.byType(HabitSkipToggle));
          check(hitSize.width).isGreaterOrEqual(48.0);
          check(hitSize.height).isGreaterOrEqual(48.0);
          check(
            find
                .byWidgetPredicate(
                  (Widget w) => w is Tooltip && w.message == 'Skip today',
                )
                .evaluate(),
          ).isNotEmpty;

          final Finder skipFinder = find.bySemanticsLabel(
            "Skip 'Morning walk' for today",
          );
          final SemanticsNode restingNode = tester.getSemantics(skipFinder);
          check(restingNode.flagsCollection.isButton).isTrue;
          check(restingNode.flagsCollection.isToggled).equals(Tristate.isFalse);
          check(restingNode.getSemanticsData().hasAction(SemanticsAction.tap))
              .isTrue;

          final AnimatedContainer container = tester.widget<AnimatedContainer>(
            find.descendant(
              of: find.byType(HabitSkipToggle),
              matching: find.byType(AnimatedContainer),
            ),
          );
          check(container.duration).equals(Duration.zero);
          check(
            find
                .descendant(
                  of: find.byType(HabitSkipToggle),
                  matching: find.byIcon(Icons.close_rounded),
                )
                .evaluate(),
          ).isNotEmpty;

          await tester.tap(skipFinder);
          await tester.pumpAndSettle();

          check(
            find
                .byWidgetPredicate(
                  (Widget w) => w is Tooltip && w.message == 'Undo skip',
                )
                .evaluate(),
          ).isNotEmpty;
          final SemanticsNode toggledNode = tester.getSemantics(
            find.bySemanticsLabel("Undo skip for 'Morning walk' today"),
          );
          check(toggledNode.flagsCollection.isToggled).equals(Tristate.isTrue);
          check(
            find
                .descendant(
                  of: find.byType(HabitSkipToggle),
                  matching: find.byIcon(Icons.close_rounded),
                )
                .evaluate(),
          ).isNotEmpty;
        } finally {
          semanticsHandle.dispose();
        }

        // 2b) HabitCheckInToggle keeps Icons.check_rounded visible in both
        //     unchecked and checked states, signaling state via background fill.
        for (final bool completed in <bool>[false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Center(
                  child: HabitCheckInToggle(
                    isCompleted: completed,
                    semanticLabel: completed
                        ? "Uncheck 'Morning walk' for today"
                        : "Mark 'Morning walk' as done for today",
                    onTap: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final Icon checkIcon = tester.widget<Icon>(
            find.descendant(
              of: find.byType(HabitCheckInToggle),
              matching: find.byIcon(Icons.check_rounded),
            ),
          );
          final ColorScheme lightScheme = AppTheme.light().colorScheme;
          check(checkIcon.color).equals(
            completed ? lightScheme.onPrimary : lightScheme.onSurfaceVariant,
          );
        }

        // 3) Narrow 320px + 200% text scale reflow (with skipped card AND
        //    reorder controls active) produces zero RenderFlex overflows.
        final List<Habit> habits = <Habit>[
          _sampleHabit(
            id: 'h1',
            title: 'Take morning prescription medication with water',
            sortOrder: 0,
          ),
          _sampleHabit(
            id: 'h2',
            title: 'Brisk morning walk outdoors',
            sortOrder: 1,
          ),
        ];
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: habits,
          initialSkippedDate: const LocalDate(year: 2026, month: 6, day: 15),
          initialSkippedHabitIds: const <String>{'h1'},
          clock: _fixedMonday,
        );
        final TodayViewModel viewModel = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        viewModel.toggleReorderControls();
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        for (final (Size size, double scale, ThemeMode mode)
            in const <(Size, double, ThemeMode)>[
              (Size(320, 568), 2.0, ThemeMode.light),
              (Size(320, 568), 2.0, ThemeMode.dark),
              (Size(390, 844), 1.0, ThemeMode.light),
              (Size(1280, 800), 2.0, ThemeMode.dark),
            ]) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = size;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MaterialApp(
              themeMode: mode,
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              builder: (BuildContext context, Widget? child) {
                return MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                );
              },
              home: TodayScreen(
                viewModel: viewModel,
                onCreateHabit: () {},
                onOpenHabitDetail: (_) {},
                onViewArchivedHabits: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          check(tester.takeException()).isNull;
          check(find.byType(HabitSkipToggle).evaluate()).isNotEmpty;
          // Skipped state is conveyed by the filled Skip toggle + muted badge
          // without a redundant "Skipped" text chip.
          check(find.text('Skipped').evaluate()).isEmpty;
          final HabitSkipToggle firstSkip = tester
              .widgetList<HabitSkipToggle>(find.byType(HabitSkipToggle))
              .first;
          check(firstSkip.isSkipped).isTrue;
          await tester.scrollUntilVisible(
            find.text('Brisk morning walk outdoors'),
            200,
          );
          await tester.pumpAndSettle();
          check(tester.takeException()).isNull;
          check(find.byType(HabitSkipToggle).evaluate()).isNotEmpty;
        }
      },
    );
  });
}
