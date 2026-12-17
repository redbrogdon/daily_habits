import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/ui/habit_detail/widgets/habit_form_screen.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/screen_matrix_harness.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);

Widget _wrap(Widget child, ThemeMode mode) => MaterialApp(
  themeMode: mode,
  theme: AppTheme.light(),
  darkTheme: AppTheme.dark(),
  home: child,
);

void main() {
  group('HabitFormScreen — Smart Reminder Nudges & Exact-Alarm UX', () {
    testWidgets(
      'shows exact-alarm warning card only when granted + exactAlarm denied, '
      'calls requestExactAlarmPermission, supports Dismiss, auto-clears on '
      'resume, and passes 320px + 200% text matrix in Light & Dark',
      (WidgetTester tester) async {
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            );
        final HabitFormViewModel vm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await vm.setReminderEnabled(enabled: true);

        // Verify zero overflow across extreme 320x568 + 200% text Light & Dark.
        await pumpScreenMatrix(
          tester,
          (ThemeMode mode) => _wrap(
            HabitFormScreen(
              viewModel: vm,
              onClose: () {},
              onBackToToday: () {},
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
            check(find.text('Allow exact alarms').evaluate()).isNotEmpty;
            check(find.text('Dismiss').evaluate()).isNotEmpty;
            check(
              find
                  .text(
                    'Reminders will still fire, but Android may delay '
                    '5-minute nudges and 30-minute snoozes unless exact '
                    'alarms are allowed.',
                  )
                  .evaluate(),
            ).isNotEmpty;
          },
        );

        // Tap 'Allow exact alarms' -> calls requestExactAlarmPermission.
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          _wrap(
            HabitFormScreen(
              viewModel: vm,
              onClose: () {},
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Allow exact alarms'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final SemanticsHandle semanticsHandle = tester.ensureSemantics();
        try {
          final SemanticsNode allowNode = tester.getSemantics(
            find.widgetWithText(OutlinedButton, 'Allow exact alarms'),
          );
          check(allowNode.getSemanticsData().hasAction(SemanticsAction.tap))
              .isTrue;
          final SemanticsNode dismissNode = tester.getSemantics(
            find.widgetWithText(TextButton, 'Dismiss'),
          );
          check(dismissNode.getSemanticsData().hasAction(SemanticsAction.tap))
              .isTrue;
        } finally {
          semanticsHandle.dispose();
        }
        await tester.tap(find.text('Allow exact alarms'));
        await tester.pumpAndSettle();
        check(reminders.exactAlarmRequestCount).equals(1);

        // Tap 'Dismiss' -> switches to flexible-timing muted helper copy.
        await tester.tap(find.text('Dismiss'));
        await tester.pumpAndSettle();
        check(find.text('Allow exact alarms').evaluate()).isEmpty;
        check(
          find
              .text(
                'Using flexible timing — 5-minute nudges and snoozes may be '
                'delayed by Android.',
              )
              .evaluate(),
        ).isNotEmpty;

        // Grant exact alarms in OS Settings and resume -> auto-upgrades & shows exact copy!
        reminders.exactAlarmStatus = ExactAlarmPermissionStatus.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        check(reminders.reconcileCallCount).equals(1);
        check(
          find
              .text(
                'Vibrates and nudges every 5 minutes until done, skipped, '
                'snoozed, or midnight.',
              )
              .evaluate(),
        ).isNotEmpty;
      },
    );

    testWidgets(
      'never stacks exact-alarm card over standard notification-denied banner '
      'and renders locked iOS & notDetermined helper copy',
      (WidgetTester tester) async {
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayClock,
        );
        addTearDown(repo.dispose);

        // 1. Denied notifications + denied exact alarms -> ONLY notification-denied banner.
        final HabitFormViewModel deniedVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.denied,
            exactAlarmStatus: ExactAlarmPermissionStatus.denied,
          ),
          clock: _mondayClock,
        );
        addTearDown(deniedVm.dispose);
        await deniedVm.setReminderEnabled(enabled: true);

        await tester.pumpWidget(
          _wrap(
            HabitFormScreen(
              viewModel: deniedVm,
              onClose: () {},
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Check again').evaluate()).isNotEmpty;
        check(find.text('Allow exact alarms').evaluate()).isEmpty;

        // Dismiss notification-denied banner -> shows 5-minute nudge muted copy.
        deniedVm.dismissPermissionBanner();
        await tester.pumpAndSettle();
        check(
          find
              .text(
                'Notifications are turned off in Settings. Turn them on to '
                'receive 5-minute nudges.',
              )
              .evaluate(),
        ).isNotEmpty;

        // 2. iOS (granted + notApplicable) -> shows 64-slot note.
        final HabitFormViewModel iosVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
            exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
          ),
          clock: _mondayClock,
        );
        addTearDown(iosVm.dispose);
        await iosVm.setReminderEnabled(enabled: true);

        await tester.pumpWidget(
          _wrap(
            HabitFormScreen(
              viewModel: iosVm,
              onClose: () {},
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(
          find
              .text(
                'Alerts and nudges every 5 minutes until done, skipped, '
                'snoozed, or midnight. iOS may limit follow-up nudges when '
                'many reminders are active.',
              )
              .evaluate(),
        ).isNotEmpty;
        check(find.text('Allow exact alarms').evaluate()).isEmpty;

        // 3. notDetermined -> shows calm 5-minute nudge helper copy.
        final HabitFormViewModel pendingPermVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.notDetermined,
            permissionAfterRequest: NotificationPermissionStatus.notDetermined,
            exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
          ),
          clock: _mondayClock,
        );
        addTearDown(pendingPermVm.dispose);
        await pendingPermVm.setReminderEnabled(enabled: true);

        await tester.pumpWidget(
          _wrap(
            HabitFormScreen(
              viewModel: pendingPermVm,
              onClose: () {},
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();
        check(
          find
              .text(
                'Nudges every 5 minutes until done, skipped, snoozed, or '
                'midnight.',
              )
              .evaluate(),
        ).isNotEmpty;
        check(find.text('Allow exact alarms').evaluate()).isEmpty;
      },
    );

    testWidgets(
      'omits _ReminderSectionCard completely when unsupported and preserves '
      'pre-existing habit.reminder untouched on Edit save',
      (WidgetTester tester) async {
        final Habit existing = Habit(
          id: 'hab_web_edit',
          title: 'Take meds',
          note: '',
          schedule: const HabitSchedule.daily(),
          reminder: const HabitReminder(hour: 8, minute: 30),
          sortOrder: 0,
          isArchived: false,
          createdAt: DateTime.utc(2026, 6, 1, 8, 0),
          updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
          archivedAt: null,
        );
        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[existing],
          clock: _mondayClock,
        );
        final HabitFormViewModel editVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.unsupported,
          ),
          habitId: existing.id,
          clock: _mondayClock,
        );
        addTearDown(() {
          editVm.dispose();
          repo.dispose();
        });

        await tester.pumpWidget(
          _wrap(
            HabitFormScreen(
              viewModel: editVm,
              onClose: () {},
              onBackToToday: () {},
            ),
            ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Entire Reminder section is omitted on unsupported platforms.
        check(find.text('Daily reminder').evaluate()).isEmpty;
        check(find.byType(Switch).evaluate()).isEmpty;

        // Editing title and saving preserves the pre-existing 8:30 AM reminder!
        editVm.setTitle('Take daily meds');
        await editVm.submit();
        final Habit saved = repo.snapshot.value.habitById(existing.id)!;
        check(saved.title).equals('Take daily meds');
        check(saved.reminder).equals(const HabitReminder(hour: 8, minute: 30));
      },
    );

    test(
      'HabitFormViewModel arms EoD on creating a reminder == null habit and '
      'cancels/re-arms EoD when editing schedule weekdays off/on today',
      () async {
        final FakeHabitRepository repo = FakeHabitRepository(
          initialSettings: const HabitSettings(
            endOfDayReminder: HabitReminder(hour: 20, minute: 0),
          ),
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(clock: _mondayClock);

        // 1. Creating a daily habit with reminder == null arms EoD.
        final HabitFormViewModel createVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          createVm.dispose();
          repo.dispose();
        });

        createVm.setTitle('Evening stretch');
        final Result<HabitFormSaveOutcome> createResult = await createVm
            .submit();
        final Habit created =
            (createResult as Ok<HabitFormSaveOutcome>).value.habit;
        check(created.reminder).isNull;
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isTrue;

        // 2. Editing schedule to Tue-Fri (excluding Monday) cancels EoD.
        final HabitFormViewModel editVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: reminders,
          habitId: created.id,
          clock: _mondayClock,
        );
        addTearDown(editVm.dispose);

        editVm.setFrequency(HabitFrequency.specificWeekdays);
        editVm.toggleWeekday(DateTime.monday);
        final Result<HabitFormSaveOutcome> offScheduleResult = await editVm
            .submit();
        check(offScheduleResult).isA<Ok<HabitFormSaveOutcome>>();
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isFalse;

        // 3. Editing schedule back to include Monday re-arms EoD.
        editVm.toggleWeekday(DateTime.monday);
        final Result<HabitFormSaveOutcome> onScheduleResult = await editVm
            .submit();
        check(onScheduleResult).isA<Ok<HabitFormSaveOutcome>>();
        check(reminders.scheduledTriggers.containsKey(kEndOfDayNotificationId))
            .isTrue;
      },
    );
  });
}
