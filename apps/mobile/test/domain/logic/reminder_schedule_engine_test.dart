import 'package:checks/checks.dart';
import 'package:daily_habits/domain/logic/habit_validator.dart';
import 'package:daily_habits/domain/logic/reminder_schedule_engine.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

int _utcWallClock({
  required LocalDate date,
  required int hour,
  required int minute,
}) => DateTime.utc(
  date.year,
  date.month,
  date.day,
  hour,
  minute,
).millisecondsSinceEpoch;

LocalDate _utcDateOf(int epochMs) {
  final DateTime dt = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true);
  return LocalDate(year: dt.year, month: dt.month, day: dt.day);
}

int _tzWallClock(
  tz.Location loc, {
  required LocalDate date,
  required int hour,
  required int minute,
}) => tz.TZDateTime(
  loc,
  date.year,
  date.month,
  date.day,
  hour,
  minute,
).millisecondsSinceEpoch;

LocalDate _tzDateOf(tz.Location loc, int epochMs) {
  final tz.TZDateTime dt = tz.TZDateTime.fromMillisecondsSinceEpoch(
    loc,
    epochMs,
  );
  return LocalDate(year: dt.year, month: dt.month, day: dt.day);
}

ReminderHabitRule _rule({
  String habitId = 'hab_meds',
  String title = 'Take morning medication',
  String note = '',
  int hour = 8,
  int minute = 0,
  HabitSchedule schedule = const HabitSchedule.daily(),
  String? resolvedDateIso,
  String? baseTriggeredDateIso,
  String? snoozedDateIso,
  int? snoozedUntilEpochMs,
  bool rearmIfPastToday = false,
}) => ReminderHabitRule(
  habitId: habitId,
  title: title,
  note: note,
  hour: hour,
  minute: minute,
  schedule: schedule,
  resolvedDateIso: resolvedDateIso,
  baseTriggeredDateIso: baseTriggeredDateIso,
  snoozedDateIso: snoozedDateIso,
  snoozedUntilEpochMs: snoozedUntilEpochMs,
  rearmIfPastToday: rearmIfPastToday,
);

