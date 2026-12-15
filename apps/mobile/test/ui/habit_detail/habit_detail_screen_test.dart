import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_detail_screen.dart';
import 'package:daily_habits/ui/manage/view_models/manage_view_model.dart';
import 'package:daily_habits/ui/manage/widgets/manage_screen.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:daily_habits/ui/today/widgets/today_screen.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/screen_matrix_harness.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);

Habit _sampleHabit({
  String id = 'h1',
  String title = 'Take morning meds',
  HabitReminder? reminder = const HabitReminder(hour: 8, minute: 0),
  DateTime? archivedAt,
}) => Habit(
  id: id,
  title: title,
  note: 'With water',
  schedule: const HabitSchedule.daily(),
  reminder: reminder,
  sortOrder: 0,
  isArchived: archivedAt != null,
  createdAt: DateTime.utc(2026, 6, 1, 8, 0),
  updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
  archivedAt: archivedAt,
);

Widget _wrap(Widget child, ThemeMode mode) => MaterialApp(
  themeMode: mode,
  theme: AppTheme.light(),
  darkTheme: AppTheme.dark(),
  home: child,
);

void main() {
  group('HabitDetailScreen & Unsupported Platform Reminder Hiding', () {
    testWidgets(
      'renders Flexible timing badge + inline Allow exact alarms CTA when '
      'active + granted + exactAlarm denied, auto-clears on resume, and omits '
      'when archived or exactAlarm granted',
      (WidgetTester tester) async {
        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[_sampleHabit()],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            );
        final HabitDetailViewModel vm = HabitDetailViewModel(
          habitId: 'h1',
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _wrap(
            HabitDetailScreen(
              viewModel: vm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
            mode,
          ),
          variants: const <ScreenViewportVariant>[
            ScreenViewportVariant(
              name: 'compact-320-200pct-light',
              logicalSize: Size(320, 568),
              textScaleFactor: 2.0,
              platform: TargetPlatform.android,
            ),
            ScreenViewportVariant(
              name: 'compact-320-200pct-dark',
              logicalSize: Size(320, 568),
              textScaleFactor: 2.0,
              platform: TargetPlatform.android,
              themeMode: ThemeMode.dark,
            ),
          ],
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.text('Flexible timing').evaluate()).isNotEmpty;
            check(find.text('Allow exact alarms').evaluate()).isNotEmpty;
            check(
              find
                  .text(
                    'Allow exact alarms for on-time 5-minute nudges and '
                    '30-minute snoozes.',
                  )
                  .evaluate(),
            ).isNotEmpty;
          },
        );

        // Tap Allow exact alarms -> invokes service.
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          _wrap(
            HabitDetailScreen(
              viewModel: vm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        final SemanticsHandle semanticsHandle = tester.ensureSemantics();
        try {
          final SemanticsNode allowNode = tester.getSemantics(
            find.widgetWithText(OutlinedButton, 'Allow exact alarms'),
          );
          check(allowNode.getSemanticsData().hasAction(SemanticsAction.tap))
              .isTrue;
        } finally {
          semanticsHandle.dispose();
        }
        await tester.tap(find.text('Allow exact alarms'));
        await tester.pumpAndSettle();
        check(reminders.exactAlarmRequestCount).equals(1);

        // Grant exact alarms & resume -> badge & inline CTA disappear immediately!
        reminders.exactAlarmStatus = ExactAlarmPermissionStatus.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        check(find.text('Flexible timing').evaluate()).isEmpty;
        check(find.text('Allow exact alarms').evaluate()).isEmpty;

        // Archived habit omits exact-alarm CTA even when exact alarms are denied.
        reminders.exactAlarmStatus = ExactAlarmPermissionStatus.denied;
        await vm.archiveHabit();
        await vm.loadPermissionStatus();
        await tester.pumpAndSettle();
        check(find.text('Flexible timing').evaluate()).isEmpty;
        check(find.text('Allow exact alarms').evaluate()).isEmpty;
      },
    );

    testWidgets(
      'prioritizes Off in Settings over exact-alarm warning when notifications '
      'are denied and formats specificWeekdays Flexible timing row accurately',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final Habit weekdayHabit = Habit(
          id: 'h_mwf',
          title: 'Strength training',
          note: '',
          schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
          reminder: const HabitReminder(hour: 8, minute: 0),
          sortOrder: 0,
          isArchived: false,
          createdAt: DateTime.utc(2026, 6, 1, 8, 0),
          updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
          archivedAt: null,
        );
        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[weekdayHabit],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.denied,
              exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            );
        final HabitDetailViewModel vm = HabitDetailViewModel(
          habitId: 'h_mwf',
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        // 1. Notifications denied + exact alarms denied -> Off in Settings only.
        await tester.pumpWidget(
          _wrap(
            HabitDetailScreen(
              viewModel: vm,
              onBack: () {},
              onBackToToday: () {},
              onEdit: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Off in Settings').evaluate()).isNotEmpty;
        check(find.text('Flexible timing').evaluate()).isEmpty;
        check(find.text('Allow exact alarms').evaluate()).isEmpty;

        // 2. Grant notifications while exact alarms remain denied -> specificWeekdays Flexible timing.
        reminders.permissionStatus = NotificationPermissionStatus.granted;
        await vm.loadPermissionStatus();
        await tester.pumpAndSettle();
        check(
          find.textContaining('on scheduled days · Flexible timing').evaluate(),
        ).isNotEmpty;
        check(find.text('Flexible timing').evaluate()).isNotEmpty;
        check(find.text('Allow exact alarms').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'hides ALL reminder UI across HabitDetailScreen, TodayScreen, and '
      'ManageScreen when NotificationPermissionStatus.unsupported (Web/macOS) '
      'and renders zero Snooze UI on Today',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h1',
              title: 'Morning meds',
              reminder: const HabitReminder(hour: 8, minute: 0),
            ),
          ],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService unsupported =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.unsupported,
            );
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: 'h1',
          habitRepository: repo,
          reminderService: unsupported,
          clock: _mondayClock,
        );
        final TodayViewModel todayVm = TodayViewModel(
          habitRepository: repo,
          reminderService: unsupported,
          clock: _mondayClock,
        );
        final ManageViewModel manageVm = ManageViewModel(
          habitRepository: repo,
          reminderService: unsupported,
          clock: _mondayClock,
        );
        addTearDown(() {
          detailVm.dispose();
          todayVm.dispose();
          manageVm.dispose();
          repo.dispose();
        });

        // 1. HabitDetailScreen omits Reminder row completely.
        await tester.pumpWidget(
          _wrap(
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
        check(find.text('Schedule').evaluate()).isNotEmpty;
        check(find.text('Started').evaluate()).isNotEmpty;
        check(find.text('Reminder').evaluate()).isEmpty;
        check(find.byIcon(Icons.notifications_none).evaluate()).isEmpty;

        // 2. TodayScreen hides _ReminderPill and has zero Snooze UI.
        await tester.pumpWidget(
          _wrap(
            TodayScreen(
              viewModel: todayVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Morning meds').evaluate()).isNotEmpty;
        check(find.byIcon(Icons.notifications_none).evaluate()).isEmpty;
        check(find.textContaining('8:00').evaluate()).isEmpty;
        check(find.textContaining('Snooze').evaluate()).isEmpty;

        // 3. ManageScreen hides reminder time suffix on unsupported platforms.
        await tester.pumpWidget(
          _wrap(
            ManageScreen(
              viewModel: manageVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onEditHabit: (_) {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Morning meds').evaluate()).isNotEmpty;
        check(find.text('Every day').evaluate()).isNotEmpty;
        check(find.textContaining('8:00').evaluate()).isEmpty;
      },
    );
  });
}
