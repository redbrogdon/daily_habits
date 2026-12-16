import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_appearance.dart';
import 'package:daily_habits/domain/models/habit_streak_summary.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/themes/habit_color_palette.dart';
import 'package:daily_habits/ui/core/ui/app_habit_appearance.dart';
import 'package:daily_habits/ui/core/ui/app_surfaces.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_detail_screen.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_form_screen.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/ui/history/widgets/history_screen.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/ui/settings/widgets/archived_habits_screen.dart';
import 'package:daily_habits/ui/settings/widgets/settings_screen.dart';
import 'package:daily_habits/ui/shared/habit_calendar_widgets.dart';
import 'package:daily_habits/ui/shared/habit_checkin_toggle.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:daily_habits/ui/today/widgets/today_screen.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/screen_matrix_harness.dart';

DateTime _fixedMonday() => DateTime(2026, 6, 15, 9, 0);

Habit _buildHabit({
  required String id,
  required String title,
  HabitIcon icon = HabitIcon.general,
  HabitColor color = HabitColor.pine,
  HabitSchedule schedule = const HabitSchedule.daily(),
  int sortOrder = 0,
  DateTime? archivedAt,
}) {
  return Habit(
    id: id,
    title: title,
    note: 'Short cue',
    icon: icon,
    color: color,
    schedule: schedule,
    reminder: null,
    sortOrder: sortOrder,
    isArchived: archivedAt != null,
    createdAt: DateTime.utc(2026, 6, 1, 8, 0),
    updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
    archivedAt: archivedAt,
  );
}