void main() {
  setUpAll(() {
    tz_data.initializeTimeZones();
  });

  group('formatReminderNotificationBody', () {
    test('produces exact copy for initial, nudge, and postSnooze with and '
        'without custom note', () {
      check(
        formatReminderNotificationBody(
          note: '',
          kind: ReminderTriggerKind.initial,
        ),
      ).equals(kDefaultReminderBody);
      check(
        formatReminderNotificationBody(
          note: '  With water  ',
          kind: ReminderTriggerKind.initial,
        ),
      ).equals('With water');

      check(
        formatReminderNotificationBody(
          note: '',
          kind: ReminderTriggerKind.nudge,
        ),
      ).equals(kDefaultNudgeReminderBody);
      check(
        formatReminderNotificationBody(
          note: 'With water',
          kind: ReminderTriggerKind.nudge,
        ),
      ).equals('Still due · With water');

      check(
        formatReminderNotificationBody(
          note: '',
          kind: ReminderTriggerKind.postSnooze,
        ),
      ).equals(kDefaultPostSnoozeReminderBody);
      check(
        formatReminderNotificationBody(
          note: 'With water',
          kind: ReminderTriggerKind.postSnooze,
        ),
      ).equals('Snooze ended · With water');
    });

    test('ReminderTriggerKind wire round-trip rejects unknown values', () {
      for (final ReminderTriggerKind kind in ReminderTriggerKind.values) {
        check(ReminderTriggerKind.tryFromWire(kind.wireValue)).equals(kind);
      }
      check(ReminderTriggerKind.tryFromWire('unknown')).isNull;
      check(ReminderTriggerKind.tryFromWire(null)).isNull;
    });
  });

  group('computeNextAlarmTrigger', () {
    test('schedules today when before base time, waits until next scheduled '
        'day when saved after base time (rearmIfPastToday: false)', () {
      // 2026-12-07 is Monday (ISO weekday 1).
      final int morning730 = DateTime.utc(
        2026,
        12,
        7,
        7,
        30,
      ).millisecondsSinceEpoch;
      final int evening2000 = DateTime.utc(
        2026,
        12,
        7,
        20,
        0,
      ).millisecondsSinceEpoch;

      final ReminderHabitRule daily = _rule(hour: 8, minute: 0);
      final PlannedReminderTrigger beforeBase =
          ReminderScheduleEngine.computeNextAlarmTrigger(
            rule: daily,
            nowEpochMs: morning730,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(beforeBase.kind).equals(ReminderTriggerKind.initial);
      check(beforeBase.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 8, 0).millisecondsSinceEpoch);

      // Brand-new habit saved at 20:00 for 08:00 waits until tomorrow 08:00.
      final PlannedReminderTrigger afterBaseNew =
          ReminderScheduleEngine.computeNextAlarmTrigger(
            rule: daily,
            nowEpochMs: evening2000,
            rearmIfPastToday: false,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(afterBaseNew.kind).equals(ReminderTriggerKind.initial);
      check(afterBaseNew.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);

      // Specific weekdays Mon/Wed/Fri saved Monday evening -> Wednesday 08:00.
      final ReminderHabitRule mwf = _rule(
        hour: 8,
        minute: 0,
        schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
      );
      final PlannedReminderTrigger nextWed =
          ReminderScheduleEngine.computeNextAlarmTrigger(
            rule: mwf,
            nowEpochMs: evening2000,
            rearmIfPastToday: false,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(nextWed.kind).equals(ReminderTriggerKind.initial);
      check(nextWed.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 9, 8, 0).millisecondsSinceEpoch);
    });

    test('early resolve before base time completely suppresses today and arms '
        'next scheduled day', () {
      final int morning745 = DateTime.utc(
        2026,
        12,
        7,
        7,
        45,
      ).millisecondsSinceEpoch;
      final ReminderHabitRule resolvedEarly = _rule(
        hour: 8,
        minute: 0,
        resolvedDateIso: '2026-12-07',
      );
      final PlannedReminderTrigger trigger =
          ReminderScheduleEngine.computeNextAlarmTrigger(
            rule: resolvedEarly,
            nowEpochMs: morning745,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(trigger.kind).equals(ReminderTriggerKind.initial);
      check(trigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);
    });

    test(
      'Undo / revert (rearmIfPastToday: true) re-arms base if before base '
      'time or resumes +5 min nudge if after base time (stopping at 00:00)',
      () {
        final ReminderHabitRule rule = _rule(hour: 8, minute: 0);

        // Revert at 07:45 -> today 08:00 initial.
        final PlannedReminderTrigger beforeBase =
            ReminderScheduleEngine.computeNextAlarmTrigger(
              rule: rule,
              nowEpochMs: DateTime.utc(
                2026,
                12,
                7,
                7,
                45,
              ).millisecondsSinceEpoch,
              rearmIfPastToday: true,
              wallClockEpochMs: _utcWallClock,
              localDateOf: _utcDateOf,
            );
        check(beforeBase.kind).equals(ReminderTriggerKind.initial);
        check(beforeBase.triggerAtEpochMs)
            .equals(DateTime.utc(2026, 12, 7, 8, 0).millisecondsSinceEpoch);

        // Revert at 09:10 -> today 09:15 nudge.
        final PlannedReminderTrigger afterBase =
            ReminderScheduleEngine.computeNextAlarmTrigger(
              rule: rule,
              nowEpochMs: DateTime.utc(
                2026,
                12,
                7,
                9,
                10,
              ).millisecondsSinceEpoch,
              rearmIfPastToday: true,
              wallClockEpochMs: _utcWallClock,
              localDateOf: _utcDateOf,
            );
        check(afterBase.kind).equals(ReminderTriggerKind.nudge);
        check(afterBase.triggerAtEpochMs)
            .equals(DateTime.utc(2026, 12, 7, 9, 15).millisecondsSinceEpoch);

        // Revert at 23:57 -> +5m crosses midnight -> tomorrow 08:00 initial.
        final PlannedReminderTrigger lateNight =
            ReminderScheduleEngine.computeNextAlarmTrigger(
              rule: rule,
              nowEpochMs: DateTime.utc(
                2026,
                12,
                7,
                23,
                57,
              ).millisecondsSinceEpoch,
              rearmIfPastToday: true,
              wallClockEpochMs: _utcWallClock,
              localDateOf: _utcDateOf,
            );
        check(lateNight.kind).equals(ReminderTriggerKind.initial);
        check(lateNight.triggerAtEpochMs)
            .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);
      },
    );
  });

  group('evaluateAlarmFire & evaluateSnoozeAction', () {
    test('chains every 5 minutes until 23:55 -> 00:00 rolls to next day with '
        'zero phantom alert on delayed 00:01 fire', () {
      ReminderHabitRule rule = _rule(hour: 8, minute: 0);

      // 08:00 initial fire -> notifies initial, chains 08:05 nudge.
      final AlarmFireEvaluation initialFire =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: rule,
            nowEpochMs: DateTime.utc(2026, 12, 7, 8, 0).millisecondsSinceEpoch,
            scheduledKind: ReminderTriggerKind.initial,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(initialFire.shouldNotify).isTrue;
      check(initialFire.notificationKind).equals(ReminderTriggerKind.initial);
      check(initialFire.nextBaseTriggeredDateIso).equals('2026-12-07');
      check(initialFire.nextTrigger.kind).equals(ReminderTriggerKind.nudge);
      check(initialFire.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 8, 5).millisecondsSinceEpoch);

      // 08:05 nudge -> notifies nudge, chains 08:10 nudge.
      rule = _rule(
        hour: 8,
        minute: 0,
        baseTriggeredDateIso: initialFire.nextBaseTriggeredDateIso,
      );
      final AlarmFireEvaluation nudgeFire =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: rule,
            nowEpochMs: DateTime.utc(2026, 12, 7, 8, 5).millisecondsSinceEpoch,
            scheduledKind: ReminderTriggerKind.nudge,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(nudgeFire.shouldNotify).isTrue;
      check(nudgeFire.notificationKind).equals(ReminderTriggerKind.nudge);
      check(nudgeFire.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 8, 10).millisecondsSinceEpoch);

      // 23:55 nudge -> notifies nudge, +5m hits 00:00 tomorrow -> chains Dec 8 08:00!
      final AlarmFireEvaluation lastNudge =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: rule,
            nowEpochMs: DateTime.utc(
              2026,
              12,
              7,
              23,
              55,
            ).millisecondsSinceEpoch,
            scheduledKind: ReminderTriggerKind.nudge,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(lastNudge.shouldNotify).isTrue;
      check(lastNudge.notificationKind).equals(ReminderTriggerKind.nudge);
      check(lastNudge.nextTrigger.kind).equals(ReminderTriggerKind.initial);
      check(lastNudge.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);

      // Delayed 23:55 alarm arriving at 00:01 on Dec 8 -> MUST NOT notify!
      final AlarmFireEvaluation delayedMidnight =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: rule,
            nowEpochMs: DateTime.utc(2026, 12, 8, 0, 1).millisecondsSinceEpoch,
            scheduledKind: ReminderTriggerKind.nudge,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(delayedMidnight.shouldNotify).isFalse;
      check(delayedMidnight.notificationKind).isNull;
      check(delayedMidnight.nextTrigger.kind)
          .equals(ReminderTriggerKind.initial);
      check(delayedMidnight.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);
    });

    test('handles 15s early RTC jitter cleanly without double-looping', () {
      final ReminderHabitRule rule = _rule(hour: 8, minute: 0);
      // 10 seconds before 08:00 -> within 15s tolerance -> fires initial!
      final int tenSecEarly = DateTime.utc(
        2026,
        12,
        7,
        7,
        59,
        50,
      ).millisecondsSinceEpoch;
      final AlarmFireEvaluation eval = ReminderScheduleEngine.evaluateAlarmFire(
        rule: rule,
        nowEpochMs: tenSecEarly,
        scheduledKind: ReminderTriggerKind.initial,
        wallClockEpochMs: _utcWallClock,
        localDateOf: _utcDateOf,
      );
      check(eval.shouldNotify).isTrue;
      check(eval.notificationKind).equals(ReminderTriggerKind.initial);
      check(eval.nextTrigger.kind).equals(ReminderTriggerKind.nudge);
      check(eval.nextTrigger.triggerAtEpochMs)
          .equals(tenSecEarly + kNudgeIntervalMinutes * 60000);

      // 20 seconds before 08:00 -> outside 15s tolerance -> waits for 08:00.
      final int twentySecEarly = DateTime.utc(
        2026,
        12,
        7,
        7,
        59,
        40,
      ).millisecondsSinceEpoch;
      final AlarmFireEvaluation tooEarly =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: rule,
            nowEpochMs: twentySecEarly,
            scheduledKind: ReminderTriggerKind.initial,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(tooEarly.shouldNotify).isFalse;
      check(tooEarly.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 8, 0).millisecondsSinceEpoch);
    });

    test('30-minute Snooze schedules postSnooze then resumes +5m nudges, and '
        'snoozing across midnight stops today cleanly', () {
      final ReminderHabitRule baseRule = _rule(
        hour: 8,
        minute: 0,
        baseTriggeredDateIso: '2026-12-07',
      );

      // Snooze at 08:05 -> postSnooze at 08:35.
      final SnoozeActionEvaluation snoozeEval =
          ReminderScheduleEngine.evaluateSnoozeAction(
            rule: baseRule,
            nowEpochMs: DateTime.utc(2026, 12, 7, 8, 5).millisecondsSinceEpoch,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(snoozeEval.nextSnoozedDateIso).equals('2026-12-07');
      check(snoozeEval.nextSnoozedUntilEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 8, 35).millisecondsSinceEpoch);
      check(snoozeEval.nextTrigger.kind).equals(ReminderTriggerKind.postSnooze);

      // Firing at 08:20 while still snoozed -> suppresses & re-arms 08:35.
      final ReminderHabitRule snoozedRule = _rule(
        hour: 8,
        minute: 0,
        baseTriggeredDateIso: snoozeEval.nextBaseTriggeredDateIso,
        snoozedDateIso: snoozeEval.nextSnoozedDateIso,
        snoozedUntilEpochMs: snoozeEval.nextSnoozedUntilEpochMs,
      );
      final AlarmFireEvaluation duringSnooze =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: snoozedRule,
            nowEpochMs: DateTime.utc(2026, 12, 7, 8, 20).millisecondsSinceEpoch,
            scheduledKind: ReminderTriggerKind.nudge,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(duringSnooze.shouldNotify).isFalse;
      check(duringSnooze.nextTrigger.kind)
          .equals(ReminderTriggerKind.postSnooze);
      check(duringSnooze.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 8, 35).millisecondsSinceEpoch);

      // Firing at 08:35 -> notifies postSnooze, clears snooze, chains 08:40 nudge!
      final AlarmFireEvaluation postSnoozeFire =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: snoozedRule,
            nowEpochMs: DateTime.utc(2026, 12, 7, 8, 35).millisecondsSinceEpoch,
            scheduledKind: ReminderTriggerKind.postSnooze,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(postSnoozeFire.shouldNotify).isTrue;
      check(postSnoozeFire.notificationKind)
          .equals(ReminderTriggerKind.postSnooze);
      check(postSnoozeFire.nextSnoozedDateIso).isNull;
      check(postSnoozeFire.nextSnoozedUntilEpochMs).isNull;
      check(postSnoozeFire.nextTrigger.kind).equals(ReminderTriggerKind.nudge);
      check(postSnoozeFire.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 8, 40).millisecondsSinceEpoch);

      // Snoozing at 23:40 (+30m = 00:10 tomorrow) -> stops today, arms tomorrow 08:00!
      final SnoozeActionEvaluation midnightSnooze =
          ReminderScheduleEngine.evaluateSnoozeAction(
            rule: baseRule,
            nowEpochMs: DateTime.utc(
              2026,
              12,
              7,
              23,
              40,
            ).millisecondsSinceEpoch,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(midnightSnooze.nextBaseTriggeredDateIso).isNull;
      check(midnightSnooze.nextSnoozedDateIso).isNull;
      check(midnightSnooze.nextSnoozedUntilEpochMs).isNull;
      check(midnightSnooze.nextTrigger.kind)
          .equals(ReminderTriggerKind.initial);
      check(midnightSnooze.nextTrigger.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);

      // Subsequent computeNextAlarmTrigger at 23:45 on the post-snooze rule
      // MUST keep tomorrow's initial trigger armed instead of restarting nudges tonight!
      final ReminderHabitRule afterMidnightSnooze = _rule(
        hour: 8,
        minute: 0,
        baseTriggeredDateIso: midnightSnooze.nextBaseTriggeredDateIso,
        snoozedDateIso: midnightSnooze.nextSnoozedDateIso,
        snoozedUntilEpochMs: midnightSnooze.nextSnoozedUntilEpochMs,
      );
      final PlannedReminderTrigger recheckAt2345 =
          ReminderScheduleEngine.computeNextAlarmTrigger(
            rule: afterMidnightSnooze,
            nowEpochMs: DateTime.utc(
              2026,
              12,
              7,
              23,
              45,
            ).millisecondsSinceEpoch,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(recheckAt2345.kind).equals(ReminderTriggerKind.initial);
      check(recheckAt2345.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);
    });

    test('DST spring-forward (02:30 gap) and fall-back (01:30 fold) preserve '
        'exact +5m / +30m elapsed intervals and local midnight boundaries', () {
      final tz.Location ny = tz.getLocation('America/New_York');

      // Spring-forward: 2026-03-08 02:00 EST jumps to 03:00 EDT.
      final int beforeGap = tz.TZDateTime(
        ny,
        2026,
        3,
        8,
        1,
        55,
      ).millisecondsSinceEpoch;
      final ReminderHabitRule springRule = _rule(
        hour: 1,
        minute: 50,
        baseTriggeredDateIso: '2026-03-08',
      );
      final AlarmFireEvaluation springFire =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: springRule,
            nowEpochMs: beforeGap,
            scheduledKind: ReminderTriggerKind.nudge,
            wallClockEpochMs: ({
              required LocalDate date,
              required int hour,
              required int minute,
            }) => _tzWallClock(ny, date: date, hour: hour, minute: minute),
            localDateOf: (int ms) => _tzDateOf(ny, ms),
          );
      check(springFire.shouldNotify).isTrue;
      // Elapsed interval is strictly 5 minutes (01:55 EST + 5m = 03:00 EDT).
      check(springFire.nextTrigger.triggerAtEpochMs - beforeGap)
          .equals(5 * 60 * 1000);
      final tz.TZDateTime springNext = tz.TZDateTime.fromMillisecondsSinceEpoch(
        ny,
        springFire.nextTrigger.triggerAtEpochMs,
      );
      check(springNext.hour).equals(3);
      check(springNext.minute).equals(0);

      // Snooze at 01:45 EST (+30m elapsed = 03:15 EDT, same local day).
      final int snoozeStart = tz.TZDateTime(
        ny,
        2026,
        3,
        8,
        1,
        45,
      ).millisecondsSinceEpoch;
      final SnoozeActionEvaluation springSnooze =
          ReminderScheduleEngine.evaluateSnoozeAction(
            rule: springRule,
            nowEpochMs: snoozeStart,
            wallClockEpochMs: ({
              required LocalDate date,
              required int hour,
              required int minute,
            }) => _tzWallClock(ny, date: date, hour: hour, minute: minute),
            localDateOf: (int ms) => _tzDateOf(ny, ms),
          );
      check(springSnooze.nextTrigger.triggerAtEpochMs - snoozeStart)
          .equals(30 * 60 * 1000);
      check(springSnooze.nextTrigger.kind)
          .equals(ReminderTriggerKind.postSnooze);

      // Fall-back: 2026-11-01 01:55 EDT -> +5m elapsed = 01:00 EST (same day).
      // First 01:55 EDT is 05:55 UTC.
      final int beforeFold = DateTime.utc(
        2026,
        11,
        1,
        5,
        55,
      ).millisecondsSinceEpoch;
      final ReminderHabitRule fallRule = _rule(
        hour: 1,
        minute: 30,
        baseTriggeredDateIso: '2026-11-01',
      );
      final AlarmFireEvaluation fallFire =
          ReminderScheduleEngine.evaluateAlarmFire(
            rule: fallRule,
            nowEpochMs: beforeFold,
            scheduledKind: ReminderTriggerKind.nudge,
            wallClockEpochMs: ({
              required LocalDate date,
              required int hour,
              required int minute,
            }) => _tzWallClock(ny, date: date, hour: hour, minute: minute),
            localDateOf: (int ms) => _tzDateOf(ny, ms),
          );
      check(fallFire.shouldNotify).isTrue;
      check(fallFire.nextTrigger.triggerAtEpochMs - beforeFold)
          .equals(5 * 60 * 1000);
      check(fallFire.nextTrigger.kind).equals(ReminderTriggerKind.nudge);
    });
  });

  group('computeIosNotificationPlan (64-slot cap & fair round-robin)', () {
    test('enforces <= 64 slots across 1, 4, 10, and 100 habits and divides '
        'nudges fairly round-robin', () {
      final int now = DateTime.utc(2026, 12, 7, 7, 0).millisecondsSinceEpoch;

      // 1 habit -> 1 today initial + 1 tomorrow base + 62 nudges = 64 total.
      final List<IosScheduledTrigger> plan1 =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: <ReminderHabitRule>[_rule(habitId: 'h1')],
            nowEpochMs: now,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(plan1.length).equals(64);
      check(
        plan1
            .where(
              (IosScheduledTrigger t) => t.kind == ReminderTriggerKind.initial,
            )
            .length,
      ).equals(2);
      check(
        plan1
            .where(
              (IosScheduledTrigger t) => t.kind == ReminderTriggerKind.nudge,
            )
            .length,
      ).equals(62);
      // Distinct notification IDs.
      check(
        plan1.map((IosScheduledTrigger t) => t.notificationId).toSet().length,
      ).equals(64);

      // 4 habits -> each gets 1 today + 1 tomorrow + 14 nudges = 16 each (64 total).
      final List<ReminderHabitRule> rules4 = <ReminderHabitRule>[
        for (int i = 0; i < 4; i++) _rule(habitId: 'h_$i'),
      ];
      final List<IosScheduledTrigger> plan4 =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: rules4,
            nowEpochMs: now,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(plan4.length).equals(64);
      for (int i = 0; i < 4; i++) {
        final int countForHabit = plan4
            .where((IosScheduledTrigger t) => t.habitId == 'h_$i')
            .length;
        check(countForHabit).equals(16);
      }

      // 10 habits -> 10 today + 10 tomorrow + 44 nudges (4 or 5 per habit).
      final List<ReminderHabitRule> rules10 = <ReminderHabitRule>[
        for (int i = 0; i < 10; i++) _rule(habitId: 'h10_$i'),
      ];
      final List<IosScheduledTrigger> plan10 =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: rules10,
            nowEpochMs: now,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(plan10.length).equals(64);
      for (int i = 0; i < 10; i++) {
        final int nudges = plan10
            .where(
              (IosScheduledTrigger t) =>
                  t.habitId == 'h10_$i' && t.kind == ReminderTriggerKind.nudge,
            )
            .length;
        check(nudges).isGreaterOrEqual(4);
        check(nudges).isLessOrEqual(5);
      }

      // 100 habits -> strictly capped at 64!
      final List<ReminderHabitRule> rules100 = <ReminderHabitRule>[
        for (int i = 0; i < 100; i++) _rule(habitId: 'h100_$i'),
      ];
      final List<IosScheduledTrigger> plan100 =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: rules100,
            nowEpochMs: now,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(plan100.length).equals(64);
    });

    test('suppresses today completely when resolved before base time and never '
        'sets repeatsDaily before today base time', () {
      final int morning730 = DateTime.utc(
        2026,
        12,
        7,
        7,
        30,
      ).millisecondsSinceEpoch;
      final ReminderHabitRule resolvedRule = _rule(
        habitId: 'h_early_done',
        hour: 8,
        minute: 0,
        resolvedDateIso: '2026-12-07',
      );
      final List<IosScheduledTrigger> plan =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: <ReminderHabitRule>[resolvedRule],
            nowEpochMs: morning730,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(plan.length).equals(1);
      check(plan.first.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 8, 0).millisecondsSinceEpoch);
      // MUST NOT repeat daily before today's base time so iOS never fires today!
      check(plan.first.repeatsDaily).isFalse;
    });
  });

  group('End-of-day reminder scheduling math', () {
    test('defines disjoint ID/payload constants and copy', () {
      check(kEndOfDayNotificationId).equals(1);
      check(kEndOfDayNotificationId).isGreaterOrEqual(1);
      check(kEndOfDayNotificationId).isLessThan(8);
      check(kDefaultEndOfDayHour).equals(20);
      check(kDefaultEndOfDayMinute).equals(0);
      check(kEndOfDayReminderTitle).equals('Wrap up your day');
      check(kEndOfDayReminderBody)
          .equals('Make sure you finish recording your habits for the day.');
      check(HabitValidator.isValidHabitId(kEndOfDayReminderPayload)).isFalse;

      for (final String habitId in const <String>[
        'hab_1',
        'hab_2',
        'daily_meds_morning',
      ]) {
        check(reminderBaseNotificationId(habitId)).isGreaterOrEqual(8);
        for (int slot = 0; slot <= 7; slot++) {
          final int slotId = reminderBaseNotificationId(habitId) | slot;
          check(slotId).isGreaterOrEqual(8);
          check(slotId == kEndOfDayNotificationId).isFalse;
        }
        for (int idx = 0; idx < kIosMaxPendingNotifications; idx++) {
          final int nudgeId = iosNudgeNotificationIdForHabit(habitId, idx);
          check(nudgeId).isGreaterOrEqual(8);
          check(nudgeId == kEndOfDayNotificationId).isFalse;
        }
      }
    });

    test('evaluateEndOfDayAlarmFire suppresses outside early tolerance and '
        'arms tomorrow without nudges when due', () {
      // 10s before 20:00 -> within 15s tolerance -> notify + arm tomorrow 20:00.
      final int tenSecEarly = DateTime.utc(
        2026,
        12,
        7,
        19,
        59,
        50,
      ).millisecondsSinceEpoch;
      final ({bool shouldNotify, int nextTriggerEpochMs}) earlyAllowed =
          ReminderScheduleEngine.evaluateEndOfDayAlarmFire(
            hour: 20,
            minute: 0,
            nowEpochMs: tenSecEarly,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(earlyAllowed.shouldNotify).isTrue;
      check(earlyAllowed.nextTriggerEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);

      // 20s before 20:00 -> outside 15s tolerance -> suppress + re-arm today 20:00.
      final int twentySecEarly = DateTime.utc(
        2026,
        12,
        7,
        19,
        59,
        40,
      ).millisecondsSinceEpoch;
      final ({bool shouldNotify, int nextTriggerEpochMs}) tooEarly =
          ReminderScheduleEngine.evaluateEndOfDayAlarmFire(
            hour: 20,
            minute: 0,
            nowEpochMs: twentySecEarly,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(tooEarly.shouldNotify).isFalse;
      check(tooEarly.nextTriggerEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 20, 0).millisecondsSinceEpoch);

      // Delayed yesterday alarm arriving at 00:05 today -> suppress + arm today 20:00.
      final int delayedAfterMidnight = DateTime.utc(
        2026,
        12,
        8,
        0,
        5,
      ).millisecondsSinceEpoch;
      final ({bool shouldNotify, int nextTriggerEpochMs}) delayed =
          ReminderScheduleEngine.evaluateEndOfDayAlarmFire(
            hour: 20,
            minute: 0,
            nowEpochMs: delayedAfterMidnight,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(delayed.shouldNotify).isFalse;
      check(delayed.nextTriggerEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);

      // Exact/on-time fire at 20:02 -> notify + arm tomorrow 20:00.
      final int onTime = DateTime.utc(
        2026,
        12,
        7,
        20,
        2,
      ).millisecondsSinceEpoch;
      final ({bool shouldNotify, int nextTriggerEpochMs}) due =
          ReminderScheduleEngine.evaluateEndOfDayAlarmFire(
            hour: 20,
            minute: 0,
            nowEpochMs: onTime,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(due.shouldNotify).isTrue;
      check(due.nextTriggerEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);

      // hasUnresolvedToday: false suppresses early fire AND arms tomorrow
      // instead of today.
      final ({bool shouldNotify, int nextTriggerEpochMs}) earlyResolved =
          ReminderScheduleEngine.evaluateEndOfDayAlarmFire(
            hour: 20,
            minute: 0,
            nowEpochMs: twentySecEarly,
            hasUnresolvedToday: false,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(earlyResolved.shouldNotify).isFalse;
      check(earlyResolved.nextTriggerEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);

      // hasUnresolvedToday: false at/after wall-clock window suppresses today
      // and arms tomorrow.
      final ({bool shouldNotify, int nextTriggerEpochMs}) dueResolved =
          ReminderScheduleEngine.evaluateEndOfDayAlarmFire(
            hour: 20,
            minute: 0,
            nowEpochMs: onTime,
            hasUnresolvedToday: false,
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(dueResolved.shouldNotify).isFalse;
      check(dueResolved.nextTriggerEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);
    });

    test(
      'hasUnresolvedHabitsOnDate evaluates active scheduled habits including '
      'those without per-habit reminders',
      () {
        // 2026-12-07 is Monday (1).
        const LocalDate monday = LocalDate(year: 2026, month: 12, day: 7);
        const LocalDate tuesday = LocalDate(year: 2026, month: 12, day: 8);
        final DateTime created = DateTime.utc(2026, 12, 1, 8, 0);

        final Habit noReminderDaily = Habit(
          id: 'hab_no_rem',
          title: 'Drink water',
          note: '',
          schedule: const HabitSchedule.daily(),
          reminder: null,
          sortOrder: 0,
          isArchived: false,
          createdAt: created,
          updatedAt: created,
          archivedAt: null,
        );
        final Habit tuesdayOnly = Habit(
          id: 'hab_tue',
          title: 'Tuesday gym',
          note: '',
          schedule: HabitSchedule.specificWeekdays(const <int>[2]),
          reminder: const HabitReminder(hour: 18, minute: 0),
          sortOrder: 1,
          isArchived: false,
          createdAt: created,
          updatedAt: created,
          archivedAt: null,
        );
        final Habit archivedDaily = Habit(
          id: 'hab_arch',
          title: 'Archived',
          note: '',
          schedule: const HabitSchedule.daily(),
          reminder: null,
          sortOrder: 2,
          isArchived: true,
          createdAt: created,
          updatedAt: created,
          archivedAt: created,
        );

        check(
          ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
            habits: const <Habit>[],
            date: monday,
            resolvedDateHabitIds: const <String>{},
          ),
        ).isFalse;
        check(
          ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
            habits: <Habit>[archivedDaily, tuesdayOnly],
            date: monday,
            resolvedDateHabitIds: const <String>{},
          ),
        ).isFalse;
        check(
          ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
            habits: <Habit>[noReminderDaily, tuesdayOnly, archivedDaily],
            date: monday,
            resolvedDateHabitIds: const <String>{},
          ),
        ).isTrue;
        check(
          ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
            habits: <Habit>[noReminderDaily, tuesdayOnly, archivedDaily],
            date: monday,
            resolvedDateHabitIds: const <String>{'hab_no_rem'},
          ),
        ).isFalse;
        check(
          ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
            habits: <Habit>[noReminderDaily, tuesdayOnly, archivedDaily],
            date: tuesday,
            resolvedDateHabitIds: const <String>{'hab_no_rem'},
          ),
        ).isTrue;
        // Bonus resolution on unscheduled tuesdayOnly on Monday leaves
        // noReminderDaily unresolved (true), while resolving noReminderDaily
        // makes Monday false regardless of tuesdayOnly.
        check(
          ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
            habits: <Habit>[noReminderDaily, tuesdayOnly, archivedDaily],
            date: monday,
            resolvedDateHabitIds: const <String>{'hab_tue'},
          ),
        ).isTrue;
        check(
          ReminderScheduleEngine.hasUnresolvedHabitsOnDate(
            habits: <Habit>[noReminderDaily, tuesdayOnly, archivedDaily],
            date: monday,
            resolvedDateHabitIds: const <String>{'hab_no_rem', 'hab_tue'},
          ),
        ).isFalse;
      },
    );

    test('computeIosEndOfDayTrigger handles empty/archived, daily resolved, '
        'post-window, and weekday-only schedules without rogue triggers', () {
      final DateTime created = DateTime.utc(2026, 12, 1, 8, 0);
      // 2026-12-07 is Monday (1).
      final int mondayMorning = DateTime.utc(
        2026,
        12,
        7,
        9,
        0,
      ).millisecondsSinceEpoch;
      final int mondayEvening = DateTime.utc(
        2026,
        12,
        7,
        21,
        0,
      ).millisecondsSinceEpoch;
      final int tuesdayMorning = DateTime.utc(
        2026,
        12,
        8,
        9,
        0,
      ).millisecondsSinceEpoch;

      final Habit dailyNoRem = Habit(
        id: 'hab_daily_no_rem',
        title: 'Read',
        note: '',
        schedule: const HabitSchedule.daily(),
        reminder: null,
        sortOrder: 0,
        isArchived: false,
        createdAt: created,
        updatedAt: created,
        archivedAt: null,
      );
      final Habit mwfHabit = Habit(
        id: 'hab_mwf',
        title: 'Run',
        note: '',
        schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
        reminder: null,
        sortOrder: 1,
        isArchived: false,
        createdAt: created,
        updatedAt: created,
        archivedAt: null,
      );
      final Habit archivedHabit = Habit(
        id: 'hab_archived',
        title: 'Old',
        note: '',
        schedule: const HabitSchedule.daily(),
        reminder: null,
        sortOrder: 2,
        isArchived: true,
        createdAt: created,
        updatedAt: created,
        archivedAt: created,
      );

      // 0 active habits -> null.
      check(
        ReminderScheduleEngine.computeIosEndOfDayTrigger(
          hour: 20,
          minute: 0,
          nowEpochMs: mondayMorning,
          activeHabits: <Habit>[archivedHabit],
          resolvedTodayHabitIds: const <String>{},
          wallClockEpochMs: _utcWallClock,
          localDateOf: _utcDateOf,
        ),
      ).isNull;

      // Daily unresolved before 20:00 -> today 20:00 with repeatsDaily: true.
      final ({int triggerAtEpochMs, bool repeatsDaily})? dailyUnresolved =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: 20,
            minute: 0,
            nowEpochMs: mondayMorning,
            activeHabits: <Habit>[dailyNoRem],
            resolvedTodayHabitIds: const <String>{},
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(dailyUnresolved).isNotNull();
      check(dailyUnresolved!.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 20, 0).millisecondsSinceEpoch);
      check(dailyUnresolved.repeatsDaily).isTrue;

      // Daily all resolved BEFORE 20:00 -> tomorrow 20:00 with repeatsDaily:
      // false so iOS never fires a rogue trigger today!
      final ({int triggerAtEpochMs, bool repeatsDaily})? dailyResolvedEarly =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: 20,
            minute: 0,
            nowEpochMs: mondayMorning,
            activeHabits: <Habit>[dailyNoRem],
            resolvedTodayHabitIds: const <String>{'hab_daily_no_rem'},
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(dailyResolvedEarly).isNotNull();
      check(dailyResolvedEarly!.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);
      check(dailyResolvedEarly.repeatsDaily).isFalse;

      // Daily AFTER 20:00 -> tomorrow 20:00 with repeatsDaily: true.
      final ({int triggerAtEpochMs, bool repeatsDaily})? dailyAfterBase =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: 20,
            minute: 0,
            nowEpochMs: mondayEvening,
            activeHabits: <Habit>[dailyNoRem],
            resolvedTodayHabitIds: const <String>{},
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(dailyAfterBase).isNotNull();
      check(dailyAfterBase!.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);
      check(dailyAfterBase.repeatsDaily).isTrue;

      // Weekday-only Mon/Wed/Fri on Monday morning unresolved -> today 20:00,
      // repeatsDaily: false.
      final ({int triggerAtEpochMs, bool repeatsDaily})? mwfUnresolved =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: 20,
            minute: 0,
            nowEpochMs: mondayMorning,
            activeHabits: <Habit>[mwfHabit],
            resolvedTodayHabitIds: const <String>{},
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(mwfUnresolved).isNotNull();
      check(mwfUnresolved!.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 7, 20, 0).millisecondsSinceEpoch);
      check(mwfUnresolved.repeatsDaily).isFalse;

      // Weekday-only Mon/Wed/Fri resolved Monday morning -> skips to Wednesday
      // Dec 9 20:00 with repeatsDaily: false.
      final ({int triggerAtEpochMs, bool repeatsDaily})? mwfResolved =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: 20,
            minute: 0,
            nowEpochMs: mondayMorning,
            activeHabits: <Habit>[mwfHabit],
            resolvedTodayHabitIds: const <String>{'hab_mwf'},
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(mwfResolved).isNotNull();
      check(mwfResolved!.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 9, 20, 0).millisecondsSinceEpoch);
      check(mwfResolved.repeatsDaily).isFalse;

      // Weekday-only Mon/Wed/Fri on unscheduled Tuesday -> schedules Wednesday
      // Dec 9 20:00 with repeatsDaily: false.
      final ({int triggerAtEpochMs, bool repeatsDaily})? mwfUnscheduledTue =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: 20,
            minute: 0,
            nowEpochMs: tuesdayMorning,
            activeHabits: <Habit>[mwfHabit],
            resolvedTodayHabitIds: const <String>{},
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(mwfUnscheduledTue).isNotNull();
      check(mwfUnscheduledTue!.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 9, 20, 0).millisecondsSinceEpoch);
      check(mwfUnscheduledTue.repeatsDaily).isFalse;

      // Mixed: daily habit resolved today + Tue-only habit pending on Monday
      // morning -> skips Monday AND sets repeatsDaily: false despite daily habit!
      final Habit tuesdayHabit = Habit(
        id: 'hab_tue_only',
        title: 'Tuesday stretch',
        note: '',
        schedule: HabitSchedule.specificWeekdays(const <int>[2]),
        reminder: null,
        sortOrder: 3,
        isArchived: false,
        createdAt: created,
        updatedAt: created,
        archivedAt: null,
      );
      final ({int triggerAtEpochMs, bool repeatsDaily})? mixedResolvedToday =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: 20,
            minute: 0,
            nowEpochMs: mondayMorning,
            activeHabits: <Habit>[dailyNoRem, tuesdayHabit],
            resolvedTodayHabitIds: <String>{dailyNoRem.id},
            wallClockEpochMs: _utcWallClock,
            localDateOf: _utcDateOf,
          );
      check(mixedResolvedToday).isNotNull();
      check(mixedResolvedToday!.triggerAtEpochMs)
          .equals(DateTime.utc(2026, 12, 8, 20, 0).millisecondsSinceEpoch);
      check(mixedResolvedToday.repeatsDaily).isFalse;
    });
  });
}
