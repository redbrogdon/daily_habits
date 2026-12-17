import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/android_reminder_bridge.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/flutter_local_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/notification_action_bridge.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/data/services/unsupported_reminder_notification_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_appearance.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, StandardMethodCodec;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

Habit _habitWithReminder({
  required String id,
  required HabitSchedule schedule,
  HabitReminder? reminder = const HabitReminder(hour: 8, minute: 30),
  bool isArchived = false,
}) {
  final DateTime now = DateTime.utc(2026, 12, 3, 12, 0);
  return Habit(
    id: id,
    title: 'Habit $id',
    note: '',
    schedule: schedule,
    reminder: reminder,
    sortOrder: 0,
    isArchived: isArchived,
    createdAt: now,
    updatedAt: now,
    archivedAt: isArchived ? now : null,
  );
}

final class _ConcurrentTimezoneReminderService
    implements ReminderNotificationService {
  _ConcurrentTimezoneReminderService({required this.onRequestPermission});

  final Future<void> Function() onRequestPermission;
  final FakeReminderNotificationService _inner =
      FakeReminderNotificationService(
        permissionStatus: NotificationPermissionStatus.notDetermined,
        permissionAfterRequest: NotificationPermissionStatus.granted,
      );

  @override
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  }) => _inner.initialize(
    onNotificationTap: onNotificationTap,
    onEndOfDayReminderTap: onEndOfDayReminderTap,
    onMarkHabitDone: onMarkHabitDone,
    onSkipHabitToday: onSkipHabitToday,
    onSnoozeHabit: onSnoozeHabit,
    onPendingNativeActions: onPendingNativeActions,
  );

  @override
  Future<NotificationPermissionStatus> getPermissionStatus() =>
      _inner.getPermissionStatus();

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    await onRequestPermission();
    return _inner.requestPermission();
  }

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