void main() {
  group('HabitFormViewModel appearance state', () {
    test(
      'defaults to general + pine in create mode, tracks isDirty, preserves '
      'appearance across validation errors, and hydrates/updates in edit mode',
      () async {
        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        addTearDown(repository.dispose);

        final HabitFormViewModel createVm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: reminders,
        );
        addTearDown(createVm.dispose);

        check(createVm.icon).equals(HabitIcon.general);
        check(createVm.color).equals(HabitColor.pine);
        check(createVm.isDirty).isFalse;

        // No-op when setting same value keeps isDirty == false.
        createVm.setIcon(HabitIcon.general);
        createVm.setColor(HabitColor.pine);
        check(createVm.isDirty).isFalse;

        createVm.setIcon(HabitIcon.walk);
        createVm.setColor(HabitColor.ocean);
        check(createVm.icon).equals(HabitIcon.walk);
        check(createVm.color).equals(HabitColor.ocean);
        check(createVm.isDirty).isTrue;

        // Submitting with blank title fails validation WITHOUT resetting icon/color.
        final Result<HabitFormSaveOutcome> failedSubmit = await createVm
            .submit();
        check(failedSubmit).isA<Error<HabitFormSaveOutcome>>();
        check(createVm.titleError).isNotNull();
        check(createVm.icon).equals(HabitIcon.walk);
        check(createVm.color).equals(HabitColor.ocean);

        // Saving valid title persists icon & color and clears isDirty.
        createVm.setTitle('Morning walk');
        final Result<HabitFormSaveOutcome> saved = await createVm.submit();
        final Habit createdHabit =
            (saved as Ok<HabitFormSaveOutcome>).value.habit;
        check(createdHabit.icon).equals(HabitIcon.walk);
        check(createdHabit.color).equals(HabitColor.ocean);
        check(createVm.isDirty).isFalse;

        // Edit mode hydrates saved icon/color with isDirty == false.
        final HabitFormViewModel editVm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: reminders,
          habitId: createdHabit.id,
        );
        addTearDown(editVm.dispose);

        check(editVm.icon).equals(HabitIcon.walk);
        check(editVm.color).equals(HabitColor.ocean);
        check(editVm.isDirty).isFalse;

        editVm.setIcon(HabitIcon.medication);
        editVm.setColor(HabitColor.rose);
        check(editVm.isDirty).isTrue;

        final Result<HabitFormSaveOutcome> updated = await editVm.submit();
        final Habit updatedHabit =
            (updated as Ok<HabitFormSaveOutcome>).value.habit;
        check(updatedHabit.icon).equals(HabitIcon.medication);
        check(updatedHabit.color).equals(HabitColor.rose);
        check(repository.snapshot.value.habitById(createdHabit.id)!.icon)
            .equals(HabitIcon.medication);
        check(repository.snapshot.value.habitById(createdHabit.id)!.color)
            .equals(HabitColor.rose);
      },
    );
  });

  group('HabitFormScreen live preview, pickers & dirty discard guard', () {
    testWidgets(
      'updates live preview on title/icon/color changes and prompts Discard '
      'changes when only icon or color changed',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _fixedMonday,
        );
        final HabitFormViewModel vm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        int closeCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: HabitFormScreen(
              viewModel: vm,
              onClose: () => closeCount++,
              onBackToToday: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initial preview shows placeholder & default appearance.
        check(find.text('Your habit').evaluate()).isNotEmpty;
        check(find.text('General · Pine').evaluate()).isNotEmpty;

        // Change ONLY icon -> live preview updates & Cancel prompts Discard.
        await tester.tap(find.bySemanticsLabel('Walk icon'));
        await tester.pumpAndSettle();
        check(find.text('Walk · Pine').evaluate()).isNotEmpty;

        await tester.tap(find.byTooltip('Cancel'));
        await tester.pumpAndSettle();
        check(find.text('Discard changes?').evaluate()).isNotEmpty;
        check(closeCount).equals(0);

        // Keep editing, then select Ocean color & enter title & save.
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Ocean color'));
        await tester.pumpAndSettle();
        check(find.text('Walk · Ocean').evaluate()).isNotEmpty;

        await tester.enterText(
          find.byType(TextFormField).first,
          'Morning walk',
        );
        await tester.pumpAndSettle();
        check(find.text('Morning walk').evaluate().length).isGreaterOrEqual(2);

        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          check(
            find
                .bySemanticsLabel(
                  'Preview: Morning walk, Walk icon, Ocean color',
                )
                .evaluate(),
          ).isNotEmpty;
        } finally {
          semantics.dispose();
        }

        final Finder saveBtn = find.text('Save habit');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        check(closeCount).equals(1);
        check(repository.snapshot.value.habits.length).equals(1);
        check(repository.snapshot.value.habits.first.icon)
            .equals(HabitIcon.walk);
        check(repository.snapshot.value.habits.first.color)
            .equals(HabitColor.ocean);
      },
    );
  });

  group('Cross-screen appearance propagation & semantic color boundaries', () {
    testWidgets(
      'TodayScreen renders HabitIconBadge, habit-colored toggle & 7-day dots '
      'while keeping DailyProgressCard on theme primary',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit oceanWalk = _buildHabit(
          id: 'h_walk',
          title: 'Morning walk',
          icon: HabitIcon.walk,
          color: HabitColor.ocean,
          sortOrder: 0,
        );
        final Habit roseMeds = _buildHabit(
          id: 'h_meds',
          title: 'Take medication',
          icon: HabitIcon.medication,
          color: HabitColor.rose,
          sortOrder: 1,
        );

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[oceanWalk, roseMeds],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{'h_walk'},
          },
          clock: _fixedMonday,
        );
        final TodayViewModel vm = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: TodayScreen(
              viewModel: vm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ThemeData lightTheme = AppTheme.light();
        final HabitColorTokens oceanTokens = HabitColorPalette.resolve(
          HabitColor.ocean,
          Brightness.light,
        );
        final HabitColorTokens roseTokens = HabitColorPalette.resolve(
          HabitColor.rose,
          Brightness.light,
        );

        // DailyProgressCard stays strictly on Nordic Calm scheme.primary.
        final LinearProgressIndicator progress = tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            );
        check(progress.color).equals(lightTheme.colorScheme.primary);

        // HabitIconBadges render with each habit's icon & color.
        final List<HabitIconBadge> badges = tester
            .widgetList<HabitIconBadge>(find.byType(HabitIconBadge))
            .toList();
        check(badges.length).equals(2);
        check(badges[0].icon).equals(HabitIcon.walk);
        check(badges[0].color).equals(HabitColor.ocean);
        check(badges[1].icon).equals(HabitIcon.medication);
        check(badges[1].color).equals(HabitColor.rose);

        // HabitCheckInToggles use uniform theme primary across all habit colors.
        final List<HabitCheckInToggle> toggles = tester
            .widgetList<HabitCheckInToggle>(find.byType(HabitCheckInToggle))
            .toList();
        check(toggles.length).equals(2);
        final AnimatedContainer checkedCircle = tester
            .widgetList<AnimatedContainer>(
              find.descendant(
                of: find.byType(HabitCheckInToggle).first,
                matching: find.byType(AnimatedContainer),
              ),
            )
            .first;
        final BoxDecoration checkedDeco =
            checkedCircle.decoration! as BoxDecoration;
        check(checkedDeco.color).equals(lightTheme.colorScheme.primary);

        // HabitMiniSevenDayDots receive each habit's HabitColorTokens.
        final List<HabitMiniSevenDayDots> dotStrips = tester
            .widgetList<HabitMiniSevenDayDots>(
              find.byType(HabitMiniSevenDayDots),
            )
            .toList();
        check(dotStrips.length).equals(2);
        check(dotStrips[0].accentTokens).equals(oceanTokens);
        check(dotStrips[1].accentTokens).equals(roseTokens);
      },
    );

    testWidgets(
      'HistoryScreen omits habit filter chips, keeps aggregate calendars on '
      'theme primary, and renders Day Summary badges',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit plumRead = _buildHabit(
          id: 'h_read',
          title: 'Evening reading',
          icon: HabitIcon.reading,
          color: HabitColor.plum,
          sortOrder: 0,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[plumRead],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{'h_read'},
          },
          clock: _fixedMonday,
        );
        final HistoryViewModel vm = HistoryViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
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

        check(find.text('All habits').evaluate()).isEmpty;

        // Calendar cards stay permanently in aggregate all-habits mode
        // (habit == null) with theme primary on completed today & 2px ring.
        final HabitSevenDayStripCard stripCard = tester
            .widget<HabitSevenDayStripCard>(
              find.byType(HabitSevenDayStripCard),
            );
        check(stripCard.habit).isNull;

        final HabitMonthCalendarCard monthCard = tester
            .widget<HabitMonthCalendarCard>(
              find.byType(HabitMonthCalendarCard),
            );
        check(monthCard.habit).isNull;

        final ThemeData lightTheme = AppTheme.light();
        final Finder selectedTodayCell = find.descendant(
          of: find.byType(HabitSevenDayStripCard),
          matching: find.bySemanticsLabel(RegExp('Monday, June 15.*selected')),
        );
        final DecoratedBox cellBox = tester.widget<DecoratedBox>(
          find.descendant(
            of: selectedTodayCell,
            matching: find.byType(DecoratedBox),
          ),
        );
        final BoxDecoration boxDeco = cellBox.decoration as BoxDecoration;
        check(boxDeco.color).equals(lightTheme.colorScheme.primary);
        final Border selectedBorder = boxDeco.border! as Border;
        check(selectedBorder.top.color)
            .equals(lightTheme.colorScheme.onSurface);
        check(selectedBorder.top.width).equals(2.0);

        // Day summary row displays small HabitIconBadge + theme-primary toggle.
        await tester.scrollUntilVisible(
          find.byType(HabitIconBadge),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final HabitIconBadge summaryBadge = tester.widget<HabitIconBadge>(
          find.byType(HabitIconBadge),
        );
        check(summaryBadge.size).equals(HabitIconBadgeSize.small);
        check(summaryBadge.icon).equals(HabitIcon.reading);
        check(summaryBadge.color).equals(HabitColor.plum);

        final AnimatedContainer summaryToggleCircle = tester
            .widgetList<AnimatedContainer>(
              find.descendant(
                of: find.byType(HabitCheckInToggle),
                matching: find.byType(AnimatedContainer),
              ),
            )
            .first;
        final BoxDecoration summaryToggleDeco =
            summaryToggleCircle.decoration! as BoxDecoration;
        check(summaryToggleDeco.color).equals(lightTheme.colorScheme.primary);
      },
    );

    testWidgets(
      'ArchivedHabitsScreen shows muted archived badges with Archived status '
      'badge; HabitDetailScreen shows large badge',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit activeHabit = _buildHabit(
          id: 'h_active',
          title: 'Healthy breakfast',
          icon: HabitIcon.diet,
          color: HabitColor.olive,
          sortOrder: 0,
        );
        final Habit archivedHabit = _buildHabit(
          id: 'h_archived',
          title: 'Old paperwork',
          icon: HabitIcon.paperwork,
          color: HabitColor.terracotta,
          sortOrder: 1,
          archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
        );

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[activeHabit, archivedHabit],
          clock: _fixedMonday,
        );
        final SettingsViewModel settingsVm = SettingsViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          settingsVm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ArchivedHabitsScreen(
              viewModel: settingsVm,
              onBack: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Archived habit shows muted medium badge + explicit Archived badge.
        final HabitIconBadge archivedBadge = tester.widget<HabitIconBadge>(
          find.byType(HabitIconBadge),
        );
        check(archivedBadge.icon).equals(HabitIcon.paperwork);
        check(archivedBadge.color).equals(HabitColor.terracotta);
        check(archivedBadge.size).equals(HabitIconBadgeSize.medium);
        check(archivedBadge.muted).isTrue;
        check(find.widgetWithText(AppStatusBadge, 'Archived').evaluate())
            .isNotEmpty;

        // HabitDetailScreen renders large badge (muted when archived).
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: archivedHabit.id,
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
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

        final HabitIconBadge detailBadge = tester.widget<HabitIconBadge>(
          find.byType(HabitIconBadge),
        );
        check(detailBadge.size).equals(HabitIconBadgeSize.large);
        check(detailBadge.icon).equals(HabitIcon.paperwork);
        check(detailBadge.color).equals(HabitColor.terracotta);
        check(detailBadge.muted).isTrue;
      },
    );

    test(
      'HabitFormViewModel preserves chosen icon & color across empty-weekdays '
      'validation error and STORAGE_WRITE_FAILED persistence failure',
      () async {
        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _fixedMonday,
        );
        final HabitFormViewModel vm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        vm.setTitle('Budget check-in');
        vm.setIcon(HabitIcon.finance);
        vm.setColor(HabitColor.amber);
        vm.setFrequency(HabitFrequency.specificWeekdays);
        for (final int day in const <int>[1, 2, 3, 4, 5]) {
          vm.toggleWeekday(day);
        }

        // Empty weekdays error preserves icon & color.
        final Result<HabitFormSaveOutcome> weekdayFailure = await vm.submit();
        check(weekdayFailure).isA<Error<HabitFormSaveOutcome>>();
        check(vm.weekdaysError).isNotNull();
        check(vm.icon).equals(HabitIcon.finance);
        check(vm.color).equals(HabitColor.amber);

        // Restore weekday, trigger STORAGE_WRITE_FAILED -> preserves icon & color.
        vm.toggleWeekday(1);
        repository.nextErrorCode = DomainErrorCode.storageWriteFailed;
        final Result<HabitFormSaveOutcome> storageFailure = await vm.submit();
        check(storageFailure).isA<Error<HabitFormSaveOutcome>>();
        check(vm.generalError).isNotNull();
        check(vm.icon).equals(HabitIcon.finance);
        check(vm.color).equals(HabitColor.amber);
        check(vm.isDirty).isTrue;
      },
    );

    testWidgets(
      'Edit mode hydrates saved appearance cleanly, prompts Discard changes '
      'on Cancel/back when only color changes, and propagates saved edits '
      'across Detail, Today, History, and Settings',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit medHabit = _buildHabit(
          id: 'h_med',
          title: 'Take medication',
          icon: HabitIcon.medication,
          color: HabitColor.rose,
          sortOrder: 0,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[medHabit],
          clock: _fixedMonday,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminders,
            clock: _fixedMonday,
            themeMode: ThemeMode.light,
            initialLocation: Routes.habitDetail(medHabit.id),
          ),
        );
        await tester.pumpAndSettle();

        // Open Edit Habit from Habit Detail.
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        check(find.text('Edit habit').evaluate()).isNotEmpty;
        check(find.text('Medication · Rose').evaluate()).isNotEmpty;

        // Unchanged edit form closes immediately without Discard dialog.
        await tester.tap(find.byTooltip('Cancel'));
        await tester.pumpAndSettle();
        check(find.text('Discard changes?').evaluate()).isEmpty;
        check(find.byIcon(Icons.edit_outlined).evaluate()).isNotEmpty;

        // Re-open Edit Habit and change ONLY color (Rose -> Teal).
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Teal color'));
        await tester.pumpAndSettle();
        check(find.text('Medication · Teal').evaluate()).isNotEmpty;

        // System back / Cancel prompts "Discard changes?" because only color changed.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        check(find.text('Discard changes?').evaluate()).isNotEmpty;
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();

        // Save changes -> returns to Habit Detail with Teal color immediately.
        final Finder saveBtn = find.text('Save changes');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final HabitIconBadge detailBadge = tester.widget<HabitIconBadge>(
          find.byType(HabitIconBadge),
        );
        check(detailBadge.icon).equals(HabitIcon.medication);
        check(detailBadge.color).equals(HabitColor.teal);

        // Return to Today -> verifies Today reflects Medication + Teal.
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        final HabitIconBadge todayBadge = tester.widget<HabitIconBadge>(
          find.byType(HabitIconBadge),
        );
        check(todayBadge.icon).equals(HabitIcon.medication);
        check(todayBadge.color).equals(HabitColor.teal);

        // Switch to History -> Day Summary reflects Medication + Teal.
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byType(HabitIconBadge),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final HabitIconBadge historyBadge = tester.widget<HabitIconBadge>(
          find.byType(HabitIconBadge),
        );
        check(historyBadge.icon).equals(HabitIcon.medication);
        check(historyBadge.color).equals(HabitColor.teal);

        // Switch to Settings -> shows Appearance & Archived habits entry.
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        check(find.text('Appearance').evaluate()).isNotEmpty;
        await tester.scrollUntilVisible(
          find.text('Archived habits'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        check(find.text('Archived habits').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'Semantic color boundaries: All habits stays theme primary, single-habit '
      'Rose tints Done/Today while missed days & mini dots stay semantic error',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit roseHabit = _buildHabit(
          id: 'h_rose',
          title: 'Take vitamins',
          icon: HabitIcon.medication,
          color: HabitColor.rose,
          sortOrder: 0,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[roseHabit],
          initialCompletions: <LocalDate, Set<String>>{
            // Completed today (Jun 15), missed yesterday (Jun 14).
            const LocalDate(year: 2026, month: 6, day: 15): <String>{'h_rose'},
          },
          clock: _fixedMonday,
        );
        final HistoryViewModel vm = HistoryViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        final ThemeData lightTheme = AppTheme.light();
        final ColorScheme scheme = lightTheme.colorScheme;
        final HabitColorTokens roseTokens = HabitColorPalette.resolve(
          HabitColor.rose,
          Brightness.light,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: HistoryScreen(
              viewModel: vm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. On HistoryScreen (always all-habits): today completed cell stays
        //    scheme.primary and missed stays semantic error.
        final Finder todayStripCell = find.descendant(
          of: find.byType(HabitSevenDayStripCard),
          matching: find.bySemanticsLabel(RegExp('^Monday, June 15,')),
        );
        final BoxDecoration allModeTodayDeco =
            tester
                    .widget<DecoratedBox>(
                      find.descendant(
                        of: todayStripCell,
                        matching: find.byType(DecoratedBox),
                      ),
                    )
                    .decoration
                as BoxDecoration;
        check(allModeTodayDeco.color).equals(scheme.primary);

        final Finder historyMissedCell = find.descendant(
          of: find.byType(HabitSevenDayStripCard),
          matching: find.bySemanticsLabel(RegExp('^Sunday, June 14,.*missed')),
        );
        final BoxDecoration historyMissedDeco =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: historyMissedCell,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        check(historyMissedDeco.color).equals(scheme.errorContainer);
        check((historyMissedDeco.border! as Border).top.color)
            .equals(scheme.error);

        // 2. On HabitDetailScreen for single Rose habit -> completed cell tints
        //    Rose, while missed yesterday (Jun 14) stays strictly on
        //    scheme.errorContainer / error.
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: roseHabit.id,
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(detailVm.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: HabitDetailScreen(
              viewModel: detailVm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final BoxDecoration singleTodayDeco =
            tester
                    .widget<DecoratedBox>(
                      find.descendant(
                        of: todayStripCell,
                        matching: find.byType(DecoratedBox),
                      ),
                    )
                    .decoration
                as BoxDecoration;
        check(singleTodayDeco.color).equals(roseTokens.accent);

        final Finder missedStripCell = find.descendant(
          of: find.byType(HabitSevenDayStripCard),
          matching: find.bySemanticsLabel(RegExp('^Sunday, June 14, missed')),
        );
        final BoxDecoration missedDeco =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: missedStripCell,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        check(missedDeco.color).equals(scheme.errorContainer);
        check((missedDeco.border! as Border).top.color).equals(scheme.error);

        // Verify monthly calendar Done & Today legend swatches tint Rose while
        // Missed legend swatch stays semantic error.
        await tester.scrollUntilVisible(
          find.byType(HabitMonthCalendarCard),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        final Finder legendDoneRow = find.ancestor(
          of: find.descendant(
            of: find.byType(HabitMonthCalendarCard),
            matching: find.text('Done'),
          ),
          matching: find.byType(Row),
        );
        final BoxDecoration doneLegendDeco =
            tester
                    .widget<Container>(
                      find.descendant(
                        of: legendDoneRow.first,
                        matching: find.byType(Container),
                      ),
                    )
                    .decoration!
                as BoxDecoration;
        check(doneLegendDeco.color).equals(roseTokens.accent);

        final Finder legendTodayRow = find.ancestor(
          of: find.descendant(
            of: find.byType(HabitMonthCalendarCard),
            matching: find.text('Today'),
          ),
          matching: find.byType(Row),
        );
        final BoxDecoration todayLegendDeco =
            tester
                    .widget<Container>(
                      find.descendant(
                        of: legendTodayRow.first,
                        matching: find.byType(Container),
                      ),
                    )
                    .decoration!
                as BoxDecoration;
        check(todayLegendDeco.color).equals(roseTokens.container);

        // 3. HabitMiniSevenDayDots with terracotta tokens tints completed &
        //    pending while keeping missed strictly on scheme.errorContainer/error.
        final HabitColorTokens terracottaTokens = HabitColorPalette.resolve(
          HabitColor.terracotta,
          Brightness.light,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: HabitMiniSevenDayDots(
                accentTokens: terracottaTokens,
                days: const <HabitDayStatus>[
                  HabitDayStatus(
                    date: LocalDate(year: 2026, month: 6, day: 13),
                    state: HabitDayState.completed,
                  ),
                  HabitDayStatus(
                    date: LocalDate(year: 2026, month: 6, day: 14),
                    state: HabitDayState.missed,
                  ),
                  HabitDayStatus(
                    date: LocalDate(year: 2026, month: 6, day: 15),
                    state: HabitDayState.pending,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final List<BoxDecoration> dotDecorations = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(HabitMiniSevenDayDots),
                matching: find.byType(Container),
              ),
            )
            .map((Container c) => c.decoration! as BoxDecoration)
            .toList();
        check(dotDecorations.length).equals(3);
        check(dotDecorations[0].color).equals(terracottaTokens.accent);
        check(dotDecorations[1].color).equals(scheme.errorContainer);
        check((dotDecorations[1].border! as Border).top.color)
            .equals(scheme.error);
        check(dotDecorations[2].color).equals(terracottaTokens.container);
        check((dotDecorations[2].border! as Border).top.color)
            .equals(terracottaTokens.accent);
      },
    );

    testWidgets(
      'UI reordering on Today and archiving/restoring in Archived Habits '
      'preserve icon and color; disabled pickers reject taps',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit walkHabit = _buildHabit(
          id: 'h_walk',
          title: 'Morning walk',
          icon: HabitIcon.walk,
          color: HabitColor.ocean,
          sortOrder: 0,
        );
        final Habit dietHabit = _buildHabit(
          id: 'h_diet',
          title: 'Healthy breakfast',
          icon: HabitIcon.diet,
          color: HabitColor.olive,
          sortOrder: 1,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[walkHabit, dietHabit],
          clock: _fixedMonday,
        );
        final TodayViewModel todayVm = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        final SettingsViewModel settingsVm = SettingsViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          todayVm.dispose();
          settingsVm.dispose();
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

        // Reorder via accessible Move down button on Today -> preserves icon/color.
        await tester.tap(find.byIcon(Icons.swap_vert));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_downward).first);
        await tester.pumpAndSettle();

        final List<HabitIconBadge> reorderedBadges = tester
            .widgetList<HabitIconBadge>(find.byType(HabitIconBadge))
            .toList();
        check(reorderedBadges[0].icon).equals(HabitIcon.diet);
        check(reorderedBadges[0].color).equals(HabitColor.olive);
        check(reorderedBadges[1].icon).equals(HabitIcon.walk);
        check(reorderedBadges[1].color).equals(HabitColor.ocean);

        // Archive & Restore via ArchivedHabitsScreen -> muted while archived, colored when restored.
        await repository.archiveHabit(dietHabit.id);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ArchivedHabitsScreen(
              viewModel: settingsVm,
              onBack: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final HabitIconBadge mutedBadge = tester.widget<HabitIconBadge>(
          find.byType(HabitIconBadge),
        );
        check(mutedBadge.icon).equals(HabitIcon.diet);
        check(mutedBadge.color).equals(HabitColor.olive);
        check(mutedBadge.muted).isTrue;

        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();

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

        final List<HabitIconBadge> restoredBadges = tester
            .widgetList<HabitIconBadge>(find.byType(HabitIconBadge))
            .toList();
        final HabitIconBadge restoredDiet = restoredBadges.firstWhere(
          (HabitIconBadge b) => b.icon == HabitIcon.diet,
        );
        check(restoredDiet.color).equals(HabitColor.olive);
        check(restoredDiet.muted).isFalse;

        // Disabled pickers expose enabled: false semantics and ignore taps.
        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: <Widget>[
                      HabitIconPicker(
                        selectedIcon: HabitIcon.diet,
                        activeColor: HabitColor.olive,
                        onSelected: null,
                      ),
                      HabitColorPicker(
                        selectedColor: HabitColor.olive,
                        onSelected: null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final SemanticsNode disabledIconNode = tester.getSemantics(
            find.bySemanticsLabel('Walk icon'),
          );
          check(
            disabledIconNode.getSemanticsData().hasAction(SemanticsAction.tap),
          ).isFalse;
          final SemanticsNode disabledColorNode = tester.getSemantics(
            find.bySemanticsLabel('Ocean color'),
          );
          check(
            disabledColorNode.getSemanticsData().hasAction(SemanticsAction.tap),
          ).isFalse;
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      '320px compact width at 200% text scaling reflows cleanly with zero '
      'overflows across Today, History, Settings, Archived Habits, '
      'Habit Detail, and Habit Form',
      (WidgetTester tester) async {
        const List<ScreenViewportVariant> narrow200Variants =
            <ScreenViewportVariant>[
              ScreenViewportVariant(
                name: 'narrow-320x568-200pct-light',
                logicalSize: Size(320, 568),
                textScaleFactor: 2.0,
                platform: TargetPlatform.iOS,
                themeMode: ThemeMode.light,
              ),
              ScreenViewportVariant(
                name: 'narrow-320x568-200pct-dark',
                logicalSize: Size(320, 568),
                textScaleFactor: 2.0,
                platform: TargetPlatform.android,
                themeMode: ThemeMode.dark,
              ),
            ];

        final Habit activeHabit = _buildHabit(
          id: 'h_narrow',
          title: 'Very long daily morning habit name for narrow scaling test',
          icon: HabitIcon.mindfulness,
          color: HabitColor.terracotta,
          sortOrder: 0,
        );
        final Habit archivedHabit = _buildHabit(
          id: 'h_narrow_archived',
          title:
              'Very long archived evening habit name for narrow scaling test',
          icon: HabitIcon.reading,
          color: HabitColor.ocean,
          sortOrder: 1,
          archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[activeHabit, archivedHabit],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 15): <String>{
              'h_narrow',
            },
          },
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
        final SettingsViewModel settingsVm = SettingsViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: activeHabit.id,
          habitRepository: repository,
          reminderService: reminders,
          clock: _fixedMonday,
        );
        final HabitFormViewModel formVm = HabitFormViewModel(
          habitRepository: repository,
          reminderService: reminders,
          habitId: activeHabit.id,
        );
        addTearDown(() {
          todayVm.dispose();
          historyVm.dispose();
          settingsVm.dispose();
          detailVm.dispose();
          formVm.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => MaterialApp(
            themeMode: mode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: TodayScreen(
              viewModel: todayVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
          ),
          variants: narrow200Variants,
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            await tester.scrollUntilVisible(
              find.byType(HabitIconBadge),
              150,
              scrollable: find.byType(Scrollable).first,
            );
            final HabitIconBadge badge = tester.widget<HabitIconBadge>(
              find.byType(HabitIconBadge),
            );
            check(badge.size).equals(HabitIconBadgeSize.small);
          },
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => MaterialApp(
            themeMode: mode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: SettingsScreen(
              viewModel: settingsVm,
              onOpenArchivedHabits: () {},
            ),
          ),
          variants: narrow200Variants,
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => MaterialApp(
            themeMode: mode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: ArchivedHabitsScreen(
              viewModel: settingsVm,
              onBack: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
          variants: narrow200Variants,
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            await tester.scrollUntilVisible(
              find.byType(HabitIconBadge),
              150,
              scrollable: find.byType(Scrollable).first,
            );
            final HabitIconBadge badge = tester.widget<HabitIconBadge>(
              find.byType(HabitIconBadge),
            );
            check(badge.size).equals(HabitIconBadgeSize.small);
          },
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => MaterialApp(
            themeMode: mode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: HistoryScreen(
              viewModel: historyVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
          variants: narrow200Variants,
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => MaterialApp(
            themeMode: mode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: HabitDetailScreen(
              viewModel: detailVm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
          ),
          variants: narrow200Variants,
        );

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => MaterialApp(
            themeMode: mode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: HabitFormScreen(
              viewModel: formVm,
              onClose: () {},
              onBackToToday: () {},
            ),
          ),
          variants: narrow200Variants,
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.byType(HabitIconPicker).evaluate()).isNotEmpty;
            check(find.byType(HabitColorPicker).evaluate()).isNotEmpty;
          },
        );
      },
    );

    testWidgets(
      'TodayScreen hides drag handles, hides habit notes, shows streak pill '
      'only when streak > 6 days, and HabitSevenDayStripCard aligns all 7 cell '
      'heights across check, dash, dot, and ring glyphs',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit sevenDayHabit = _buildHabit(
          id: 'h_7d',
          title: 'Seven day streak habit',
          icon: HabitIcon.diet,
          color: HabitColor.olive,
          sortOrder: 0,
        );
        final Habit sixDayHabit = _buildHabit(
          id: 'h_6d',
          title: 'Six day streak habit',
          icon: HabitIcon.medication,
          color: HabitColor.rose,
          sortOrder: 1,
        );
        // Monday 2026-06-15: 7 consecutive days (Jun 9..15) for h_7d,
        // 6 consecutive days (Jun 10..15) for h_6d (missed Jun 9).
        final Map<LocalDate, Set<String>> completions =
            <LocalDate, Set<String>>{
              const LocalDate(year: 2026, month: 6, day: 9): <String>{'h_7d'},
              const LocalDate(year: 2026, month: 6, day: 10): <String>{
                'h_7d',
                'h_6d',
              },
              const LocalDate(year: 2026, month: 6, day: 11): <String>{
                'h_7d',
                'h_6d',
              },
              const LocalDate(year: 2026, month: 6, day: 12): <String>{
                'h_7d',
                'h_6d',
              },
              const LocalDate(year: 2026, month: 6, day: 13): <String>{
                'h_7d',
                'h_6d',
              },
              const LocalDate(year: 2026, month: 6, day: 14): <String>{
                'h_7d',
                'h_6d',
              },
              const LocalDate(year: 2026, month: 6, day: 15): <String>{
                'h_7d',
                'h_6d',
              },
            };
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[sevenDayHabit, sixDayHabit],
          initialCompletions: completions,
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

        // Zero drag handles on Today; AppBar reorder button remains available.
        check(find.byIcon(Icons.drag_handle).evaluate()).isEmpty;
        check(find.byTooltip('Reorder habits').evaluate()).isNotEmpty;
        // Notes are omitted on Today cards.
        check(find.text('Short cue').evaluate()).isEmpty;
        // Streak chip renders only for > 6 days (7d shown, 6d hidden).
        check(find.text('7d streak').evaluate()).isNotEmpty;
        check(find.text('6d streak').evaluate()).isEmpty;
        // Check-in toggle sits on the trailing (right) side, visually
        // separated from the leading (left) HabitIconBadge.
        final Offset firstBadgeCenter = tester.getCenter(
          find.byType(HabitIconBadge).first,
        );
        final Offset firstToggleCenter = tester.getCenter(
          find.byType(HabitCheckInToggle).first,
        );
        check(firstToggleCenter.dx).isGreaterThan(firstBadgeCenter.dx);
        // 7-day progress dots appear on their own line below the habit title
        // and above the streak/reminder chips.
        final double titleBottom = tester
            .getBottomLeft(find.text('Seven day streak habit'))
            .dy;
        final double dotsTop = tester
            .getTopLeft(find.byType(HabitMiniSevenDayDots).first)
            .dy;
        final double dotsBottom = tester
            .getBottomLeft(find.byType(HabitMiniSevenDayDots).first)
            .dy;
        final double streakChipTop = tester
            .getTopLeft(find.text('7d streak'))
            .dy;
        check(dotsTop).isGreaterOrEqual(titleBottom);
        check(streakChipTop).isGreaterThan(dotsBottom);

        // Single-habit and aggregate 7-day strips with mixed glyphs (check,
        // dash, dot, ring) must give all 7 rounded tiles identical height.
        final Map<LocalDate, Set<String>> mixedSingle =
            <LocalDate, Set<String>>{
              const LocalDate(year: 2026, month: 6, day: 9): <String>{'h_6d'},
              const LocalDate(year: 2026, month: 6, day: 10): <String>{'h_6d'},
              const LocalDate(year: 2026, month: 6, day: 12): <String>{'h_6d'},
            };
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  HabitSevenDayStripCard(
                    today: const LocalDate(year: 2026, month: 6, day: 15),
                    habit: sixDayHabit,
                    completionsByDate: mixedSingle,
                  ),
                  HabitSevenDayStripCard(
                    today: const LocalDate(year: 2026, month: 6, day: 15),
                    allActiveHabits: <Habit>[sevenDayHabit, sixDayHabit],
                    completionsByDate: completions,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final List<Element> stripCards = find
            .byType(HabitSevenDayStripCard)
            .evaluate()
            .toList();
        check(stripCards.length).equals(2);
        for (int stripIdx = 0; stripIdx < stripCards.length; stripIdx++) {
          final List<double> dayTileHeights = find
              .descendant(
                of: find.byType(HabitSevenDayStripCard).at(stripIdx),
                matching: find.byType(DecoratedBox),
              )
              .evaluate()
              .where(
                (Element e) =>
                    e.widget is DecoratedBox &&
                    (e.widget as DecoratedBox).decoration is BoxDecoration &&
                    ((e.widget as DecoratedBox).decoration as BoxDecoration)
                            .borderRadius !=
                        null,
              )
              .map((Element e) => e.renderObject!.paintBounds.size.height)
              .where((double h) => h >= 50 && h <= 120)
              .toList();
          check(dayTileHeights.length).equals(7);
          for (final double h in dayTileHeights) {
            check(h).equals(dayTileHeights.first);
          }
        }
      },
    );
  });
}
