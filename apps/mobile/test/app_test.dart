import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DateTime _mondayMorning() => DateTime(2026, 6, 15, 9, 0);
const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);
const LocalDate _sunday = LocalDate(year: 2026, month: 6, day: 14);

void main() {
  group('DailyHabitsApp — Pending Native Actions & Exact-Alarm Resume', () {
    testWidgets(
      'drains durable pending native actions (Done & Skipped across today and '
      'past days) BEFORE reconcileAll on startup and acknowledges processed IDs',
      (WidgetTester tester) async {
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _mondayMorning,
        );
        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: storage,
          clock: _mondayMorning,
        );
        late final Habit habitDoneToday;
        late final Habit habitDoneYesterday;
        late final Habit habitSkippedToday;
        late final Habit habitSkippedYesterday;
        try {
          await seedRepo.load();
          habitDoneToday = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Morning meds',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          ) as Ok<Habit>).value;
          habitDoneYesterday = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Evening stretch',
              reminder: HabitReminder(hour: 21, minute: 0),
            ),
          ) as Ok<Habit>).value;
          habitSkippedToday = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Morning run',
              reminder: HabitReminder(hour: 7, minute: 0),
            ),
          ) as Ok<Habit>).value;
          habitSkippedYesterday = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Read book',
              reminder: HabitReminder(hour: 20, minute: 0),
            ),
          ) as Ok<Habit>).value;
          // Pre-complete habitSkippedYesterday on Sunday so past-day skip clears it.
          await seedRepo.setCompletion(
            habitId: habitSkippedYesterday.id,
            date: _sunday,
            isCompleted: true,
          );
        } finally {
          seedRepo.dispose();
        }

        final LocalHabitRepository appRepo = LocalHabitRepository(
          storage: storage,
          clock: _mondayMorning,
        );
        addTearDown(appRepo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              initialPendingNativeActions: <PendingNativeReminderAction>[
                PendingNativeReminderAction(
                  id: 'act_done_today',
                  habitId: habitDoneToday.id,
                  actionId: kNotificationActionMarkDone,
                  date: _monday,
                  recordedAtEpochMs: 1781514000000,
                ),
                PendingNativeReminderAction(
                  id: 'act_done_yesterday',
                  habitId: habitDoneYesterday.id,
                  actionId: kNotificationActionMarkDone,
                  date: _sunday,
                  recordedAtEpochMs: 1781470800000,
                ),
                PendingNativeReminderAction(
                  id: 'act_skip_today',
                  habitId: habitSkippedToday.id,
                  actionId: kNotificationActionSkipToday,
                  date: _monday,
                  recordedAtEpochMs: 1781510400000,
                ),
                PendingNativeReminderAction(
                  id: 'act_skip_yesterday',
                  habitId: habitSkippedYesterday.id,
                  actionId: kNotificationActionSkipToday,
                  date: _sunday,
                  recordedAtEpochMs: 1781470900000,
                ),
              ],
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: appRepo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Repository reflects all 4 replayed actions accurately.
        check(appRepo.snapshot.value.statusOn(habitDoneToday.id, _monday))
            .equals(HabitTodayStatus.completed);
        check(appRepo.snapshot.value.statusOn(habitDoneYesterday.id, _sunday))
            .equals(HabitTodayStatus.completed);
        check(appRepo.snapshot.value.statusOn(habitSkippedToday.id, _monday))
            .equals(HabitTodayStatus.skipped);
        check(
          appRepo.snapshot.value.isCompleted(habitSkippedYesterday.id, _sunday),
        ).isFalse;

        // Drain ran BEFORE reconcileAll so resolvedTodayHabitIds included both today actions!
        check(reminderService.reconcileCallCount).equals(1);
        check(reminderService.reconcileResolvedSets.first)
            .deepEquals(<String>{habitDoneToday.id, habitSkippedToday.id});

        // All 4 pending actions were acknowledged & cleared.
        check(reminderService.acknowledgedNativeActionIds).deepEquals(<String>[
          'act_done_today',
          'act_done_yesterday',
          'act_skip_today',
          'act_skip_yesterday',
        ]);
        check(reminderService.pendingNativeActions).isEmpty;
      },
    );

    testWidgets(
      'handles live onPendingNativeActions callback without skeleton flicker '
      'and forwards foreground Snooze action',
      (WidgetTester tester) async {
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _mondayMorning,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: _mondayMorning,
        );
        addTearDown(repo.dispose);
        await repo.load();
        final Habit meds = (await repo.createHabit(
          const HabitDraft(
            title: 'Take vitamins',
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        final List<StorageHealthState> observedHealth = <StorageHealthState>[];
        void spyHealth() => observedHealth.add(repo.snapshot.value.health);
        repo.snapshot.addListener(spyHealth);
        addTearDown(() => repo.snapshot.removeListener(spyHealth));

        check(find.text('0 of 1 done').evaluate()).isNotEmpty;

        // Foreground Snooze action invokes snoozeHabit without modifying Today UI.
        reminderService.simulateNotificationAction(
          habitId: meds.id,
          actionId: kNotificationActionSnooze,
        );
        await tester.pumpAndSettle();
        check(reminderService.snoozedHabitIds).deepEquals(<String>[meds.id]);
        check(find.text('0 of 1 done').evaluate()).isNotEmpty;

        // Live native Done action arrives while app is foregrounded.
        reminderService.enqueuePendingNativeAction(
          PendingNativeReminderAction(
            id: 'act_live_1',
            habitId: meds.id,
            actionId: kNotificationActionMarkDone,
            date: _monday,
            recordedAtEpochMs: 1781515000000,
          ),
          notifyLive: true,
        );
        await tester.pumpAndSettle();

        check(repo.snapshot.value.isCompleted(meds.id, _monday)).isTrue;
        check(find.text('1 of 1 done').evaluate()).isNotEmpty;
        check(reminderService.acknowledgedNativeActionIds)
            .contains('act_live_1');
        check(
          observedHealth.any(
            (StorageHealthState h) => h is StorageHealthLoading,
          ),
        ).isFalse;
      },
    );

    testWidgets(
      'defers pending native actions without acknowledging when storage is '
      'StorageHealthCorrupted',
      (WidgetTester tester) async {
        final FakeHabitRepository corruptedRepo = FakeHabitRepository(
          clock: _mondayMorning,
          initialHealth: const StorageHealthCorrupted(
            corruptedKeys: <String>[kHabitsStorageKey],
          ),
        );
        addTearDown(corruptedRepo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              initialPendingNativeActions: const <PendingNativeReminderAction>[
                PendingNativeReminderAction(
                  id: 'act_deferred_1',
                  habitId: 'hab_1',
                  actionId: kNotificationActionMarkDone,
                  date: _monday,
                  recordedAtEpochMs: 1781515000000,
                ),
              ],
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(clock: _mondayMorning),
            habitRepository: corruptedRepo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(reminderService.acknowledgedNativeActionIds).isEmpty;
        check(reminderService.pendingNativeActions.length).equals(1);
        check(corruptedRepo.snapshot.value.health)
            .isA<StorageHealthCorrupted>();
      },
    );

    testWidgets(
      'reconciles reminders automatically when exactAlarmStatus transitions '
      'denied -> granted on AppLifecycleState.resumed',
      (WidgetTester tester) async {
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayMorning,
          initialHabits: <Habit>[
            Habit(
              id: 'hab_exact',
              title: 'Take meds',
              note: '',
              schedule: const HabitSchedule.daily(),
              reminder: const HabitReminder(hour: 8, minute: 0),
              sortOrder: 0,
              isArchived: false,
              createdAt: DateTime.utc(2026, 6, 1, 8, 0),
              updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
              archivedAt: null,
            ),
          ],
        );
        addTearDown(repo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              exactAlarmStatus: ExactAlarmPermissionStatus.denied,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(clock: _mondayMorning),
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        final int initialReconciles = reminderService.reconcileCallCount;
        check(initialReconciles).equals(1);

        // User grants exact alarms in Android Settings and resumes app.
        reminderService.exactAlarmStatus = ExactAlarmPermissionStatus.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(initialReconciles + 1);
      },
    );

    testWidgets(
      'reconciles reminders on local midnight rollover during resume and '
      'defers ack on transient storageWriteFailed',
      (WidgetTester tester) async {
        DateTime currentNow = DateTime(2026, 6, 15, 22, 0);
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => currentNow,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: () => currentNow,
        );
        addTearDown(repo.dispose);
        await repo.load();
        final Habit meds = (await repo.createHabit(
          const HabitDraft(
            title: 'Take evening meds',
            reminder: HabitReminder(hour: 21, minute: 0),
          ),
        ) as Ok<Habit>).value;
        await repo.setCompletion(
          habitId: meds.id,
          date: _monday,
          isCompleted: true,
        );

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: () => currentNow,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(1);
        check(reminderService.reconcileResolvedSets.last)
            .deepEquals(<String>{meds.id});

        // Advance clock past local midnight into Tuesday and resume -> must reconcile with empty resolved set!
        currentNow = DateTime(2026, 6, 16, 7, 30);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(2);
        check(reminderService.reconcileResolvedSets.last).isEmpty;

        // Transient write failure leaves pending native action unacknowledged for retry.
        storage.shouldFailWrites = true;
        reminderService.enqueuePendingNativeAction(
          PendingNativeReminderAction(
            id: 'act_transient_fail',
            habitId: meds.id,
            actionId: kNotificationActionMarkDone,
            date: const LocalDate(year: 2026, month: 6, day: 16),
            recordedAtEpochMs: 1781600000000,
          ),
          notifyLive: true,
        );
        await tester.pumpAndSettle();

        check(reminderService.acknowledgedNativeActionIds).isEmpty;
        check(reminderService.pendingNativeActions.length).equals(1);

        // Once storage writes recover, resuming replays and acknowledges idempotently!
        storage.shouldFailWrites = false;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.acknowledgedNativeActionIds)
            .deepEquals(<String>['act_transient_fail']);
        check(reminderService.pendingNativeActions).isEmpty;
        check(
          repo.snapshot.value.isCompleted(
            meds.id,
            const LocalDate(year: 2026, month: 6, day: 16),
          ),
        ).isTrue;
      },
    );

    testWidgets(
      'foreground Mark done and Skipped notification actions immediately sync '
      'reminder as resolved today',
      (WidgetTester tester) async {
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _mondayMorning,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: _mondayMorning,
        );
        addTearDown(repo.dispose);
        await repo.load();
        final Habit habitA = (await repo.createHabit(
          const HabitDraft(
            title: 'Habit A',
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;
        final Habit habitB = (await repo.createHabit(
          const HabitDraft(
            title: 'Habit B',
            reminder: HabitReminder(hour: 8, minute: 30),
          ),
        ) as Ok<Habit>).value;

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        reminderService.simulateNotificationAction(
          habitId: habitA.id,
          actionId: kNotificationActionMarkDone,
        );
        reminderService.simulateNotificationAction(
          habitId: habitB.id,
          actionId: kNotificationActionSkipToday,
        );
        await tester.pumpAndSettle();

        check(repo.snapshot.value.statusOn(habitA.id, _monday))
            .equals(HabitTodayStatus.completed);
        check(repo.snapshot.value.statusOn(habitB.id, _monday))
            .equals(HabitTodayStatus.skipped);
        check(
          reminderService.syncCalls.any(
            (FakeReminderSyncCall c) =>
                c.habitId == habitA.id && c.isResolvedToday,
          ),
        ).isTrue;
        check(
          reminderService.syncCalls.any(
            (FakeReminderSyncCall c) =>
                c.habitId == habitB.id && c.isResolvedToday,
          ),
        ).isTrue;
      },
    );
  });

  group('DailyHabitsApp — End-of-Day Reminder Lifecycle & Navigation', () {
    testWidgets(
      'forwards settings.endOfDayReminder to reconcileAll on startup and resume',
      (WidgetTester tester) async {
        DateTime currentNow = DateTime(2026, 6, 15, 9, 0);
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => currentNow,
        );
        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: storage,
          clock: () => currentNow,
        );
        try {
          await seedRepo.load();
          await seedRepo.createHabit(
            const HabitDraft(
              title: 'Morning stretch',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          );
          await seedRepo.updateSettings(
            const HabitSettings(
              endOfDayReminder: HabitReminder(hour: 20, minute: 30),
            ),
          );
        } finally {
          seedRepo.dispose();
        }

        final LocalHabitRepository appRepo = LocalHabitRepository(
          storage: storage,
          clock: () => currentNow,
        );
        addTearDown(appRepo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: appRepo,
            reminderNotificationService: reminderService,
            clock: () => currentNow,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(1);
        check(reminderService.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 30));
        final ScheduledTriggerRecord? initialTrigger =
            reminderService.scheduledTriggers[kEndOfDayNotificationId];
        check(initialTrigger).isNotNull();
        check(initialTrigger!.hour).equals(20);
        check(initialTrigger.minute).equals(30);
        check(initialTrigger.title).equals(kEndOfDayReminderTitle);
        check(initialTrigger.body).equals(kEndOfDayReminderBody);

        // Update end-of-day reminder and advance past local midnight, then resume.
        await appRepo.updateSettings(
          appRepo.snapshot.value.settings.copyWith(
            endOfDayReminder: const HabitReminder(hour: 21, minute: 15),
          ),
        );
        currentNow = DateTime(2026, 6, 16, 7, 30);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(2);
        check(reminderService.endOfDayReminder)
            .equals(const HabitReminder(hour: 21, minute: 15));
        final ScheduledTriggerRecord? resumedTrigger =
            reminderService.scheduledTriggers[kEndOfDayNotificationId];
        check(resumedTrigger).isNotNull();
        check(resumedTrigger!.hour).equals(21);
        check(resumedTrigger.minute).equals(15);

        // Clearing endOfDayReminder and resuming cancels the scheduled slot.
        await appRepo.updateSettings(
          appRepo.snapshot.value.settings.copyWith(endOfDayReminder: null),
        );
        currentNow = DateTime(2026, 6, 17, 7, 30);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(3);
        check(reminderService.endOfDayReminder).isNull;
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isFalse;
      },
    );

    testWidgets(
      'navigates directly to Today when end-of-day reminder is tapped while '
      'viewing Settings or Habit Detail',
      (WidgetTester tester) async {
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayMorning,
          initialHabits: <Habit>[
            Habit(
              id: 'hab_eod_tap',
              title: 'Journal',
              note: '',
              schedule: const HabitSchedule.daily(),
              reminder: const HabitReminder(hour: 9, minute: 0),
              sortOrder: 0,
              isArchived: false,
              createdAt: DateTime.utc(2026, 6, 1, 8, 0),
              updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
              archivedAt: null,
            ),
          ],
          initialSettings: const HabitSettings(
            endOfDayReminder: HabitReminder(hour: 20, minute: 0),
          ),
        );
        addTearDown(repo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        // Start on Settings (/settings).
        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(clock: _mondayMorning),
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
            initialLocation: Routes.settings,
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Appearance').evaluate()).isNotEmpty;
        check(find.text('0 of 1 done').evaluate()).isEmpty;

        // Tapping end-of-day reminder routes directly to Today (Routes.home).
        reminderService.simulateEndOfDayReminderTap();
        await tester.pumpAndSettle();

        check(find.text('0 of 1 done').evaluate()).isNotEmpty;
        check(find.text('Appearance').evaluate()).isEmpty;

        // Open Habit Detail (/habits/:habitId), then tap end-of-day reminder.
        await tester.tap(
          find.bySemanticsLabel(RegExp(r'^View details for Journal')),
        );
        await tester.pumpAndSettle();
        check(find.text('Current streak').evaluate()).isNotEmpty;
        check(find.text('0 of 1 done').evaluate()).isEmpty;

        reminderService.simulateEndOfDayReminderTap();
        await tester.pumpAndSettle();

        check(find.text('0 of 1 done').evaluate()).isNotEmpty;
        check(find.text('Current streak').evaluate()).isEmpty;
      },
    );

    testWidgets(
      'navigates directly to Today on cold start when initialize fires '
      'onEndOfDayReminderTap',
      (WidgetTester tester) async {
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayMorning,
          initialHabits: <Habit>[
            Habit(
              id: 'hab_cold_eod',
              title: 'Drink water',
              note: '',
              schedule: const HabitSchedule.daily(),
              reminder: null,
              sortOrder: 0,
              isArchived: false,
              createdAt: DateTime.utc(2026, 6, 1, 8, 0),
              updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
              archivedAt: null,
            ),
          ],
          initialSettings: const HabitSettings(
            endOfDayReminder: HabitReminder(hour: 20, minute: 0),
          ),
        );
        addTearDown(repo.dispose);

        final _ColdStartEndOfDayReminderService reminderService =
            _ColdStartEndOfDayReminderService(
              FakeReminderNotificationService(
                permissionStatus: NotificationPermissionStatus.granted,
              ),
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(clock: _mondayMorning),
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
            initialLocation: Routes.habitDetail('hab_cold_eod'),
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('0 of 1 done').evaluate()).isNotEmpty;
        check(find.text('Current streak').evaluate()).isEmpty;
      },
    );

    test(
      'HabitDetailViewModel and HabitFormViewModel preserve endOfDayReminder '
      'across reconcileAll calls',
      () async {
        const HabitReminder eod = HabitReminder(hour: 21, minute: 45);
        final Habit habit = Habit(
          id: 'hab_vm_eod',
          title: 'Evening reading',
          note: '',
          schedule: const HabitSchedule.daily(),
          reminder: const HabitReminder(hour: 8, minute: 0),
          sortOrder: 0,
          isArchived: false,
          createdAt: DateTime.utc(2026, 6, 1, 8, 0),
          updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
          archivedAt: null,
        );
        final FakeHabitRepository repo = FakeHabitRepository(
          clock: _mondayMorning,
          initialHabits: <Habit>[habit],
          initialSettings: const HabitSettings(endOfDayReminder: eod),
        );
        addTearDown(repo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: habit.id,
          habitRepository: repo,
          reminderService: reminderService,
          clock: _mondayMorning,
        );
        addTearDown(detailVm.dispose);

        await detailVm.recheckPermissionAndReconcile();
        check(reminderService.reconcileCallCount).equals(1);
        check(reminderService.endOfDayReminder).equals(eod);

        final HabitFormViewModel formVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: reminderService,
          habitId: habit.id,
          clock: _mondayMorning,
        );
        addTearDown(formVm.dispose);

        await formVm.recheckPermission();
        check(reminderService.reconcileCallCount).equals(2);
        check(reminderService.endOfDayReminder).equals(eod);
      },
    );

    testWidgets(
      'startup and resume reconcileAll suppress EoD when all scheduled-today '
      'habits are resolved and arm EoD when at least one remains pending',
      (WidgetTester tester) async {
        DateTime currentNow = DateTime(2026, 6, 15, 9, 0); // Monday
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => currentNow,
        );
        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: storage,
          clock: () => currentNow,
        );
        late final Habit habitDailyNoReminder;
        late final Habit habitMondayOnly;
        late final Habit habitTuesdayOnly;
        try {
          await seedRepo.load();
          habitDailyNoReminder = (await seedRepo.createHabit(
            const HabitDraft(title: 'Drink water', reminder: null),
          ) as Ok<Habit>).value;
          habitMondayOnly = (await seedRepo.createHabit(
            HabitDraft(
              title: 'Monday planning',
              schedule: HabitSchedule.specificWeekdays(const <int>[1]),
              reminder: const HabitReminder(hour: 8, minute: 0),
            ),
          ) as Ok<Habit>).value;
          habitTuesdayOnly = (await seedRepo.createHabit(
            HabitDraft(
              title: 'Tuesday review',
              schedule: HabitSchedule.specificWeekdays(const <int>[2]),
              reminder: const HabitReminder(hour: 8, minute: 30),
            ),
          ) as Ok<Habit>).value;
          await seedRepo.updateSettings(
            const HabitSettings(
              endOfDayReminder: HabitReminder(hour: 20, minute: 30),
            ),
          );
          // Resolve all habits scheduled on Monday (completed + skipped);
          // Tuesday-only habit remains pending but is unscheduled today.
          await seedRepo.setHabitDayStatus(
            habitId: habitDailyNoReminder.id,
            date: _monday,
            status: HabitTodayStatus.completed,
          );
          await seedRepo.setHabitDayStatus(
            habitId: habitMondayOnly.id,
            date: _monday,
            status: HabitTodayStatus.skipped,
          );
        } finally {
          seedRepo.dispose();
        }

        final LocalHabitRepository appRepo = LocalHabitRepository(
          storage: storage,
          clock: () => currentNow,
        );
        addTearDown(appRepo.dispose);

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              clock: () => currentNow,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: appRepo,
            reminderNotificationService: reminderService,
            clock: () => currentNow,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Startup reconcileAll keeps setting but suppresses EoD trigger.
        check(reminderService.reconcileCallCount).equals(1);
        check(reminderService.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 30));
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isFalse;

        // Roll over to Tuesday (habitDailyNoReminder & habitTuesdayOnly pending).
        currentNow = DateTime(2026, 6, 16, 8, 0);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(2);
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isTrue;

        // Advance to Wednesday and resolve the only Wednesday-scheduled habit
        // before resume triggers reconcileAll.
        const LocalDate wednesday = LocalDate(year: 2026, month: 6, day: 17);
        currentNow = DateTime(2026, 6, 17, 8, 0);
        final Result<HabitTodayStatus> wednesdayResult = await appRepo
            .setHabitDayStatus(
              habitId: habitDailyNoReminder.id,
              date: wednesday,
              status: HabitTodayStatus.completed,
            );
        check(wednesdayResult).isA<Ok<HabitTodayStatus>>();
        check(habitTuesdayOnly.schedule.isScheduledOn(wednesday)).isFalse;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(3);
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isFalse;
      },
    );

    testWidgets(
      'foreground Mark done and Skipped notification actions keep EoD armed '
      'while pending habits remain and cancel EoD when last habit resolves',
      (WidgetTester tester) async {
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _mondayMorning,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: _mondayMorning,
        );
        addTearDown(repo.dispose);
        await repo.load();
        final Habit habitA = (await repo.createHabit(
          const HabitDraft(
            title: 'Habit A',
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;
        final Habit habitB = (await repo.createHabit(
          const HabitDraft(
            title: 'Habit B',
            reminder: HabitReminder(hour: 8, minute: 30),
          ),
        ) as Ok<Habit>).value;
        await repo.updateSettings(
          const HabitSettings(
            endOfDayReminder: HabitReminder(hour: 20, minute: 30),
          ),
        );

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              clock: _mondayMorning,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isTrue;

        // Resolving 1 of 2 pending habits keeps EoD armed.
        reminderService.simulateNotificationAction(
          habitId: habitA.id,
          actionId: kNotificationActionMarkDone,
        );
        await tester.pumpAndSettle();

        check(repo.snapshot.value.statusOn(habitA.id, _monday))
            .equals(HabitTodayStatus.completed);
        check(reminderService.syncEndOfDayEligibleCalls.last).isTrue;
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isTrue;

        // Resolving the last pending habit via Skipped cancels EoD.
        reminderService.simulateNotificationAction(
          habitId: habitB.id,
          actionId: kNotificationActionSkipToday,
        );
        await tester.pumpAndSettle();

        check(repo.snapshot.value.statusOn(habitB.id, _monday))
            .equals(HabitTodayStatus.skipped);
        check(reminderService.syncEndOfDayEligibleCalls.last).isFalse;
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isFalse;
        check(reminderService.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 30));
      },
    );

    testWidgets(
      'draining pending native actions on same-day resume updates EoD when '
      'resolving the last pending habit',
      (WidgetTester tester) async {
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _mondayMorning,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: _mondayMorning,
        );
        addTearDown(repo.dispose);
        await repo.load();
        final Habit habitA = (await repo.createHabit(
          const HabitDraft(
            title: 'Morning stretch',
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;
        final Habit habitB = (await repo.createHabit(
          const HabitDraft(
            title: 'Journal',
            reminder: HabitReminder(hour: 8, minute: 30),
          ),
        ) as Ok<Habit>).value;
        await repo.updateSettings(
          const HabitSettings(
            endOfDayReminder: HabitReminder(hour: 20, minute: 30),
          ),
        );

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
              clock: _mondayMorning,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: _mondayMorning,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(1);
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isTrue;

        // Same-day resume draining 1 of 2 pending habits keeps EoD armed.
        reminderService.enqueuePendingNativeAction(
          PendingNativeReminderAction(
            id: 'act_eod_1',
            habitId: habitA.id,
            actionId: kNotificationActionMarkDone,
            date: _monday,
            recordedAtEpochMs: 1781514000000,
          ),
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(1);
        check(reminderService.acknowledgedNativeActionIds)
            .deepEquals(<String>['act_eod_1']);
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isTrue;

        // Same-day resume draining the final pending habit cancels EoD.
        reminderService.enqueuePendingNativeAction(
          PendingNativeReminderAction(
            id: 'act_eod_2',
            habitId: habitB.id,
            actionId: kNotificationActionSkipToday,
            date: _monday,
            recordedAtEpochMs: 1781515000000,
          ),
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        check(reminderService.reconcileCallCount).equals(1);
        check(reminderService.acknowledgedNativeActionIds)
            .deepEquals(<String>['act_eod_1', 'act_eod_2']);
        check(repo.snapshot.value.statusOn(habitA.id, _monday))
            .equals(HabitTodayStatus.completed);
        check(repo.snapshot.value.statusOn(habitB.id, _monday))
            .equals(HabitTodayStatus.skipped);
        check(
          reminderService.scheduledTriggers.containsKey(
            kEndOfDayNotificationId,
          ),
        ).isFalse;
      },
    );
  });
}

final class _ColdStartEndOfDayReminderService
    implements ReminderNotificationService {
  _ColdStartEndOfDayReminderService(this._inner);

  final FakeReminderNotificationService _inner;

  @override
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  }) async {
    final Result<void> result = await _inner.initialize(
      onNotificationTap: onNotificationTap,
      onEndOfDayReminderTap: onEndOfDayReminderTap,
      onMarkHabitDone: onMarkHabitDone,
      onSkipHabitToday: onSkipHabitToday,
      onSnoozeHabit: onSnoozeHabit,
      onPendingNativeActions: onPendingNativeActions,
    );
    onEndOfDayReminderTap?.call();
    return result;
  }

  @override
  Future<NotificationPermissionStatus> getPermissionStatus() =>
      _inner.getPermissionStatus();

  @override
  Future<NotificationPermissionStatus> requestPermission() =>
      _inner.requestPermission();

  @override
  Future<ExactAlarmPermissionStatus> getExactAlarmPermissionStatus() =>
      _inner.getExactAlarmPermissionStatus();

  @override
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() =>
      _inner.requestExactAlarmPermission();

  @override
  Future<NotificationSyncOutcome> syncHabit(
    Habit habit, {
    bool isResolvedToday = false,
    bool rearmIfPastToday = false,
  }) => _inner.syncHabit(
    habit,
    isResolvedToday: isResolvedToday,
    rearmIfPastToday: rearmIfPastToday,
  );

  @override
  Future<Result<void>> cancelHabit(String habitId) =>
      _inner.cancelHabit(habitId);

  @override
  Future<NotificationSyncOutcome> syncEndOfDayReminder(
    HabitReminder? reminder, {
    List<Habit> activeHabits = const <Habit>[],
    Set<String> resolvedTodayHabitIds = const <String>{},
  }) => _inner.syncEndOfDayReminder(
    reminder,
    activeHabits: activeHabits,
    resolvedTodayHabitIds: resolvedTodayHabitIds,
  );

  @override
  Future<NotificationSyncOutcome> reconcileAll(
    List<Habit> habits, {
    Set<String> resolvedTodayHabitIds = const <String>{},
    HabitReminder? endOfDayReminder,
  }) => _inner.reconcileAll(
    habits,
    resolvedTodayHabitIds: resolvedTodayHabitIds,
    endOfDayReminder: endOfDayReminder,
  );

  @override
  Future<Result<void>> snoozeHabit(Habit habit) => _inner.snoozeHabit(habit);

  @override
  Future<List<PendingNativeReminderAction>> getPendingNativeActions() =>
      _inner.getPendingNativeActions();

  @override
  Future<Result<void>> acknowledgePendingNativeActions(
    List<String> actionIds,
  ) => _inner.acknowledgePendingNativeActions(actionIds);

  @override
  Future<String?> currentTimezoneIdentifier() =>
      _inner.currentTimezoneIdentifier();
}