void main() {
  setUpAll(() {
    tz_data.initializeTimeZones();
  });

  group('notificationIdForHabitSlot', () {
    test(
      'produces strictly positive 32-bit signed IDs with disjoint slots',
      () {
        const List<String> habitIds = <String>[
          'hab_m4k2p8q1_a7f3c9b2',
          'hab_1',
          'hab_2',
          'daily_meds_morning',
          'stretch_before_bed',
        ];

        final Set<int> allIds = <int>{};
        for (final String habitId in habitIds) {
          final Set<int> perHabitSlots = <int>{};
          for (int slot = 0; slot <= 7; slot++) {
            final int id = notificationIdForHabitSlot(habitId, slot);
            final int deterministicRepeat = notificationIdForHabitSlot(
              habitId,
              slot,
            );
            check(id).equals(deterministicRepeat);
            check(id).isGreaterOrEqual(8);
            check(id).isLessOrEqual(0x7FFFFFFF);
            check(perHabitSlots.add(id)).isTrue;
            check(allIds.add(id)).isTrue;
          }
        }
        check(() => notificationIdForHabitSlot('hab_1', -1))
            .throws<RangeError>();
        check(() => notificationIdForHabitSlot('hab_1', 8))
            .throws<RangeError>();
      },
    );
  });

  group('Trigger time computation', () {
    test('computes next strictly-future daily and weekday TZDateTimes', () {
      final tz.Location ny = tz.getLocation('America/New_York');
      // 2026-12-03 is Thursday (weekday 4) at 09:15 local.
      final tz.TZDateTime now = tz.TZDateTime(ny, 2026, 12, 3, 9, 15);

      // Earlier time today rolls to tomorrow (Dec 4 at 08:00).
      final tz.TZDateTime nextMorning = computeNextDailyTrigger(
        location: ny,
        now: now,
        hour: 8,
        minute: 0,
      );
      check(nextMorning.year).equals(2026);
      check(nextMorning.month).equals(12);
      check(nextMorning.day).equals(4);
      check(nextMorning.hour).equals(8);
      check(nextMorning.minute).equals(0);

      // Later time today fires today (Dec 3 at 20:00).
      final tz.TZDateTime tonight = computeNextDailyTrigger(
        location: ny,
        now: now,
        hour: 20,
        minute: 0,
      );
      check(tonight.day).equals(3);
      check(tonight.hour).equals(20);

      // Specific weekday Monday (1) from Thursday (4) -> Dec 7 (4 days later).
      final tz.TZDateTime nextMonday = computeNextWeekdayTrigger(
        location: ny,
        now: now,
        isoWeekday: 1,
        hour: 7,
        minute: 30,
      );
      check(nextMonday.weekday).equals(1);
      check(nextMonday.day).equals(7);
      check(nextMonday.hour).equals(7);
      check(nextMonday.minute).equals(30);

      // Same weekday Thursday (4) with past time rolls forward 7 days to Dec 10.
      final tz.TZDateTime nextThursday = computeNextWeekdayTrigger(
        location: ny,
        now: now,
        isoWeekday: 4,
        hour: 8,
        minute: 0,
      );
      check(nextThursday.weekday).equals(4);
      check(nextThursday.day).equals(10);
    });
  });

  group('ReminderNotificationService reconciliation & non-blocking saves', () {
    test('clears stale slots when switching daily <-> specific weekdays and '
        'purges orphans during reconcileAll', () async {
      final FakeReminderNotificationService service =
          FakeReminderNotificationService();
      final Habit daily = _habitWithReminder(
        id: 'hab_switch',
        schedule: const HabitSchedule.daily(),
      );

      final NotificationSyncOutcome dailySync = await service.syncHabit(daily);
      check(dailySync.scheduledTriggerCount).equals(1);
      check(
        service.scheduledTriggers.containsKey(
          notificationIdForHabitSlot('hab_switch', 0),
        ),
      ).isTrue;

      // Switch to Mon/Wed/Fri -> slot 0 cancelled, slots 1,3,5 scheduled.
      final Habit mwf = daily.copyWith(
        schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
      );
      final NotificationSyncOutcome mwfSync = await service.syncHabit(mwf);
      check(mwfSync.scheduledTriggerCount).equals(3);
      check(
        service.scheduledTriggers.containsKey(
          notificationIdForHabitSlot('hab_switch', 0),
        ),
      ).isFalse;
      check(service.scheduledTriggers.keys.toSet()).deepEquals(<int>{
        notificationIdForHabitSlot('hab_switch', 1),
        notificationIdForHabitSlot('hab_switch', 3),
        notificationIdForHabitSlot('hab_switch', 5),
      });

      // reconcileAll with empty active habits clears all orphaned triggers.
      final NotificationSyncOutcome purged = await service.reconcileAll(
        const <Habit>[],
      );
      check(purged.scheduledTriggerCount).equals(0);
      check(service.scheduledTriggers).isEmpty;
    });

    test('UnsupportedReminderNotificationService returns unsupported warning cleanly', () async {
      const UnsupportedReminderNotificationService service =
          UnsupportedReminderNotificationService();
      check(await service.getPermissionStatus())
          .equals(NotificationPermissionStatus.unsupported);
      check(await service.currentTimezoneIdentifier()).isNull;

      final NotificationSyncOutcome outcome = await service.syncHabit(
        _habitWithReminder(
          id: 'hab_web',
          schedule: const HabitSchedule.daily(),
        ),
      );
      check(outcome.permissionStatus)
          .equals(NotificationPermissionStatus.unsupported);
      check(outcome.warning)
          .isNotNull()
          .has('code', (AppException e) => e.code)
          .equals(DomainErrorCode.notificationUnsupportedPlatform);
    });

    test('HabitFormViewModel saves habit even under denied, unsupported, or '
        'schedule-failed reminders, defaults to 8:00 AM, and preserves draft '
        'time across toggle', () async {
      for (final (
            NotificationPermissionStatus perm,
            bool shouldFail,
            DomainErrorCode? expectedWarning,
          )
          in const <(NotificationPermissionStatus, bool, DomainErrorCode?)>[
            (
              NotificationPermissionStatus.denied,
              false,
              DomainErrorCode.notificationPermissionDenied,
            ),
            (NotificationPermissionStatus.unsupported, false, null),
            (
              NotificationPermissionStatus.granted,
              true,
              DomainErrorCode.notificationScheduleFailed,
            ),
          ]) {
        final FakeHabitRepository repo = FakeHabitRepository();
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: perm,
              shouldFailSchedule: shouldFail,
            );
        final HabitFormViewModel vm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: reminderService,
        );

        vm.setTitle('Evening stretch');
        // Default reminder time is 8:00 AM before custom pick.
        check(vm.reminderHour).equals(8);
        check(vm.reminderMinute).equals(0);

        await vm.setReminderEnabled(enabled: true);
        vm.setReminderTime(hour: 21, minute: 15);
        // Turning off then back on preserves 21:15 in draft state.
        await vm.setReminderEnabled(enabled: false);
        await vm.setReminderEnabled(enabled: true);
        check(vm.reminderHour).equals(21);
        check(vm.reminderMinute).equals(15);

        final Result<HabitFormSaveOutcome> result = await vm.submit();
        check(result).isA<Ok<HabitFormSaveOutcome>>();
        final HabitFormSaveOutcome outcome =
            (result as Ok<HabitFormSaveOutcome>).value;
        check(outcome.habit.title).equals('Evening stretch');
        check(outcome.habit.reminder)
            .equals(const HabitReminder(hour: 21, minute: 15));
        check(outcome.reminderWarning?.code).equals(expectedWarning);
        check(repo.snapshot.value.activeHabits.length).equals(1);

        vm.dispose();
        repo.dispose();
      }
    });

    test(
      'HabitFormViewModel re-reads fresh settings after requestPermission so '
      'concurrent timezone updates are not clobbered',
      () async {
        final FakeHabitRepository repo = FakeHabitRepository();
        addTearDown(repo.dispose);
        final _ConcurrentTimezoneReminderService reminderService =
            _ConcurrentTimezoneReminderService(
              onRequestPermission: () async {
                // Simulate concurrent timezone update arriving while OS dialog is open.
                await repo.updateSettings(
                  repo.snapshot.value.settings.copyWith(
                    lastKnownTimezone: 'America/Los_Angeles',
                  ),
                );
              },
            );
        final HabitFormViewModel vm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: reminderService,
        );
        addTearDown(vm.dispose);

        await vm.setReminderEnabled(enabled: true);

        check(repo.snapshot.value.settings.lastKnownTimezone)
            .equals('America/Los_Angeles');
        check(repo.snapshot.value.settings.notificationsPermissionPrompted)
            .isTrue;
      },
    );
  });

  group('Interactive "Mark done" notification action', () {
    test('completeHabitFromNotificationAction marks active habit done idempotently '
        'for today and fires onCompleted', () async {
      final DateTime now = DateTime(2026, 6, 15, 8, 5);
      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => now,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(repo.dispose);

      await repo.load();
      final Habit activeHabit = (await repo.createHabit(
        const HabitDraft(
          title: 'Morning vitamins',
          reminder: HabitReminder(hour: 8, minute: 0),
        ),
      ) as Ok<Habit>).value;

      final List<String> completedCallbacks = <String>[];
      final Result<bool> first = await completeHabitFromNotificationAction(
        payload: activeHabit.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: repo,
        clock: () => now,
        onCompleted: completedCallbacks.add,
      );
      check(first).isA<Ok<bool>>().has('value', (Ok<bool> r) => r.value).isTrue;
      check(repo.snapshot.value.isCompleted(activeHabit.id, today)).isTrue;
      check(completedCallbacks).deepEquals(<String>[activeHabit.id]);

      // Second invocation MUST stay idempotently true (never toggles off!).
      final Result<bool> second = await completeHabitFromNotificationAction(
        payload: activeHabit.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: repo,
        clock: () => now,
        onCompleted: completedCallbacks.add,
      );
      check(second)
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;
      check(repo.snapshot.value.isCompleted(activeHabit.id, today)).isTrue;
      check(completedCallbacks.length).equals(2);

      // Callback error is isolated and does not fail completion persistence.
      final Result<bool> isolated = await completeHabitFromNotificationAction(
        payload: activeHabit.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: repo,
        clock: () => now,
        onCompleted: (String _) {
          throw StateError('Simulated callback failure');
        },
      );
      check(isolated)
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;
    });

    test('completeHabitFromNotificationAction safely ignores invalid payloads, '
        'wrong actionId/responseType, missing/archived habits, and '
        'STORAGE_CORRUPTED without writing', () async {
      final DateTime now = DateTime(2026, 6, 15, 8, 5);
      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => now,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(repo.dispose);
      await repo.load();

      final Habit activeHabit = (await repo.createHabit(
        const HabitDraft(title: 'Hydrate'),
      ) as Ok<Habit>).value;
      final Habit archivedHabit = (await repo.createHabit(
        const HabitDraft(title: 'Archived walk'),
      ) as Ok<Habit>).value;
      await repo.archiveHabit(archivedHabit.id);

      final List<String> callbacks = <String>[];

      Future<void> expectIgnored({
        required String? payload,
        required String? actionId,
        required NotificationResponseType responseType,
        HabitRepository? targetRepo,
      }) async {
        final Result<bool> res = await completeHabitFromNotificationAction(
          payload: payload,
          actionId: actionId,
          responseType: responseType,
          repository: targetRepo ?? repo,
          clock: () => now,
          onCompleted: callbacks.add,
        );
        check(res)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;
      }

      // Invalid / crafted payloads.
      for (final String? badPayload in <String?>[
        null,
        '',
        'new',
        '../etc/passwd',
        'habits/123',
        'hab with spaces',
        'a' * 65,
      ]) {
        await expectIgnored(
          payload: badPayload,
          actionId: kNotificationActionMarkDone,
          responseType: NotificationResponseType.selectedNotificationAction,
        );
      }

      // Wrong actionId or wrong NotificationResponseType.
      await expectIgnored(
        payload: activeHabit.id,
        actionId: 'snooze',
        responseType: NotificationResponseType.selectedNotificationAction,
      );
      await expectIgnored(
        payload: activeHabit.id,
        actionId: null,
        responseType: NotificationResponseType.selectedNotificationAction,
      );
      await expectIgnored(
        payload: activeHabit.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotification,
      );

      // Missing habit & archived habit.
      await expectIgnored(
        payload: 'hab_missing_999',
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
      );
      await expectIgnored(
        payload: archivedHabit.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
      );

      check(repo.snapshot.value.isCompleted(activeHabit.id, today)).isFalse;
      check(repo.snapshot.value.isCompleted(archivedHabit.id, today)).isFalse;
      check(callbacks).isEmpty;

      // STORAGE_CORRUPTED: must return Ok(false) and never overwrite storage!
      final FakeLocalStorageService corruptStorage = FakeLocalStorageService(
        initialRaw: const <String, String>{
          kHabitsStorageKey: '{corrupt-payload',
        },
        clock: () => now,
      );
      final LocalHabitRepository corruptRepo = LocalHabitRepository(
        storage: corruptStorage,
        clock: () => now,
      );
      addTearDown(corruptRepo.dispose);

      await expectIgnored(
        payload: activeHabit.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        targetRepo: corruptRepo,
      );
      check(corruptStorage.rawEntries[kHabitsStorageKey])
          .equals('{corrupt-payload');
      check(callbacks).isEmpty;

      // Write failure returns Error without calling onCompleted.
      storage.shouldFailWrites = true;
      final Result<bool> writeFail = await completeHabitFromNotificationAction(
        payload: activeHabit.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: repo,
        clock: () => now,
        onCompleted: callbacks.add,
      );
      check(writeFail)
          .isA<Error<bool>>()
          .has('error', (Error<bool> e) => e.error)
          .isA<AppException>()
          .has('code', (AppException ex) => ex.code)
          .equals(DomainErrorCode.storageWriteFailed);
      check(callbacks).isEmpty;
    });

    test(
      'FlutterLocalNotificationService configures channel v2 with high '
      'importance + vibration, exact 3 Done/Skipped/Snooze actions, iOS '
      'presentation options, and routes action vs tap responses safely',
      () async {
        // Verify Android & iOS notification details.
        check(kHabitReminderChannelId).equals('daily_habits_reminders_v2');
        check(kLegacyHabitReminderChannelId).equals('daily_habits_reminders');
        check(kReminderVibrationPatternMs)
            .deepEquals(const <int>[0, 250, 150, 250]);

        final NotificationDetails details =
            buildHabitReminderNotificationDetails();
        final AndroidNotificationDetails? android = details.android;
        check(android).isNotNull();
        check(android!.channelId).equals('daily_habits_reminders_v2');
        check(android.importance).equals(Importance.high);
        check(android.priority).equals(Priority.high);
        check(android.enableVibration).isTrue;
        check(android.vibrationPattern?.toList())
            .isNotNull()
            .deepEquals(const <int>[0, 250, 150, 250]);
        check(android.onlyAlertOnce).isFalse;
        final List<AndroidNotificationAction>? actions = android.actions;
        check(actions).isNotNull();
        check(actions!.length).equals(3);
        check(actions[0].id).equals(kNotificationActionMarkDone);
        check(actions[0].title).equals('Done');
        check(actions[0].showsUserInterface).isFalse;
        check(actions[0].cancelNotification).isTrue;
        check(actions[1].id).equals(kNotificationActionSkipToday);
        check(actions[1].title).equals('Skipped');
        check(actions[1].showsUserInterface).isFalse;
        check(actions[1].cancelNotification).isTrue;
        check(actions[2].id).equals(kNotificationActionSnooze);
        check(actions[2].title).equals('Snooze');
        check(actions[2].showsUserInterface).isFalse;
        check(actions[2].cancelNotification).isTrue;

        final DarwinNotificationDetails? ios = details.iOS;
        check(ios).isNotNull();
        check(ios!.categoryIdentifier).equals(kHabitReminderCategoryId);
        check(ios.presentAlert).equals(true);
        check(ios.presentBanner).equals(true);
        check(ios.presentSound).equals(true);
        check(ios.presentList).equals(true);

        // Verify DarwinInitializationSettings category & zero startup prompts.
        final InitializationSettings initSettings =
            buildHabitReminderInitializationSettings();
        final DarwinInitializationSettings? darwinInit = initSettings.iOS;
        check(darwinInit).isNotNull();
        check(darwinInit!.requestAlertPermission).isFalse;
        check(darwinInit.requestBadgePermission).isFalse;
        check(darwinInit.requestSoundPermission).isFalse;
        check(darwinInit.notificationCategories.length).equals(1);
        final DarwinNotificationCategory category =
            darwinInit.notificationCategories.first;
        check(category.identifier).equals(kHabitReminderCategoryId);
        check(category.actions.length).equals(3);
        check(category.actions[0].identifier)
            .equals(kNotificationActionMarkDone);
        check(category.actions[0].title).equals('Done');
        check(category.actions[0].options).isEmpty;
        check(category.actions[1].identifier)
            .equals(kNotificationActionSkipToday);
        check(category.actions[1].title).equals('Skipped');
        check(category.actions[1].options).isEmpty;
        check(category.actions[2].identifier).equals(kNotificationActionSnooze);
        check(category.actions[2].title).equals('Snooze');
        check(category.actions[2].options).isEmpty;

        // Verify foreground response dispatch routing & crafted payload drops.
        final List<String> tappedIds = <String>[];
        final List<String> markedDoneIds = <String>[];
        final List<String> skippedIds = <String>[];
        final List<String> snoozedIds = <String>[];
        final FlutterLocalNotificationService service =
            FlutterLocalNotificationService();
        await service.initialize(
          onNotificationTap: tappedIds.add,
          onMarkHabitDone: markedDoneIds.add,
          onSkipHabitToday: skippedIds.add,
          onSnoozeHabit: snoozedIds.add,
        );

        // Done action -> routes ONLY to onMarkHabitDone.
        service.handleNotificationResponse(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionMarkDone,
            payload: 'hab_morning_1',
          ),
        );
        check(markedDoneIds).deepEquals(<String>['hab_morning_1']);
        check(skippedIds).isEmpty;
        check(snoozedIds).isEmpty;
        check(tappedIds).isEmpty;

        // Skipped action -> routes ONLY to onSkipHabitToday.
        service.handleNotificationResponse(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionSkipToday,
            payload: 'hab_morning_skip',
          ),
        );
        check(skippedIds).deepEquals(<String>['hab_morning_skip']);
        check(markedDoneIds.length).equals(1);
        check(snoozedIds).isEmpty;
        check(tappedIds).isEmpty;

        // Snooze action -> routes ONLY to onSnoozeHabit.
        service.handleNotificationResponse(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionSnooze,
            payload: 'hab_morning_snooze',
          ),
        );
        check(snoozedIds).deepEquals(<String>['hab_morning_snooze']);
        check(markedDoneIds.length).equals(1);
        check(skippedIds.length).equals(1);
        check(tappedIds).isEmpty;

        // Unknown action -> ignored completely.
        service.handleNotificationResponse(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: 'unknown_action',
            payload: 'hab_morning_1',
          ),
        );
        check(markedDoneIds.length).equals(1);
        check(tappedIds).isEmpty;

        // Notification body tap -> routes ONLY to onNotificationTap.
        service.handleNotificationResponse(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotification,
            payload: 'hab_morning_2',
          ),
        );
        check(tappedIds).deepEquals(<String>['hab_morning_2']);
        check(markedDoneIds.length).equals(1);

        // Crafted / invalid payloads -> dropped safely.
        for (final String? badPayload in <String?>[
          null,
          '',
          'new',
          '../traversal',
          'hab/slash',
        ]) {
          service.handleNotificationResponse(
            NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: kNotificationActionMarkDone,
              payload: badPayload,
            ),
          );
          service.handleNotificationResponse(
            NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotification,
              payload: badPayload,
            ),
          );
        }
        check(markedDoneIds.length).equals(1);
        check(tappedIds.length).equals(1);
      },
    );

    test('NotificationActionBridge delivers validated habit IDs across '
        'IsolateNameServer and cleans up safely on dispose', () async {
      final Completer<String> received = Completer<String>();
      final List<String> allReceived = <String>[];
      final NotificationActionBridge bridge = NotificationActionBridge(
        onHabitCompleted: (String habitId) {
          allReceived.add(habitId);
          if (!received.isCompleted) {
            received.complete(habitId);
          }
        },
      );
      addTearDown(bridge.dispose);

      // Invalid IDs are rejected before touching the port.
      check(notifyForegroundHabitCompleted('new')).isFalse;
      check(notifyForegroundHabitCompleted('../bad')).isFalse;

      // Raw non-string / invalid messages sent directly to the port are ignored.
      final SendPort? rawPort = IsolateNameServer.lookupPortByName(
        kNotificationActionSyncPortName,
      );
      check(rawPort).isNotNull();
      rawPort!.send(42);
      rawPort.send('../evil');

      // Valid habit ID is delivered.
      check(notifyForegroundHabitCompleted('hab_sync_1')).isTrue;
      final String deliveredId = await received.future.timeout(
        const Duration(seconds: 2),
      );
      check(deliveredId).equals('hab_sync_1');
      check(allReceived).deepEquals(<String>['hab_sync_1']);

      // Replacing with a newer bridge then disposing the old bridge keeps the
      // newer bridge registered.
      final Completer<String> receivedByNew = Completer<String>();
      final NotificationActionBridge replacement = NotificationActionBridge(
        onHabitCompleted: (String habitId) {
          if (!receivedByNew.isCompleted) {
            receivedByNew.complete(habitId);
          }
        },
      );
      addTearDown(replacement.dispose);
      bridge.dispose();

      check(notifyForegroundHabitCompleted('hab_sync_2')).isTrue;
      check(await receivedByNew.future.timeout(const Duration(seconds: 2)))
          .equals('hab_sync_2');

      // After disposing the active bridge, lookup returns false.
      replacement.dispose();
      check(notifyForegroundHabitCompleted('hab_sync_3')).isFalse;
    });

    test(
      'NotificationActionBridge isolates exceptions thrown by its listener and '
      'continues delivering subsequent valid habit IDs',
      () async {
        int callCount = 0;
        final Completer<String> secondDelivered = Completer<String>();
        final NotificationActionBridge bridge = NotificationActionBridge(
          onHabitCompleted: (String habitId) {
            callCount += 1;
            if (callCount == 1) {
              throw StateError('Simulated UI listener failure');
            }
            if (!secondDelivered.isCompleted) {
              secondDelivered.complete(habitId);
            }
          },
        );
        addTearDown(bridge.dispose);

        check(notifyForegroundHabitCompleted('hab_throws_1')).isTrue;
        check(notifyForegroundHabitCompleted('hab_recovers_2')).isTrue;

        final String secondId = await secondDelivered.future.timeout(
          const Duration(seconds: 2),
        );
        check(secondId).equals('hab_recovers_2');
        check(callCount).equals(2);
      },
    );

    test(
      'enqueueBackgroundNotificationAction serializes concurrent rapid Mark '
      'done taps over async-delayed shared storage without lost shard updates',
      () async {
        final DateTime now = DateTime(2026, 6, 15, 8, 0);
        const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
        final FakeLocalStorageService rawStorage = FakeLocalStorageService(
          clock: () => now,
        );
        final _AsyncDelayedLocalStorageService delayedStorage =
            _AsyncDelayedLocalStorageService(inner: rawStorage);

        // Seed two habits scheduled at the same minute.
        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: rawStorage,
          clock: () => now,
        );
        late final Habit habitA;
        late final Habit habitB;
        try {
          await seedRepo.load();
          habitA = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Morning meds',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          ) as Ok<Habit>).value;
          habitB = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Drink water',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          ) as Ok<Habit>).value;
        } finally {
          seedRepo.dispose();
        }

        // Fire two concurrent background "Mark done" actions plus a poisoned
        // middle turn that throws a StateError from repositoryFactory.
        final List<String> completedOrder = <String>[];
        final List<Result<bool>>
        results = await Future.wait<Result<bool>>(<Future<Result<bool>>>[
          enqueueBackgroundNotificationAction(
            response: NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: kNotificationActionMarkDone,
              payload: habitA.id,
            ),
            repositoryFactory: () =>
                LocalHabitRepository(storage: delayedStorage, clock: () => now),
            clock: () => now,
            onCompleted: completedOrder.add,
          ),
          enqueueBackgroundNotificationAction(
            response: NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: kNotificationActionMarkDone,
              payload: habitA.id,
            ),
            repositoryFactory: () =>
                throw StateError('Simulated isolate repo failure'),
            clock: () => now,
            onCompleted: completedOrder.add,
          ),
          enqueueBackgroundNotificationAction(
            response: NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: kNotificationActionMarkDone,
              payload: habitB.id,
            ),
            repositoryFactory: () =>
                LocalHabitRepository(storage: delayedStorage, clock: () => now),
            clock: () => now,
            onCompleted: completedOrder.add,
          ),
        ]);

        check(results[0])
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
        check(results[1]).isA<Error<bool>>();
        check(results[2])
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
        check(completedOrder).deepEquals(<String>[habitA.id, habitB.id]);

        // Reload fresh from storage and confirm BOTH completions survived in
        // dh_v1_completions_2026_06!
        final LocalHabitRepository verifier = LocalHabitRepository(
          storage: rawStorage,
          clock: () => now,
        );
        addTearDown(verifier.dispose);
        check(await verifier.load()).isA<Ok<HabitStoreSnapshot>>();
        check(verifier.snapshot.value.isCompleted(habitA.id, today)).isTrue;
        check(verifier.snapshot.value.isCompleted(habitB.id, today)).isTrue;
      },
    );

    test('background Mark done succeeds on legacy 10-key, upgraded 12-key, and '
        'mixed dh_v1_habits catalogs without altering dh_v1_habits, and fails '
        'closed on corrupted icon/color', () async {
      final DateTime now = DateTime(2026, 6, 15, 8, 30);
      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final String isoNow = now.toUtc().toIso8601String();

      Map<String, Object?> legacyRecord(String id) => <String, Object?>{
        'id': id,
        'title': 'Legacy $id',
        'note': '',
        'schedule': const <String, Object?>{
          'frequency': 'daily',
          'weekdays': <int>[],
        },
        'reminder': const <String, Object?>{'hour': 8, 'minute': 0},
        'sortOrder': 0,
        'isArchived': false,
        'createdAtIso': isoNow,
        'updatedAtIso': isoNow,
        'archivedAtIso': null,
      };

      Map<String, Object?> upgradedRecord(
        String id, {
        required HabitIcon icon,
        required HabitColor color,
      }) => <String, Object?>{
        ...legacyRecord(id),
        'icon': icon.storageKey,
        'color': color.storageKey,
        'sortOrder': 1,
      };

      // (a) Legacy 10-key catalog
      final String legacyPayload = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'updatedAtIso': isoNow,
        'payload': <String, Object?>{
          'habits': <Object?>[legacyRecord('hab_legacy_only')],
        },
      });
      final FakeLocalStorageService legacyStorage = FakeLocalStorageService(
        clock: () => now,
        initialRaw: <String, String>{kHabitsStorageKey: legacyPayload},
      );
      final LocalHabitRepository legacyRepo = LocalHabitRepository(
        storage: legacyStorage,
        clock: () => now,
      );
      addTearDown(legacyRepo.dispose);
      final Result<bool> legacyRes = await completeHabitFromNotificationAction(
        payload: 'hab_legacy_only',
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: legacyRepo,
        clock: () => now,
      );
      check(legacyRes)
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;
      check(legacyStorage.rawEntries[kHabitsStorageKey]).equals(legacyPayload);

      // (b) Upgraded 12-key catalog + (c) Mixed legacy & upgraded catalog
      final String mixedPayload = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'updatedAtIso': isoNow,
        'payload': <String, Object?>{
          'habits': <Object?>[
            legacyRecord('hab_mixed_legacy'),
            upgradedRecord(
              'hab_mixed_custom',
              icon: HabitIcon.medication,
              color: HabitColor.teal,
            ),
          ],
        },
      });
      final FakeLocalStorageService mixedStorage = FakeLocalStorageService(
        clock: () => now,
        initialRaw: <String, String>{kHabitsStorageKey: mixedPayload},
      );
      for (final String targetId in const <String>[
        'hab_mixed_legacy',
        'hab_mixed_custom',
      ]) {
        final Result<bool> res = await enqueueBackgroundNotificationAction(
          response: NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionMarkDone,
            payload: targetId,
          ),
          repositoryFactory: () =>
              LocalHabitRepository(storage: mixedStorage, clock: () => now),
          clock: () => now,
        );
        check(res).isA<Ok<bool>>().has('value', (Ok<bool> r) => r.value).isTrue;
      }
      check(mixedStorage.rawEntries[kHabitsStorageKey]).equals(mixedPayload);
      final LocalHabitRepository verifier = LocalHabitRepository(
        storage: mixedStorage,
        clock: () => now,
      );
      addTearDown(verifier.dispose);
      check(await verifier.load()).isA<Ok<HabitStoreSnapshot>>();
      check(verifier.snapshot.value.isCompleted('hab_mixed_legacy', today))
          .isTrue;
      check(verifier.snapshot.value.isCompleted('hab_mixed_custom', today))
          .isTrue;
      check(verifier.snapshot.value.habitById('hab_mixed_custom')!.icon)
          .equals(HabitIcon.medication);
      check(verifier.snapshot.value.habitById('hab_mixed_custom')!.color)
          .equals(HabitColor.teal);

      // (d) Corrupted icon/color fails closed (Ok(false)) without mutating
      //     stored bytes.
      final String corruptedPayload = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'updatedAtIso': isoNow,
        'payload': <String, Object?>{
          'habits': <Object?>[
            <String, Object?>{
              ...legacyRecord('hab_corrupt_color'),
              'icon': 'diet',
              'color': 'invalid_color',
            },
          ],
        },
      });
      final FakeLocalStorageService corruptStorage = FakeLocalStorageService(
        clock: () => now,
        initialRaw: <String, String>{kHabitsStorageKey: corruptedPayload},
      );
      final LocalHabitRepository corruptRepo = LocalHabitRepository(
        storage: corruptStorage,
        clock: () => now,
      );
      addTearDown(corruptRepo.dispose);
      final Result<bool> corruptRes = await completeHabitFromNotificationAction(
        payload: 'hab_corrupt_color',
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: corruptRepo,
        clock: () => now,
      );
      check(corruptRes)
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isFalse;
      check(corruptStorage.rawEntries[kHabitsStorageKey])
          .equals(corruptedPayload);
      check(corruptStorage.rawEntries.containsKey('dh_v1_completions_2026_06'))
          .isFalse;
    });

    test('applyHabitNotificationAction & enqueueBackgroundNotificationAction '
        'handle Skip and Mark done atomically, ignore unscheduled/archived/'
        'corrupted habits, and serialize rapid mixed actions without lost writes', () async {
      // 2026-06-15 is Monday (ISO weekday 1).
      final DateTime now = DateTime(2026, 6, 15, 8, 5);
      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final FakeLocalStorageService rawStorage = FakeLocalStorageService(
        clock: () => now,
      );
      final _AsyncDelayedLocalStorageService delayedStorage =
          _AsyncDelayedLocalStorageService(inner: rawStorage);

      final LocalHabitRepository repo = LocalHabitRepository(
        storage: rawStorage,
        clock: () => now,
      );
      addTearDown(repo.dispose);
      await repo.load();

      final Habit scheduledA = (await repo.createHabit(
        const HabitDraft(
          title: 'Morning meds',
          reminder: HabitReminder(hour: 8, minute: 0),
        ),
      ) as Ok<Habit>).value;
      final Habit scheduledB = (await repo.createHabit(
        const HabitDraft(
          title: 'Stretch',
          reminder: HabitReminder(hour: 8, minute: 0),
        ),
      ) as Ok<Habit>).value;
      final Habit unscheduledTue = (await repo.createHabit(
        HabitDraft(
          title: 'Tuesday gym',
          schedule: HabitSchedule.specificWeekdays(const <int>[2]),
          reminder: const HabitReminder(hour: 8, minute: 0),
        ),
      ) as Ok<Habit>).value;
      final Habit archived = (await repo.createHabit(
        const HabitDraft(title: 'Old habit'),
      ) as Ok<Habit>).value;
      await repo.archiveHabit(archived.id);

      // Pre-complete scheduledA, then Skip action clears completion atomically.
      await repo.setCompletion(
        habitId: scheduledA.id,
        date: today,
        isCompleted: true,
      );
      final List<String> appliedIds = <String>[];
      final Result<bool> skipA = await applyHabitNotificationAction(
        payload: scheduledA.id,
        actionId: kNotificationActionSkipToday,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: repo,
        clock: () => now,
        onActionApplied: appliedIds.add,
      );
      check(skipA).isA<Ok<bool>>().has('value', (Ok<bool> r) => r.value).isTrue;
      check(repo.snapshot.value.statusOn(scheduledA.id, today))
          .equals(HabitTodayStatus.skipped);
      check(repo.snapshot.value.isCompleted(scheduledA.id, today)).isFalse;

      // Backward-compatible completeHabitFromNotificationAction ignores skip_today.
      final Result<bool> compatIgnore =
          await completeHabitFromNotificationAction(
            payload: scheduledB.id,
            actionId: kNotificationActionSkipToday,
            responseType: NotificationResponseType.selectedNotificationAction,
            repository: repo,
            clock: () => now,
          );
      check(compatIgnore)
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isFalse;
      check(repo.snapshot.value.statusOn(scheduledB.id, today))
          .equals(HabitTodayStatus.pending);

      // Mark done clears existing skip on scheduledA.
      final Result<bool> doneA = await applyHabitNotificationAction(
        payload: scheduledA.id,
        actionId: kNotificationActionMarkDone,
        responseType: NotificationResponseType.selectedNotificationAction,
        repository: repo,
        clock: () => now,
        onActionApplied: appliedIds.add,
      );
      check(doneA).isA<Ok<bool>>().has('value', (Ok<bool> r) => r.value).isTrue;
      check(repo.snapshot.value.statusOn(scheduledA.id, today))
          .equals(HabitTodayStatus.completed);
      check(repo.snapshot.value.isSkippedOn(scheduledA.id, today)).isFalse;

      // Unscheduled / archived / missing habits safely return Ok(false).
      for (final String ignoredId in <String>[
        unscheduledTue.id,
        archived.id,
        'hab_missing_skip',
      ]) {
        final Result<bool> res = await applyHabitNotificationAction(
          payload: ignoredId,
          actionId: kNotificationActionSkipToday,
          responseType: NotificationResponseType.selectedNotificationAction,
          repository: repo,
          clock: () => now,
          onActionApplied: appliedIds.add,
        );
        check(res)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;
      }
      check(appliedIds).deepEquals(<String>[scheduledA.id, scheduledA.id]);

      // Rapid concurrent background Mark done + Skip over delayed storage
      // serialize cleanly without lost updates.
      final List<Result<bool>> batch = await Future.wait<Result<bool>>(
        <Future<Result<bool>>>[
          enqueueBackgroundNotificationAction(
            response: NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: kNotificationActionSkipToday,
              payload: scheduledA.id,
            ),
            repositoryFactory: () =>
                LocalHabitRepository(storage: delayedStorage, clock: () => now),
            clock: () => now,
          ),
          enqueueBackgroundNotificationAction(
            response: NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: kNotificationActionMarkDone,
              payload: scheduledB.id,
            ),
            repositoryFactory: () =>
                LocalHabitRepository(storage: delayedStorage, clock: () => now),
            clock: () => now,
          ),
        ],
      );
      check(batch[0])
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;
      check(batch[1])
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;

      final LocalHabitRepository verifier = LocalHabitRepository(
        storage: rawStorage,
        clock: () => now,
      );
      addTearDown(verifier.dispose);
      check(await verifier.load()).isA<Ok<HabitStoreSnapshot>>();
      check(verifier.snapshot.value.statusOn(scheduledA.id, today))
          .equals(HabitTodayStatus.skipped);
      check(verifier.snapshot.value.statusOn(scheduledB.id, today))
          .equals(HabitTodayStatus.completed);
    });
  });

  group('Android bridge & iOS 64-slot FlutterLocalNotificationService', () {
    test('Android routes via AndroidReminderBridge, cancels legacy plugin once '
        'on init, forwards cold-start tap & live callbacks, and handles exact '
        'alarm + pending native actions', () async {
      final _FakeFlutterLocalNotificationsPlugin plugin =
          _FakeFlutterLocalNotificationsPlugin();
      // Seed a legacy pre-upgrade pending trigger to verify one-time purge.
      plugin.pendingById[999] = const PendingNotificationRequest(
        999,
        'Legacy',
        'Old body',
        'hab_legacy',
      );
      final FakeAndroidReminderBridge bridge = FakeAndroidReminderBridge(
        initialTapHabitId: 'hab_cold_tap',
        exactAlarmGranted: false,
        exactAlarmAfterRequest: true,
        initialPendingActions: <PendingNativeReminderAction>[
          const PendingNativeReminderAction(
            id: 'act_1',
            habitId: 'hab_a',
            actionId: kNotificationActionMarkDone,
            date: LocalDate(year: 2026, month: 12, day: 7),
            recordedAtEpochMs: 1796648400000,
          ),
        ],
      );
      final DateTime fixedNow = DateTime(2026, 12, 7, 7, 30);
      final FlutterLocalNotificationService service =
          FlutterLocalNotificationService(
            plugin: plugin,
            androidBridge: bridge,
            clock: () => fixedNow,
            platformOverride: TargetPlatform.android,
            timezoneProvider: () async => 'UTC',
            permissionStatusProvider: () async =>
                NotificationPermissionStatus.granted,
          );

      final List<String> taps = <String>[];
      int pendingCallbackCount = 0;
      check(
        await service.initialize(
          onNotificationTap: taps.add,
          onPendingNativeActions: () => pendingCallbackCount += 1,
        ),
      ).isA<Ok<void>>();

      // Purges legacy flutter_local_notifications triggers when present.
      check(plugin.cancelAllCallCount).equals(1);
      check(bridge.initializeCallCount).equals(1);
      check(taps).deepEquals(<String>['hab_cold_tap']);

      // Re-initializing when no legacy pending requests exist does NOT call
      // cancelAll (so live native notifications stay intact on cold start).
      await service.initialize(
        onNotificationTap: taps.add,
        onPendingNativeActions: () => pendingCallbackCount += 1,
      );
      check(plugin.cancelAllCallCount).equals(1);

      // Exact alarm permission check & request.
      check(await service.getExactAlarmPermissionStatus())
          .equals(ExactAlarmPermissionStatus.denied);
      check(await service.requestExactAlarmPermission())
          .equals(ExactAlarmPermissionStatus.granted);
      check(bridge.requestExactAlarmCallCount).equals(1);

      // syncHabit with resolvedToday & rearmIfPastToday forwards cleanly.
      final Habit habitA = _habitWithReminder(
        id: 'hab_a',
        schedule: const HabitSchedule.daily(),
      );
      final NotificationSyncOutcome syncRes = await service.syncHabit(
        habitA,
        isResolvedToday: true,
      );
      check(syncRes.hasWarning).isFalse;
      check(syncRes.scheduledTriggerCount).equals(1);
      check(syncRes.exactAlarmStatus)
          .equals(ExactAlarmPermissionStatus.granted);
      check(bridge.syncHistory.last.resolvedDateIso).equals('2026-12-07');
      check(bridge.syncHistory.last.rearmIfPastToday).isFalse;

      await service.syncHabit(
        habitA,
        isResolvedToday: false,
        rearmIfPastToday: true,
      );
      check(bridge.syncHistory.last.resolvedDateIso).isNull;
      check(bridge.syncHistory.last.rearmIfPastToday).isTrue;

      // reconcileAll forwards active reminder habits and resolvedTodayHabitIds.
      final NotificationSyncOutcome recRes = await service.reconcileAll(
        <Habit>[habitA],
        resolvedTodayHabitIds: const <String>{'hab_a'},
      );
      check(recRes.scheduledTriggerCount).equals(1);
      check(bridge.syncedHabits['hab_a']?['resolvedDateIso'])
          .equals('2026-12-07');

      // cancelHabit forwards to bridge.
      check(await service.cancelHabit('hab_a')).isA<Ok<void>>();
      check(bridge.cancelledHabitIds).contains('hab_a');

      // Pending native actions peek + live notification + acknowledge.
      final List<PendingNativeReminderAction> pending = await service
          .getPendingNativeActions();
      check(pending.length).equals(1);
      check(pending.first.id).equals('act_1');

      bridge.enqueuePendingAction(
        const PendingNativeReminderAction(
          id: 'act_2',
          habitId: 'hab_b',
          actionId: kNotificationActionSkipToday,
          date: LocalDate(year: 2026, month: 12, day: 7),
          recordedAtEpochMs: 1796648500000,
        ),
        notifyLive: true,
      );
      check(pendingCallbackCount).equals(1);

      check(
        await service.acknowledgePendingNativeActions(const <String>['act_1']),
      ).isA<Ok<void>>();
      check(bridge.acknowledgedActionIds).contains('act_1');
      check((await service.getPendingNativeActions()).length).equals(1);
    });

    test('iOS caps scheduled triggers at <= 64, persists and self-heals '
        'dh_v1_ios_reminder_snoozes, and cancels remaining nudges on resolve', () async {
      final _FakeFlutterLocalNotificationsPlugin plugin =
          _FakeFlutterLocalNotificationsPlugin();
      final _FakeSharedPrefs prefs = _FakeSharedPrefs();
      final DateTime fixedNow = DateTime.utc(2026, 12, 7, 7, 30);
      final FlutterLocalNotificationService service =
          FlutterLocalNotificationService(
            plugin: plugin,
            iosSnoozeStore: IosReminderSnoozeStore(preferences: prefs),
            clock: () => fixedNow,
            platformOverride: TargetPlatform.iOS,
            timezoneProvider: () async => 'UTC',
            permissionStatusProvider: () async =>
                NotificationPermissionStatus.granted,
          );

      // Exact alarms are always notApplicable on iOS.
      check(await service.getExactAlarmPermissionStatus())
          .equals(ExactAlarmPermissionStatus.notApplicable);
      check(await service.requestExactAlarmPermission())
          .equals(ExactAlarmPermissionStatus.notApplicable);

      final Habit h1 = _habitWithReminder(
        id: 'hab_ios_1',
        schedule: const HabitSchedule.daily(),
        reminder: const HabitReminder(hour: 8, minute: 0),
      );
      final Habit h2 = _habitWithReminder(
        id: 'hab_ios_2',
        schedule: const HabitSchedule.daily(),
        reminder: const HabitReminder(hour: 8, minute: 0),
      );

      final NotificationSyncOutcome rec = await service.reconcileAll(<Habit>[
        h1,
        h2,
      ]);
      check(rec.hasWarning).isFalse;
      check(rec.scheduledTriggerCount)
          .isLessOrEqual(kIosMaxPendingNotifications);
      check(plugin.pendingById.length).equals(kIosMaxPendingNotifications);

      // Resolving h1 cancels all its today nudges and leaves only tomorrow base.
      await service.syncHabit(h1, isResolvedToday: true);
      final List<PendingNotificationRequest> h1Remaining = plugin
          .pendingById
          .values
          .where((PendingNotificationRequest r) => r.payload == h1.id)
          .toList();
      check(h1Remaining.length).equals(1);

      // Snoozing h2 writes dh_v1_ios_reminder_snoozes and reschedules within cap.
      check(await service.snoozeHabit(h2)).isA<Ok<void>>();
      check(prefs.store.containsKey(kIosReminderSnoozesStorageKey)).isTrue;
      check(plugin.pendingById.length)
          .isLessOrEqual(kIosMaxPendingNotifications);

      // Injecting corrupted snooze bytes self-heals silently without throwing.
      prefs.store[kIosReminderSnoozesStorageKey] = '{not-valid-json';
      final NotificationSyncOutcome healed = await service.reconcileAll(<Habit>[
        h2,
      ]);
      check(healed.hasWarning).isFalse;
      check(plugin.pendingById.length).equals(kIosMaxPendingNotifications);

      // Already-delivered (active, non-pending) iOS notification is cancelled
      // when resolved via syncHabit(..., isResolvedToday: true) or cancelHabit.
      final int deliveredId1 = 777001;
      plugin.activeById[deliveredId1] = ActiveNotification(
        id: deliveredId1,
        title: h1.title,
        body: kDefaultNudgeReminderBody,
        payload: h1.id,
      );
      await service.syncHabit(h1, isResolvedToday: true);
      check(plugin.activeById.containsKey(deliveredId1)).isFalse;

      final int deliveredId2 = 777002;
      plugin.activeById[deliveredId2] = ActiveNotification(
        id: deliveredId2,
        title: h2.title,
        body: kDefaultNudgeReminderBody,
        payload: h2.id,
      );
      await service.cancelHabit(h2.id);
      check(plugin.activeById.containsKey(deliveredId2)).isFalse;
    });

    test(
      'enqueueBackgroundNotificationAction invokes onSyncIosReminder for '
      'Snooze, Done, and Skipped while ignoring habits without reminders',
      () async {
        final DateTime now = DateTime(2026, 6, 15, 8, 5);
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => now,
        );
        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        late final Habit withReminder;
        late final Habit withoutReminder;
        try {
          await seedRepo.load();
          withReminder = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Morning meds',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          ) as Ok<Habit>).value;
          withoutReminder = (await seedRepo.createHabit(
            const HabitDraft(title: 'Drink water'),
          ) as Ok<Habit>).value;
        } finally {
          seedRepo.dispose();
        }

        final List<(String, String)> synced = <(String, String)>[];

        // Snooze on active reminder habit invokes onSyncIosReminder without resolving.
        final Result<bool> snoozeOk = await enqueueBackgroundNotificationAction(
          response: NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionSnooze,
            payload: withReminder.id,
          ),
          repositoryFactory: () =>
              LocalHabitRepository(storage: storage, clock: () => now),
          clock: () => now,
          onSyncIosReminder: (Habit h, String actionId) async {
            synced.add((h.id, actionId));
          },
        );
        check(snoozeOk)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
        check(synced).deepEquals(<(String, String)>[
          (withReminder.id, kNotificationActionSnooze),
        ]);

        // Snooze on habit without reminder returns Ok(false) and skips sync.
        final Result<bool> snoozeNoReminder =
            await enqueueBackgroundNotificationAction(
              response: NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotificationAction,
                actionId: kNotificationActionSnooze,
                payload: withoutReminder.id,
              ),
              repositoryFactory: () =>
                  LocalHabitRepository(storage: storage, clock: () => now),
              clock: () => now,
              onSyncIosReminder: (Habit h, String actionId) async {
                synced.add((h.id, actionId));
              },
            );
        check(snoozeNoReminder)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;
        check(synced.length).equals(1);

        // Done and Skipped actions invoke onSyncIosReminder after persistence.
        for (final String actionId in const <String>[
          kNotificationActionSkipToday,
          kNotificationActionMarkDone,
        ]) {
          final Result<bool> res = await enqueueBackgroundNotificationAction(
            response: NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: actionId,
              payload: withReminder.id,
            ),
            repositoryFactory: () =>
                LocalHabitRepository(storage: storage, clock: () => now),
            clock: () => now,
            onSyncIosReminder: (Habit h, String id) async {
              synced.add((h.id, id));
            },
          );
          check(res)
              .isA<Ok<bool>>()
              .has('value', (Ok<bool> r) => r.value)
              .isTrue;
        }
        check(synced).deepEquals(<(String, String)>[
          (withReminder.id, kNotificationActionSnooze),
          (withReminder.id, kNotificationActionSkipToday),
          (withReminder.id, kNotificationActionMarkDone),
        ]);
      },
    );

    test(
      'enqueueBackgroundNotificationAction invokes onSyncIosEndOfDay on Done '
      'and Skipped when enabled, re-syncs iOS EoD when last habit resolves, '
      'isolates errors, and skips Snooze or disabled EoD',
      () async {
        final DateTime now = DateTime.utc(2026, 12, 7, 8, 5);
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => now,
        );
        final _FakeFlutterLocalNotificationsPlugin plugin =
            _FakeFlutterLocalNotificationsPlugin();
        final FlutterLocalNotificationService iosService =
            FlutterLocalNotificationService(
              plugin: plugin,
              iosSnoozeStore: IosReminderSnoozeStore(
                preferences: _FakeSharedPrefs(),
              ),
              platformOverride: TargetPlatform.iOS,
              timezoneProvider: () async => 'UTC',
              permissionStatusProvider: () async =>
                  NotificationPermissionStatus.granted,
              clock: () => now,
            );
        await iosService.initialize();

        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        late final Habit habitWithReminder;
        late final Habit habitNoReminder;
        const HabitReminder eodReminder = HabitReminder(hour: 20, minute: 0);
        try {
          await seedRepo.load();
          habitWithReminder = (await seedRepo.createHabit(
            const HabitDraft(
              title: 'Morning stretch',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          ) as Ok<Habit>).value;
          habitNoReminder = (await seedRepo.createHabit(
            const HabitDraft(title: 'Evening journal'),
          ) as Ok<Habit>).value;
          await seedRepo.updateSettings(
            const HabitSettings(endOfDayReminder: eodReminder),
          );
        } finally {
          seedRepo.dispose();
        }

        // Seed today's EoD repeating slot before resolving habits.
        await iosService.syncEndOfDayReminder(
          eodReminder,
          activeHabits: <Habit>[habitWithReminder, habitNoReminder],
        );
        check(plugin.matchComponentsById[kEndOfDayNotificationId])
            .equals(DateTimeComponents.time);
        check(plugin.scheduledDateById[kEndOfDayNotificationId]?.day).equals(7);

        int eodSyncCount = 0;

        // 1. Snooze must NOT invoke onSyncIosEndOfDay.
        final Result<bool> snoozeResult =
            await enqueueBackgroundNotificationAction(
              response: NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotificationAction,
                actionId: kNotificationActionSnooze,
                payload: habitWithReminder.id,
              ),
              repositoryFactory: () =>
                  LocalHabitRepository(storage: storage, clock: () => now),
              clock: () => now,
              onSyncIosEndOfDay: (_) async {
                eodSyncCount += 1;
              },
            );
        check(snoozeResult)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
        check(eodSyncCount).equals(0);

        // 2. Resolving first habit via Skipped keeps EoD scheduled for today
        // because habitNoReminder (with reminder: null) is still pending.
        final LocalDate today = LocalDate.fromDateTime(now);
        final Result<bool> skipFirst =
            await enqueueBackgroundNotificationAction(
              response: NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotificationAction,
                actionId: kNotificationActionSkipToday,
                payload: habitWithReminder.id,
              ),
              repositoryFactory: () =>
                  LocalHabitRepository(storage: storage, clock: () => now),
              clock: () => now,
              onSyncIosEndOfDay: (HabitStoreSnapshot snap) async {
                eodSyncCount += 1;
                final Set<String> resolvedIds = <String>{
                  for (final Habit h in snap.activeHabits)
                    if (snap.statusOn(h.id, today) != HabitTodayStatus.pending)
                      h.id,
                };
                await iosService.syncEndOfDayReminder(
                  snap.settings.endOfDayReminder,
                  activeHabits: snap.activeHabits,
                  resolvedTodayHabitIds: resolvedIds,
                );
              },
            );
        check(skipFirst)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
        check(eodSyncCount).equals(1);
        check(plugin.scheduledDateById[kEndOfDayNotificationId]?.day).equals(7);
        check(plugin.matchComponentsById[kEndOfDayNotificationId])
            .equals(DateTimeComponents.time);

        // 3. Resolving last pending habit via Done re-syncs iOS EoD to a
        // one-shot tomorrow trigger without DateTimeComponents.time.
        final Result<bool> doneLast = await enqueueBackgroundNotificationAction(
          response: NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionMarkDone,
            payload: habitNoReminder.id,
          ),
          repositoryFactory: () =>
              LocalHabitRepository(storage: storage, clock: () => now),
          clock: () => now,
          onSyncIosEndOfDay: (HabitStoreSnapshot snap) async {
            eodSyncCount += 1;
            final Set<String> resolvedIds = <String>{
              for (final Habit h in snap.activeHabits)
                if (snap.statusOn(h.id, today) != HabitTodayStatus.pending)
                  h.id,
            };
            await iosService.syncEndOfDayReminder(
              snap.settings.endOfDayReminder,
              activeHabits: snap.activeHabits,
              resolvedTodayHabitIds: resolvedIds,
            );
          },
        );
        check(doneLast)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
        check(eodSyncCount).equals(2);
        check(plugin.scheduledDateById[kEndOfDayNotificationId]?.day).equals(8);
        check(plugin.matchComponentsById[kEndOfDayNotificationId]).isNull;

        // 4. Throwing inside onSyncIosEndOfDay is isolated from the DB write.
        final LocalHabitRepository resetRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        try {
          await resetRepo.load();
          await resetRepo.setCompletion(
            habitId: habitNoReminder.id,
            date: today,
            isCompleted: false,
          );
        } finally {
          resetRepo.dispose();
        }

        final Result<bool> isolatedError =
            await enqueueBackgroundNotificationAction(
              response: NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotificationAction,
                actionId: kNotificationActionMarkDone,
                payload: habitNoReminder.id,
              ),
              repositoryFactory: () =>
                  LocalHabitRepository(storage: storage, clock: () => now),
              clock: () => now,
              onSyncIosEndOfDay: (_) async {
                throw StateError('Simulated iOS EoD sync failure');
              },
            );
        check(isolatedError)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;

        // 5. Disabled endOfDayReminder skips onSyncIosEndOfDay.
        final LocalHabitRepository disableRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        try {
          await disableRepo.load();
          await disableRepo.setCompletion(
            habitId: habitNoReminder.id,
            date: today,
            isCompleted: false,
          );
          await disableRepo.updateSettings(const HabitSettings());
        } finally {
          disableRepo.dispose();
        }

        int callsAfterDisable = 0;
        final Result<bool> disabledRes =
            await enqueueBackgroundNotificationAction(
              response: NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotificationAction,
                actionId: kNotificationActionMarkDone,
                payload: habitNoReminder.id,
              ),
              repositoryFactory: () =>
                  LocalHabitRepository(storage: storage, clock: () => now),
              clock: () => now,
              onSyncIosEndOfDay: (_) async {
                callsAfterDisable += 1;
              },
            );
        check(disabledRes)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;
        check(callsAfterDisable).equals(0);
      },
    );

    test(
      'MethodChannelAndroidReminderBridge validates wire payloads, parses '
      'pending actions strictly, and routes native callbacks safely',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        const MethodChannel channel = MethodChannel(
          kAndroidReminderChannelName,
        );
        final List<MethodCall> recordedCalls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (MethodCall call) async {
              recordedCalls.add(call);
              return switch (call.method) {
                'initialize' => <String, Object?>{
                  'initialTapHabitId': 'hab_cold_1',
                  'exactAlarmGranted': true,
                },
                'getExactAlarmPermissionStatus' => false,
                'requestExactAlarmPermission' => true,
                'syncHabit' => <String, Object?>{
                  'scheduledCount': 1,
                  'exactAlarmGranted': true,
                },
                'reconcileAll' => <String, Object?>{
                  'scheduledCount': 2,
                  'exactAlarmGranted': false,
                },
                'getPendingActions' => <Object?>[
                  // Valid mark_done action
                  <String, Object?>{
                    'id': 'act_valid_1',
                    'habitId': 'hab_1',
                    'action': kNotificationActionMarkDone,
                    'dateIso': '2026-12-07',
                    'recordedAtEpochMs': 1796648400000,
                  },
                  // Valid skip_today action
                  <String, Object?>{
                    'id': 'act_valid_2',
                    'habitId': 'hab_2',
                    'action': kNotificationActionSkipToday,
                    'dateIso': '2026-12-07',
                    'recordedAtEpochMs': 1796648500000,
                  },
                  // Invalid habitId -> dropped
                  <String, Object?>{
                    'id': 'act_bad_habit',
                    'habitId': '../evil',
                    'action': kNotificationActionMarkDone,
                    'dateIso': '2026-12-07',
                    'recordedAtEpochMs': 1796648500000,
                  },
                  // Unknown action -> dropped
                  <String, Object?>{
                    'id': 'act_bad_action',
                    'habitId': 'hab_1',
                    'action': 'snooze_30m',
                    'dateIso': '2026-12-07',
                    'recordedAtEpochMs': 1796648500000,
                  },
                  // Pre-2000 date -> dropped
                  <String, Object?>{
                    'id': 'act_bad_date',
                    'habitId': 'hab_1',
                    'action': kNotificationActionMarkDone,
                    'dateIso': '1999-12-31',
                    'recordedAtEpochMs': 1796648500000,
                  },
                  // Non-positive timestamp -> dropped
                  <String, Object?>{
                    'id': 'act_bad_ts',
                    'habitId': 'hab_1',
                    'action': kNotificationActionMarkDone,
                    'dateIso': '2026-12-07',
                    'recordedAtEpochMs': 0,
                  },
                ],
                _ => null,
              };
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final MethodChannelAndroidReminderBridge bridge =
            MethodChannelAndroidReminderBridge(channel: channel);
        final List<String> taps = <String>[];
        int pendingSignals = 0;

        final AndroidReminderInitResult init = await bridge.initialize(
          onNotificationTap: taps.add,
          onPendingNativeActions: () => pendingSignals += 1,
        );
        check(init.initialTapHabitId).equals('hab_cold_1');
        check(init.exactAlarmGranted).isTrue;

        check(await bridge.getExactAlarmPermissionStatus()).isFalse;
        check(await bridge.requestExactAlarmPermission()).isTrue;

        final AndroidReminderSyncResult sync = await bridge.syncHabit(
          habitPayload: const <String, Object?>{'id': 'hab_1'},
          notificationsAllowed: true,
          rearmIfPastToday: true,
          nowEpochMs: 1796648400000,
        );
        check(sync.scheduledCount).equals(1);
        check(sync.exactAlarmGranted).isTrue;
        final Map<Object?, Object?> syncArgs =
            recordedCalls.last.arguments as Map<Object?, Object?>;
        check(syncArgs['notificationsAllowed']).equals(true);
        check(syncArgs['rearmIfPastToday']).equals(true);
        check(syncArgs['nowEpochMs']).equals(1796648400000);

        await bridge.cancelHabit('hab_1');
        check(
          (recordedCalls.last.arguments as Map<Object?, Object?>)['habitId'],
        ).equals('hab_1');

        final AndroidReminderSyncResult rec = await bridge.reconcileAll(
          habitPayloads: const <Map<String, Object?>>[
            <String, Object?>{'id': 'hab_1'},
            <String, Object?>{'id': 'hab_2'},
          ],
          notificationsAllowed: true,
          nowEpochMs: 1796648400000,
        );
        check(rec.scheduledCount).equals(2);
        check(rec.exactAlarmGranted).isFalse;

        final List<PendingNativeReminderAction> pending = await bridge
            .getPendingActions();
        check(pending.length).equals(2);
        check(pending[0].id).equals('act_valid_1');
        check(pending[1].id).equals('act_valid_2');

        // Empty ack list is a no-op; non-empty list sends actionIds.
        final int callsBeforeEmptyAck = recordedCalls.length;
        await bridge.acknowledgePendingActions(const <String>[]);
        check(recordedCalls.length).equals(callsBeforeEmptyAck);
        await bridge.acknowledgePendingActions(const <String>['act_valid_1']);
        check(recordedCalls.last.method).equals('acknowledgePendingActions');

        // Native -> Dart callbacks validate habitId and isolate failures.
        const StandardMethodCodec codec = StandardMethodCodec();
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              kAndroidReminderChannelName,
              codec.encodeMethodCall(
                const MethodCall('onNotificationTap', <String, Object?>{
                  'habitId': '../bad',
                }),
              ),
              (_) {},
            );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              kAndroidReminderChannelName,
              codec.encodeMethodCall(
                const MethodCall('onNotificationTap', <String, Object?>{
                  'habitId': 'hab_live_tap',
                }),
              ),
              (_) {},
            );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              kAndroidReminderChannelName,
              codec.encodeMethodCall(
                const MethodCall('onPendingNativeActions', <String, Object?>{}),
              ),
              (_) {},
            );
        check(taps).deepEquals(<String>['hab_live_tap']);
        check(pendingSignals).equals(1);
      },
    );
  });

  group('End-of-day reminder notification contracts', () {
    test('buildEndOfDayNotificationDetails omits action buttons and iOS '
        'categoryIdentifier on high-importance channel v2', () {
      final NotificationDetails details = buildEndOfDayNotificationDetails();
      final AndroidNotificationDetails? android = details.android;
      final DarwinNotificationDetails? ios = details.iOS;

      check(android).isNotNull();
      check(android!.channelId).equals(kHabitReminderChannelId);
      check(android.importance).equals(Importance.high);
      check(android.priority).equals(Priority.high);
      check(android.enableVibration).isTrue;
      check(android.onlyAlertOnce).isFalse;
      check(android.actions).isNull;

      check(ios).isNotNull();
      check(ios!.categoryIdentifier).isNull;
      check(ios.presentAlert).equals(true);
      check(ios.presentBanner).equals(true);
      check(ios.presentSound).equals(true);
      check(ios.presentList).equals(true);
    });

    test('iOS syncEndOfDayReminder schedules conditionally, cancels on disable '
        'or zero active habits, respects 64-slot cap, and routes taps', () async {
      final _FakeFlutterLocalNotificationsPlugin plugin =
          _FakeFlutterLocalNotificationsPlugin();
      final _FakeSharedPrefs prefs = _FakeSharedPrefs();
      NotificationPermissionStatus permission =
          NotificationPermissionStatus.granted;
      final DateTime now = DateTime.utc(2026, 12, 7, 19, 0); // Monday

      final FlutterLocalNotificationService service =
          FlutterLocalNotificationService(
            plugin: plugin,
            iosSnoozeStore: IosReminderSnoozeStore(preferences: prefs),
            platformOverride: TargetPlatform.iOS,
            timezoneProvider: () async => 'UTC',
            permissionStatusProvider: () async => permission,
            clock: () => now,
          );

      final List<String> habitTaps = <String>[];
      int eodTaps = 0;
      check(
        await service.initialize(
          onNotificationTap: habitTaps.add,
          onEndOfDayReminderTap: () => eodTaps += 1,
        ),
      ).isA<Ok<void>>();

      final Habit pendingDaily = _habitWithReminder(
        id: 'hab_pending',
        schedule: const HabitSchedule.daily(),
        reminder: null,
      );

      // 0. Zero active habits (or archived-only) schedules 0 EoD slots.
      final NotificationSyncOutcome emptyOutcome = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 30),
            activeHabits: <Habit>[
              _habitWithReminder(
                id: 'hab_archived',
                schedule: const HabitSchedule.daily(),
                isArchived: true,
              ),
            ],
          );
      check(emptyOutcome.permissionStatus)
          .equals(NotificationPermissionStatus.granted);
      check(emptyOutcome.scheduledTriggerCount).equals(0);
      check(plugin.pendingById.containsKey(kEndOfDayNotificationId)).isFalse;

      // 1. Enable end-of-day reminder at 20:30 with unresolved daily habit
      // (even when habit.reminder == null).
      final NotificationSyncOutcome enabledOutcome = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 30),
            activeHabits: <Habit>[pendingDaily],
          );
      check(enabledOutcome.permissionStatus)
          .equals(NotificationPermissionStatus.granted);
      check(enabledOutcome.scheduledTriggerCount).equals(1);
      check(enabledOutcome.warning).isNull;

      final PendingNotificationRequest? req =
          plugin.pendingById[kEndOfDayNotificationId];
      check(req).isNotNull();
      check(req!.title).equals(kEndOfDayReminderTitle);
      check(req.body).equals(kEndOfDayReminderBody);
      check(req.payload).equals(kEndOfDayReminderPayload);
      check(plugin.matchComponentsById[kEndOfDayNotificationId])
          .equals(DateTimeComponents.time);
      check(plugin.detailsById[kEndOfDayNotificationId]?.android?.actions)
          .isNull;
      check(
        plugin.detailsById[kEndOfDayNotificationId]?.iOS?.categoryIdentifier,
      ).isNull;
      final tz.TZDateTime? scheduledAt =
          plugin.scheduledDateById[kEndOfDayNotificationId];
      check(scheduledAt).isNotNull();
      check(scheduledAt!.hour).equals(20);
      check(scheduledAt.minute).equals(30);
      check(scheduledAt.day).equals(7);

      // 1b. All today's habits resolved before EoD -> schedules tomorrow one-shot
      // without DateTimeComponents.time so iOS never fires a rogue trigger today.
      final NotificationSyncOutcome allResolvedOutcome = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 30),
            activeHabits: <Habit>[pendingDaily],
            resolvedTodayHabitIds: <String>{pendingDaily.id},
          );
      check(allResolvedOutcome.scheduledTriggerCount).equals(1);
      check(plugin.scheduledDateById[kEndOfDayNotificationId]?.day).equals(8);
      check(plugin.matchComponentsById[kEndOfDayNotificationId]).isNull;

      // 1b-ii. Unresolving back to pending before EoD re-arms today's trigger.
      final NotificationSyncOutcome rearmedOutcome = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 30),
            activeHabits: <Habit>[pendingDaily],
            resolvedTodayHabitIds: const <String>{},
          );
      check(rearmedOutcome.scheduledTriggerCount).equals(1);
      check(plugin.scheduledDateById[kEndOfDayNotificationId]?.day).equals(7);
      check(plugin.matchComponentsById[kEndOfDayNotificationId])
          .equals(DateTimeComponents.time);

      // 1c. Specific-weekday habit NOT scheduled today (Monday = 1, habit is
      // Tuesday = 2) -> skips today with one-shot on next scheduled day (Tue 8).
      final Habit tuesdayHabit = _habitWithReminder(
        id: 'hab_tue',
        schedule: HabitSchedule.specificWeekdays(const <int>[2]),
        reminder: null,
      );
      final NotificationSyncOutcome weekdaySkippedOutcome = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 30),
            activeHabits: <Habit>[tuesdayHabit],
          );
      check(weekdaySkippedOutcome.scheduledTriggerCount).equals(1);
      check(plugin.scheduledDateById[kEndOfDayNotificationId]?.day).equals(8);
      check(plugin.matchComponentsById[kEndOfDayNotificationId]).isNull;

      // 2. Tap routing: selectedNotification triggers onEndOfDayReminderTap;
      // selectedNotificationAction is ignored; habit taps still work.
      service.handleNotificationResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: kNotificationActionMarkDone,
          payload: kEndOfDayReminderPayload,
        ),
      );
      check(eodTaps).equals(0);

      service.handleNotificationResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: kEndOfDayReminderPayload,
        ),
      );
      check(eodTaps).equals(1);
      check(habitTaps).isEmpty;

      service.handleNotificationResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'hab_1',
        ),
      );
      check(habitTaps).deepEquals(<String>['hab_1']);
      check(eodTaps).equals(1);

      // 3. Updating time when 64/64 pending (1 EOD + 63 habit slots) cancels
      // kEndOfDayNotificationId first and re-schedules cleanly.
      for (int i = 0; i < kIosMaxPendingNotifications - 1; i++) {
        final int id = 1000 + i;
        plugin.pendingById[id] = PendingNotificationRequest(
          id,
          'Habit $i',
          'Body',
          'hab_$i',
        );
      }
      check(plugin.pendingById.length).equals(kIosMaxPendingNotifications);
      final NotificationSyncOutcome updateAtCap = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 21, minute: 0),
            activeHabits: <Habit>[pendingDaily],
          );
      check(updateAtCap.scheduledTriggerCount).equals(1);
      check(plugin.scheduledDateById[kEndOfDayNotificationId]!.hour).equals(21);

      // 4. Disable cancels kEndOfDayNotificationId.
      final NotificationSyncOutcome disabled = await service
          .syncEndOfDayReminder(null);
      check(disabled.scheduledTriggerCount).equals(0);
      check(disabled.warning).isNull;
      check(plugin.pendingById.containsKey(kEndOfDayNotificationId)).isFalse;

      // 5. When 64 habit slots are already occupied, syncEndOfDayReminder returns 0
      // without exceeding the 64-slot iOS cap.
      plugin.pendingById[9999] = const PendingNotificationRequest(
        9999,
        'Extra habit',
        'Body',
        'hab_extra',
      );
      check(plugin.pendingById.length).equals(kIosMaxPendingNotifications);
      final NotificationSyncOutcome fullOutcome = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 0),
            activeHabits: <Habit>[pendingDaily],
          );
      check(fullOutcome.scheduledTriggerCount).equals(0);
      check(plugin.pendingById.length).equals(kIosMaxPendingNotifications);

      // 6. Permission denied returns warning and leaves slot cancelled.
      permission = NotificationPermissionStatus.denied;
      final NotificationSyncOutcome deniedOutcome = await service
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 0),
            activeHabits: <Habit>[pendingDaily],
          );
      check(deniedOutcome.scheduledTriggerCount).equals(0);
      check(deniedOutcome.warning?.code)
          .equals(DomainErrorCode.notificationPermissionDenied);
      check(plugin.pendingById.containsKey(kEndOfDayNotificationId)).isFalse;
    });

    test('iOS reconcileAll schedules 0 EoD slots for 0 active habits and '
        'reserves 1 slot when active habits exist', () async {
      final _FakeFlutterLocalNotificationsPlugin plugin =
          _FakeFlutterLocalNotificationsPlugin();
      final _FakeSharedPrefs prefs = _FakeSharedPrefs();
      final DateTime now = DateTime.utc(2026, 12, 7, 7, 0);

      final FlutterLocalNotificationService service =
          FlutterLocalNotificationService(
            plugin: plugin,
            iosSnoozeStore: IosReminderSnoozeStore(preferences: prefs),
            platformOverride: TargetPlatform.iOS,
            timezoneProvider: () async => 'UTC',
            permissionStatusProvider: () async =>
                NotificationPermissionStatus.granted,
            clock: () => now,
          );
      await service.initialize();

      // 1. With 0 active habits (or archived-only) and enabled EoD -> 0 slots.
      final NotificationSyncOutcome zeroHabits = await service.reconcileAll(
        <Habit>[
          _habitWithReminder(
            id: 'hab_archived',
            schedule: const HabitSchedule.daily(),
            isArchived: true,
          ),
        ],
        endOfDayReminder: const HabitReminder(hour: 20, minute: 0),
      );
      check(zeroHabits.scheduledTriggerCount).equals(0);
      check(plugin.pendingById.length).equals(0);
      check(plugin.pendingById.containsKey(kEndOfDayNotificationId)).isFalse;

      // 2. Active habit with reminder == null still reserves EoD slot.
      final Habit noReminderHabit = _habitWithReminder(
        id: 'hab_no_rem',
        schedule: const HabitSchedule.daily(),
        reminder: null,
      );
      final NotificationSyncOutcome noRemOutcome = await service.reconcileAll(
        <Habit>[noReminderHabit],
        endOfDayReminder: const HabitReminder(hour: 20, minute: 0),
      );
      check(noRemOutcome.scheduledTriggerCount).equals(1);
      check(plugin.pendingById.containsKey(kEndOfDayNotificationId)).isTrue;
      check(plugin.matchComponentsById[kEndOfDayNotificationId])
          .equals(DateTimeComponents.time);

      // 3. With a daily habit (which would otherwise consume all 64 slots via
      // nudges), end-of-day reserves 1 slot: 63 habit triggers + 1 end-of-day = 64.
      final Habit daily = _habitWithReminder(
        id: 'hab_daily',
        schedule: const HabitSchedule.daily(),
        reminder: const HabitReminder(hour: 8, minute: 0),
      );
      final NotificationSyncOutcome withHabit = await service.reconcileAll(
        <Habit>[daily],
        endOfDayReminder: const HabitReminder(hour: 20, minute: 0),
      );
      check(withHabit.scheduledTriggerCount)
          .equals(kIosMaxPendingNotifications);
      check(plugin.pendingById.length).equals(kIosMaxPendingNotifications);
      check(plugin.pendingById.containsKey(kEndOfDayNotificationId)).isTrue;
      check(
        plugin.pendingById.values
            .where((PendingNotificationRequest r) => r.payload == 'hab_daily')
            .length,
      ).equals(kIosMaxPendingNotifications - 1);

      // 4. When all active habits are resolved today, reconcileAll schedules
      // EoD for tomorrow as a one-shot without DateTimeComponents.time.
      final NotificationSyncOutcome resolvedToday = await service.reconcileAll(
        <Habit>[noReminderHabit],
        resolvedTodayHabitIds: <String>{noReminderHabit.id},
        endOfDayReminder: const HabitReminder(hour: 20, minute: 0),
      );
      check(resolvedToday.scheduledTriggerCount).equals(1);
      check(plugin.scheduledDateById[kEndOfDayNotificationId]?.day).equals(8);
      check(plugin.matchComponentsById[kEndOfDayNotificationId]).isNull;
    });

    test('Android FlutterLocalNotificationService & MethodChannelAndroidReminderBridge '
        'sync, reconcile, pass eodHabits payloads, and route end-of-day taps', () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      // 1. MethodChannelAndroidReminderBridge end-of-day wire contract.
      const MethodChannel channel = MethodChannel(kAndroidReminderChannelName);
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            return switch (call.method) {
              'initialize' => <String, Object?>{
                'initialTapHabitId': null,
                'initialTapEndOfDay': true,
                'exactAlarmGranted': true,
              },
              'syncEndOfDayReminder' => <String, Object?>{
                'scheduledCount': 1,
                'exactAlarmGranted': true,
              },
              'reconcileAll' => <String, Object?>{
                'scheduledCount': 2,
                'exactAlarmGranted': true,
              },
              _ => null,
            };
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final MethodChannelAndroidReminderBridge channelBridge =
          MethodChannelAndroidReminderBridge(channel: channel);
      int bridgeEodTaps = 0;
      final AndroidReminderInitResult init = await channelBridge.initialize(
        onEndOfDayReminderTap: () => bridgeEodTaps += 1,
      );
      check(init.initialTapEndOfDay).isTrue;
      check(init.initialTapHabitId).isNull;

      const List<Map<String, Object?>> sampleEodHabits = <Map<String, Object?>>[
        <String, Object?>{
          'id': 'hab_1',
          'weekdays': <int>[],
          'resolvedDateIso': null,
        },
      ];
      final AndroidReminderSyncResult syncRes = await channelBridge
          .syncEndOfDayReminder(
            endOfDayPayload: const <String, Object?>{'hour': 20, 'minute': 0},
            eodHabitPayloads: sampleEodHabits,
            notificationsAllowed: true,
            nowEpochMs: 1796648400000,
          );
      check(syncRes.scheduledCount).equals(1);
      check(calls.last.method).equals('syncEndOfDayReminder');
      final Map<Object?, Object?> syncArgs =
          calls.last.arguments as Map<Object?, Object?>;
      check(syncArgs['endOfDayReminder']).isNotNull();
      check(syncArgs['eodHabits'])
          .isA<List<Object?>>()
          .deepEquals(sampleEodHabits);

      await channelBridge.syncEndOfDayReminder(
        endOfDayPayload: null,
        notificationsAllowed: true,
        nowEpochMs: 1796648400000,
      );
      final Map<Object?, Object?> clearedSyncArgs =
          calls.last.arguments as Map<Object?, Object?>;
      check(clearedSyncArgs['endOfDayReminder']).isNull;
      check(clearedSyncArgs['eodHabits'])
          .isA<List<Object?>>()
          .deepEquals(const <Map<String, Object?>>[]);

      await channelBridge.reconcileAll(
        habitPayloads: const <Map<String, Object?>>[],
        endOfDayPayload: const <String, Object?>{'hour': 21, 'minute': 15},
        eodHabitPayloads: sampleEodHabits,
        notificationsAllowed: true,
        nowEpochMs: 1796648400000,
      );
      final Map<Object?, Object?> reconcileArgs =
          calls.last.arguments as Map<Object?, Object?>;
      check(reconcileArgs['endOfDayReminder']).isNotNull();
      check(reconcileArgs['eodHabits'])
          .isA<List<Object?>>()
          .deepEquals(sampleEodHabits);

      await channelBridge.reconcileAll(
        habitPayloads: const <Map<String, Object?>>[],
        endOfDayPayload: null,
        notificationsAllowed: true,
        nowEpochMs: 1796648400000,
      );
      final Map<Object?, Object?> clearedReconcileArgs =
          calls.last.arguments as Map<Object?, Object?>;
      check(clearedReconcileArgs.containsKey('endOfDayReminder')).isTrue;
      check(clearedReconcileArgs['endOfDayReminder']).isNull;
      check(clearedReconcileArgs['eodHabits'])
          .isA<List<Object?>>()
          .deepEquals(const <Map<String, Object?>>[]);

      const StandardMethodCodec codec = StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            kAndroidReminderChannelName,
            codec.encodeMethodCall(
              const MethodCall('onEndOfDayReminderTap', <String, Object?>{}),
            ),
            (_) {},
          );
      check(bridgeEodTaps).equals(1);

      // 2. FlutterLocalNotificationService on Android via FakeAndroidReminderBridge.
      final FakeAndroidReminderBridge fakeBridge = FakeAndroidReminderBridge(
        initialTapEndOfDay: true,
        exactAlarmGranted: true,
      );
      final FlutterLocalNotificationService androidService =
          FlutterLocalNotificationService(
            plugin: _FakeFlutterLocalNotificationsPlugin(),
            androidBridge: fakeBridge,
            iosSnoozeStore: IosReminderSnoozeStore(
              preferences: _FakeSharedPrefs(),
            ),
            platformOverride: TargetPlatform.android,
            timezoneProvider: () async => 'UTC',
            permissionStatusProvider: () async =>
                NotificationPermissionStatus.granted,
            clock: () => DateTime.utc(2026, 12, 7, 10, 0),
          );

      int serviceEodTaps = 0;
      check(
        await androidService.initialize(
          onEndOfDayReminderTap: () => serviceEodTaps += 1,
        ),
      ).isA<Ok<void>>();
      // Cold-start initialTapEndOfDay dispatched during initialize().
      check(serviceEodTaps).equals(1);

      fakeBridge.simulateEndOfDayReminderTap();
      check(serviceEodTaps).equals(2);

      // With 0 active habits, eodHabits is empty and FakeAndroidReminderBridge
      // reports scheduledCount == 0.
      final NotificationSyncOutcome androidEmptySync = await androidService
          .syncEndOfDayReminder(const HabitReminder(hour: 20, minute: 45));
      check(androidEmptySync.scheduledTriggerCount).equals(0);
      check(fakeBridge.eodHabits).isEmpty;

      // Active habits include reminder == null, weekdays, resolved status, and
      // exclude archived habits.
      final Habit noRemDaily = _habitWithReminder(
        id: 'hab_no_rem',
        schedule: const HabitSchedule.daily(),
        reminder: null,
      );
      final Habit weekdayResolved = _habitWithReminder(
        id: 'hab_weekday',
        schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
        reminder: const HabitReminder(hour: 9, minute: 0),
      );
      final Habit archived = _habitWithReminder(
        id: 'hab_archived',
        schedule: const HabitSchedule.daily(),
        isArchived: true,
      );

      final NotificationSyncOutcome androidSync = await androidService
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 45),
            activeHabits: <Habit>[noRemDaily, weekdayResolved, archived],
            resolvedTodayHabitIds: <String>{weekdayResolved.id},
          );
      check(androidSync.scheduledTriggerCount).equals(1);
      check(fakeBridge.endOfDayPayload)
          .isNotNull()
          .deepEquals(<String, Object?>{
            'hour': 20,
            'minute': 45,
            'title': kEndOfDayReminderTitle,
            'body': kEndOfDayReminderBody,
          });
      check(fakeBridge.eodHabits).deepEquals(<Map<String, Object?>>[
        <String, Object?>{
          'id': 'hab_no_rem',
          'weekdays': const <int>[],
          'resolvedDateIso': null,
        },
        <String, Object?>{
          'id': 'hab_weekday',
          'weekdays': <int>[1, 3, 5],
          'resolvedDateIso': '2026-12-07',
        },
      ]);

      final NotificationSyncOutcome androidReconcileEmpty = await androidService
          .reconcileAll(
            const <Habit>[],
            endOfDayReminder: const HabitReminder(hour: 21, minute: 0),
          );
      check(androidReconcileEmpty.scheduledTriggerCount).equals(0);
      check(fakeBridge.eodHabits).isEmpty;
      check(fakeBridge.endOfDayPayload?['hour']).equals(21);
      check(fakeBridge.endOfDayPayload?['minute']).equals(0);

      final NotificationSyncOutcome androidReconcileWithHabit =
          await androidService.reconcileAll(
            <Habit>[noRemDaily, archived],
            resolvedTodayHabitIds: const <String>{},
            endOfDayReminder: const HabitReminder(hour: 21, minute: 30),
          );
      check(androidReconcileWithHabit.scheduledTriggerCount).equals(1);
      check(fakeBridge.eodHabits).deepEquals(<Map<String, Object?>>[
        <String, Object?>{
          'id': 'hab_no_rem',
          'weekdays': const <int>[],
          'resolvedDateIso': null,
        },
      ]);

      await androidService.syncEndOfDayReminder(null);
      check(fakeBridge.endOfDayPayload).isNull;
      check(fakeBridge.eodHabits).isEmpty;

      // 3. Denied permission passes eodHabits but schedules 0 triggers and emits warning.
      final FlutterLocalNotificationService androidDeniedService =
          FlutterLocalNotificationService(
            plugin: _FakeFlutterLocalNotificationsPlugin(),
            androidBridge: fakeBridge,
            iosSnoozeStore: IosReminderSnoozeStore(
              preferences: _FakeSharedPrefs(),
            ),
            platformOverride: TargetPlatform.android,
            timezoneProvider: () async => 'UTC',
            permissionStatusProvider: () async =>
                NotificationPermissionStatus.denied,
            clock: () => DateTime.utc(2026, 12, 7, 10, 0),
          );
      final NotificationSyncOutcome deniedEod = await androidDeniedService
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 0),
            activeHabits: <Habit>[noRemDaily],
          );
      check(deniedEod.scheduledTriggerCount).equals(0);
      check(deniedEod.warning?.code)
          .equals(DomainErrorCode.notificationPermissionDenied);
      check(fakeBridge.eodHabits.length).equals(1);
    });

    test('FakeReminderNotificationService and UnsupportedReminderNotificationService '
        'implement conditional end-of-day contracts', () async {
      // 2026-12-07 is a Monday (ISO weekday 1).
      final DateTime now = DateTime.utc(2026, 12, 7, 18, 0);
      final FakeReminderNotificationService fake =
          FakeReminderNotificationService(clock: () => now);
      int fakeTaps = 0;
      await fake.initialize(onEndOfDayReminderTap: () => fakeTaps += 1);

      // 1. 0 active habits -> preserves endOfDayReminder, schedules 0 triggers.
      final NotificationSyncOutcome emptySync = await fake.syncEndOfDayReminder(
        const HabitReminder(hour: 20, minute: 15),
      );
      check(emptySync.scheduledTriggerCount).equals(0);
      check(fake.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 15));
      check(fake.syncEndOfDayCalls.length).equals(1);
      check(fake.syncEndOfDayEligibleCalls).deepEquals(<bool>[false]);
      check(fake.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      // 2. Unresolved active habit with reminder: null -> eligible & scheduled.
      final Habit pendingNoRem = _habitWithReminder(
        id: 'hab_pending_no_rem',
        schedule: const HabitSchedule.daily(),
        reminder: null,
      );
      final NotificationSyncOutcome eligibleSync = await fake
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 15),
            activeHabits: <Habit>[pendingNoRem],
          );
      check(eligibleSync.scheduledTriggerCount).equals(1);
      check(fake.syncEndOfDayEligibleCalls).deepEquals(<bool>[false, true]);
      check(fake.scheduledTriggers.containsKey(kEndOfDayNotificationId)).isTrue;

      fake.simulateEndOfDayReminderTap();
      check(fakeTaps).equals(1);

      // 3. All resolved today -> removes EoD trigger while keeping setting.
      final NotificationSyncOutcome allResolvedSync = await fake
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 15),
            activeHabits: <Habit>[pendingNoRem],
            resolvedTodayHabitIds: <String>{pendingNoRem.id},
          );
      check(allResolvedSync.scheduledTriggerCount).equals(0);
      check(fake.syncEndOfDayEligibleCalls)
          .deepEquals(<bool>[false, true, false]);
      check(fake.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 15));
      check(fake.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      // 4. Unscheduled weekday habit today (Tuesday = 2 on Monday Dec 7) -> 0.
      final Habit tuesdayHabit = _habitWithReminder(
        id: 'hab_tuesday',
        schedule: HabitSchedule.specificWeekdays(const <int>[2]),
        reminder: null,
      );
      final NotificationSyncOutcome unscheduledSync = await fake
          .syncEndOfDayReminder(
            const HabitReminder(hour: 20, minute: 15),
            activeHabits: <Habit>[tuesdayHabit],
          );
      check(unscheduledSync.scheduledTriggerCount).equals(0);
      check(fake.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      // 5. reconcileAll reflects unresolved active habits.
      await fake.reconcileAll(<Habit>[
        pendingNoRem,
      ], endOfDayReminder: const HabitReminder(hour: 22, minute: 0));
      check(fake.endOfDayReminder)
          .equals(const HabitReminder(hour: 22, minute: 0));
      check(fake.scheduledTriggers[kEndOfDayNotificationId]?.hour).equals(22);

      await fake.reconcileAll(
        <Habit>[pendingNoRem],
        resolvedTodayHabitIds: <String>{pendingNoRem.id},
        endOfDayReminder: const HabitReminder(hour: 22, minute: 0),
      );
      check(fake.endOfDayReminder)
          .equals(const HabitReminder(hour: 22, minute: 0));
      check(fake.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      await fake.syncEndOfDayReminder(null);
      check(fake.endOfDayReminder).isNull;
      check(fake.scheduledTriggers.containsKey(kEndOfDayNotificationId))
          .isFalse;

      final UnsupportedReminderNotificationService unsupported =
          UnsupportedReminderNotificationService();
      await unsupported.initialize(onEndOfDayReminderTap: () {});
      final NotificationSyncOutcome unsupportedNull = await unsupported
          .syncEndOfDayReminder(null);
      check(unsupportedNull.permissionStatus)
          .equals(NotificationPermissionStatus.unsupported);
      check(unsupportedNull.warning).isNull;

      final NotificationSyncOutcome unsupportedEnabled = await unsupported
          .syncEndOfDayReminder(const HabitReminder(hour: 20, minute: 0));
      check(unsupportedEnabled.warning?.code)
          .equals(DomainErrorCode.notificationUnsupportedPlatform);

      final NotificationSyncOutcome unsupportedReconcile = await unsupported
          .reconcileAll(
            const <Habit>[],
            endOfDayReminder: const HabitReminder(hour: 20, minute: 0),
          );
      check(unsupportedReconcile.warning?.code)
          .equals(DomainErrorCode.notificationUnsupportedPlatform);
    });
  });
}

final class _FakeSharedPrefs extends Fake implements SharedPreferencesAsync {
  final Map<String, Object> store = <String, Object>{};

  @override
  Future<String?> getString(String key) async => store[key] as String?;

  @override
  Future<void> setString(String key, String value) async {
    store[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    store.remove(key);
  }
}

final class _FakeFlutterLocalNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  int cancelAllCallCount = 0;
  final Map<int, PendingNotificationRequest> pendingById =
      <int, PendingNotificationRequest>{};
  final Map<int, ActiveNotification> activeById = <int, ActiveNotification>{};
  final Map<int, tz.TZDateTime> scheduledDateById = <int, tz.TZDateTime>{};
  final Map<int, NotificationDetails> detailsById =
      <int, NotificationDetails>{};
  final Map<int, DateTimeComponents?> matchComponentsById =
      <int, DateTimeComponents?>{};

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async => null;

  @override
  Future<void> cancelAll() async {
    cancelAllCallCount += 1;
    pendingById.clear();
    activeById.clear();
    scheduledDateById.clear();
    detailsById.clear();
    matchComponentsById.clear();
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    pendingById.remove(id);
    activeById.remove(id);
    scheduledDateById.remove(id);
    detailsById.remove(id);
    matchComponentsById.remove(id);
  }

  @override
  Future<List<PendingNotificationRequest>>
  pendingNotificationRequests() async => pendingById.values.toList();

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async =>
      activeById.values.toList();

  @override
  Future<void> zonedSchedule({
    required int id,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? title,
    String? body,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    pendingById[id] = PendingNotificationRequest(id, title, body, payload);
    scheduledDateById[id] = scheduledDate;
    detailsById[id] = notificationDetails;
    matchComponentsById[id] = matchDateTimeComponents;
  }
}

final class _AsyncDelayedLocalStorageService implements LocalStorageService {
  _AsyncDelayedLocalStorageService({required this._inner});

  final FakeLocalStorageService _inner;

  Future<void> _yieldAsync() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<Result<StorageEnvelope?>> readJson({required String key}) async {
    await _yieldAsync();
    return _inner.readJson(key: key);
  }

  @override
  Future<Result<void>> writeJson({
    required String key,
    required int schemaVersion,
    required Map<String, Object?> payload,
  }) async {
    await _yieldAsync();
    return _inner.writeJson(
      key: key,
      schemaVersion: schemaVersion,
      payload: payload,
    );
  }

  @override
  Future<Result<void>> delete({required String key}) async {
    await _yieldAsync();
    return _inner.delete(key: key);
  }

  @override
  Future<Result<Set<String>>> listKeys({String prefix = ''}) async {
    await _yieldAsync();
    return _inner.listKeys(prefix: prefix);
  }

  @override
  Future<Result<bool>> quarantineRawEntry({
    required String sourceKey,
    required String backupKey,
  }) async {
    await _yieldAsync();
    return _inner.quarantineRawEntry(
      sourceKey: sourceKey,
      backupKey: backupKey,
    );
  }
}
