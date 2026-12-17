import 'dart:convert';

import '../models/habit.dart';
import '../models/local_date.dart';

/// Follow-up nudge cadence in minutes after a reminder fires unresolved.
const int kNudgeIntervalMinutes = 5;

/// Snooze pause duration in minutes when the user taps `"Snooze"`.
const int kSnoozeDurationMinutes = 30;

/// Early-fire tolerance window in milliseconds (`15s`) so RTC/alarm jitter a
/// few seconds before the target timestamp still delivers cleanly.
const int kTriggerEarlyToleranceMs = 15 * 1000;

/// Hard Apple OS limit on pending local notifications per iOS app.
const int kIosMaxPendingNotifications = 64;

/// Reserved OS notification ID for the single daily end-of-day reminder.
///
/// Strictly in `1..7` so it is disjoint from all habit slot IDs (`>= 8`).
const int kEndOfDayNotificationId = 1;

/// Notification payload identifying the daily end-of-day reminder.
///
/// Contains `:` so it fails `HabitValidator.isValidHabitId` and can never
/// collide with a habit ID.
const String kEndOfDayReminderPayload = 'dh:end_of_day';

/// Default local wall-clock hour (`20:00` / 8:00 PM) for the end-of-day
/// reminder.
const int kDefaultEndOfDayHour = 20;

/// Default local wall-clock minute (`20:00` / 8:00 PM) for the end-of-day
/// reminder.
const int kDefaultEndOfDayMinute = 0;

/// Notification title rendered for the daily end-of-day reminder.
const String kEndOfDayReminderTitle = 'Wrap up your day';

/// Notification body rendered for the daily end-of-day reminder.
const String kEndOfDayReminderBody =
    'Make sure you finish recording your habits for the day.';

/// Default body copy for an initial scheduled reminder when a habit has no
/// custom note.
const String kDefaultReminderBody = 'Time for your habit check-in.';

/// Default body copy for a 5-minute follow-up nudge when a habit has no custom
/// note.
const String kDefaultNudgeReminderBody =
    'Still due — mark done, skip, or snooze 30 min.';

/// Default body copy when a 30-minute snooze expires and a habit has no custom
/// note.
const String kDefaultPostSnoozeReminderBody =
    'Snooze ended — time for your habit check-in.';

const int _kNudgeIntervalMs = kNudgeIntervalMinutes * 60 * 1000;
const int _kSnoozeDurationMs = kSnoozeDurationMinutes * 60 * 1000;

/// Resolves a local calendar [date] and wall-clock ([hour], [minute]) into
/// UTC epoch milliseconds.
typedef LocalWallClockEpochMsBuilder = int Function({
  required LocalDate date,
  required int hour,
  required int minute,
});

/// Resolves a UTC [epochMs] instant into its corresponding [LocalDate].
typedef LocalDateEpochExtractor = LocalDate Function(int epochMs);

/// Default [LocalWallClockEpochMsBuilder] backed by Dart's local [DateTime].
int defaultLocalWallClockEpochMs({
  required LocalDate date,
  required int hour,
  required int minute,
}) => DateTime(
  date.year,
  date.month,
  date.day,
  hour,
  minute,
).millisecondsSinceEpoch;

/// Default [LocalDateEpochExtractor] backed by Dart's local [DateTime].
LocalDate defaultLocalDateOfEpochMs(int epochMs) => LocalDate.fromDateTime(
  DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal(),
);

/// Semantic trigger stage for a delivered habit reminder notification.
enum ReminderTriggerKind {
  /// First scheduled trigger for the habit's configured wall-clock time today.
  initial('initial'),

  /// Repeated 5-minute follow-up nudge while unresolved and unsnoozed.
  nudge('nudge'),

  /// First trigger firing when a 30-minute snooze expires.
  postSnooze('post_snooze');

  const ReminderTriggerKind(this.wireValue);

  /// Stable wire identifier shared across Dart and native Android Kotlin.
  final String wireValue;

  /// Parses [wireValue], returning `null` for unknown values.
  static ReminderTriggerKind? tryFromWire(String? wireValue) =>
      switch (wireValue) {
        'initial' => ReminderTriggerKind.initial,
        'nudge' => ReminderTriggerKind.nudge,
        'post_snooze' => ReminderTriggerKind.postSnooze,
        _ => null,
      };
}

/// Formats the notification body for [kind] using optional trimmed habit
/// [note].
String formatReminderNotificationBody({
  required String note,
  required ReminderTriggerKind kind,
}) {
  final String trimmed = note.trim();
  return switch (kind) {
    ReminderTriggerKind.initial =>
      trimmed.isNotEmpty ? trimmed : kDefaultReminderBody,
    ReminderTriggerKind.nudge =>
      trimmed.isNotEmpty ? 'Still due · $trimmed' : kDefaultNudgeReminderBody,
    ReminderTriggerKind.postSnooze =>
      trimmed.isNotEmpty
          ? 'Snooze ended · $trimmed'
          : kDefaultPostSnoozeReminderBody,
  };
}

/// Computes the deterministic FNV-1a 32-bit base ID for [habitId] shifted left
/// by 3 bits (`[8, 0x7FFFFFF8]`), matching native Android `HabitReminderIds` and
/// `notificationIdForHabitSlot(habitId, 0)`.
int reminderBaseNotificationId(String habitId) {
  int hash = 0x811c9dc5;
  for (final int byte in utf8.encode(habitId)) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  int base = (hash & 0x0FFFFFFF) << 3;
  if (base == 0) {
    base = 8;
  }
  return base;
}

/// Computes a deterministic positive 32-bit notification ID for an iOS same-day
/// trigger or 5-minute nudge (`index` in `0..63`), strictly disjoint from
/// [habitId]'s base slots `0..7`.
int iosNudgeNotificationIdForHabit(String habitId, int index) {
  RangeError.checkValueInInterval(
    index,
    0,
    kIosMaxPendingNotifications - 1,
    'index',
  );
  int hash = 0x811c9dc5;
  for (final int byte in utf8.encode('ios_nudge:$habitId:$index')) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  int id = hash & 0x7FFFFFFF;
  if (id < 8) {
    id += 8;
  }
  final int habitBase = reminderBaseNotificationId(habitId);
  if (id >= habitBase && id <= (habitBase | 0x07)) {
    id ^= 0x100;
    if (id < 8) {
      id += 8;
    }
  }
  return id;
}

/// Pure-Dart reminder scheduling input representing a single active habit's
/// schedule, wall-clock reminder time, and ephemeral native/iOS runtime state.
final class const ReminderHabitRule({
  /// Validated habit identifier.
  required final String habitId,

  /// Habit display title used as notification title.
  required final String title,

  /// Optional habit note used to format notification body copy.
  required final String note,

  /// Configured reminder local hour (`0..23`).
  required final int hour,

  /// Configured reminder local minute (`0..59`).
  required final int minute,

  /// Active daily or specific-weekday habit schedule.
  required final HabitSchedule schedule,

  /// ISO date (`YYYY-MM-DD`) on which this habit was resolved (`completed` or
  /// `skipped`), or `null` if unresolved.
  final String? resolvedDateIso,

  /// ISO date (`YYYY-MM-DD`) on which today's base reminder or re-armed nudge
  /// cycle began, or `null`.
  final String? baseTriggeredDateIso,

  /// ISO date (`YYYY-MM-DD`) of an active or expired same-day snooze, or
  /// `null`.
  final String? snoozedDateIso,

  /// UTC epoch milliseconds when the active 30-minute snooze expires, or
  /// `null`.
  final int? snoozedUntilEpochMs,

  /// Whether an already-passed base reminder time today should resume 5-minute
  /// nudging (set on Undo / revert back to pending today).
  final bool rearmIfPastToday = false,
}) {
  /// Creates a [ReminderHabitRule].
  this;

  /// Creates a [ReminderHabitRule] from an active [Habit] with a non-null
  /// reminder.
  factory ReminderHabitRule.fromHabit(
    Habit habit, {
    String? resolvedDateIso,
    String? baseTriggeredDateIso,
    String? snoozedDateIso,
    int? snoozedUntilEpochMs,
    bool rearmIfPastToday = false,
  }) {
    final HabitReminder? reminder = habit.reminder;
    if (reminder == null) {
      throw ArgumentError.value(
        habit,
        'habit',
        'Habit must have a non-null reminder.',
      );
    }
    return ReminderHabitRule(
      habitId: habit.id,
      title: habit.title,
      note: habit.note,
      hour: reminder.hour,
      minute: reminder.minute,
      schedule: habit.schedule,
      resolvedDateIso: resolvedDateIso,
      baseTriggeredDateIso: baseTriggeredDateIso,
      snoozedDateIso: snoozedDateIso,
      snoozedUntilEpochMs: snoozedUntilEpochMs,
      rearmIfPastToday: rearmIfPastToday,
    );
  }
}

/// Planned single OS alarm or notification trigger timestamp and semantic kind.
final class const PlannedReminderTrigger({
  /// Target fire time in UTC epoch milliseconds.
  required final int triggerAtEpochMs,

  /// Semantic trigger kind (`initial`, `nudge`, or `postSnooze`).
  required final ReminderTriggerKind kind,
}) {
  /// Creates a [PlannedReminderTrigger].
  this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlannedReminderTrigger &&
          triggerAtEpochMs == other.triggerAtEpochMs &&
          kind == other.kind);

  @override
  int get hashCode => Object.hash(triggerAtEpochMs, kind);
}

/// Deterministic evaluation outcome when an Android self-chaining alarm fires.
final class const AlarmFireEvaluation({
  /// Whether a heads-up notification should be posted right now.
  required final bool shouldNotify,

  /// Notification body stage to render when [shouldNotify] is `true`.
  required final ReminderTriggerKind? notificationKind,

  /// Updated `baseTriggeredDateIso` to persist.
  required final String? nextBaseTriggeredDateIso,

  /// Updated `snoozedDateIso` to persist.
  required final String? nextSnoozedDateIso,

  /// Updated `snoozedUntilEpochMs` to persist.
  required final int? nextSnoozedUntilEpochMs,

  /// Single next alarm trigger to schedule for this habit.
  required final PlannedReminderTrigger nextTrigger,
}) {
  /// Creates an [AlarmFireEvaluation].
  this;
}

/// Deterministic evaluation outcome when the user taps `"Snooze"` (`+30 min`).
final class const SnoozeActionEvaluation({
  /// Updated `baseTriggeredDateIso` to persist.
  required final String? nextBaseTriggeredDateIso,

  /// Updated `snoozedDateIso` to persist (`null` if snooze crossed midnight).
  required final String? nextSnoozedDateIso,

  /// Updated `snoozedUntilEpochMs` to persist (`null` if snooze crossed
  /// midnight).
  required final int? nextSnoozedUntilEpochMs,

  /// Single next alarm trigger (`postSnooze` today or `initial` next scheduled
  /// day).
  required final PlannedReminderTrigger nextTrigger,
}) {
  /// Creates a [SnoozeActionEvaluation].
  this;
}

/// Single planned iOS `UNUserNotificationCenter` notification request emitted
/// by [ReminderScheduleEngine.computeIosNotificationPlan].
final class const IosScheduledTrigger({
  /// Positive 32-bit notification identifier.
  required final int notificationId,

  /// Owning habit identifier (also stored as notification payload).
  required final String habitId,

  /// Notification title (`habit.title`).
  required final String title,

  /// Formatted notification body matching [kind].
  required final String body,

  /// Scheduled delivery timestamp in UTC epoch milliseconds.
  required final int triggerAtEpochMs,

  /// Semantic trigger stage (`initial`, `nudge`, or `postSnooze`).
  required final ReminderTriggerKind kind,

  /// Whether iOS may repeat this trigger daily at the same local wall-clock
  /// time (`DateTimeComponents.time`). Only `true` for daily habits whose base
  /// trigger for today has already passed so resolving early never fires a
  /// rogue notification today.
  final bool repeatsDaily = false,
}) {
  /// Creates an [IosScheduledTrigger].
  this;
}

/// Pure-Dart reminder scheduling engine mirroring Android Kotlin
/// `HabitReminderScheduleMath.kt` 1:1 and computing bounded 64-slot iOS
/// notification plans.
abstract final class ReminderScheduleEngine {
  /// Walks `1..7` days strictly after [fromDate] using DST-safe UTC calendar
  /// arithmetic and returns the first date scheduled by [schedule].
  static LocalDate nextScheduledDateAfter(
    HabitSchedule schedule,
    LocalDate fromDate,
  ) {
    for (int delta = 1; delta <= 7; delta++) {
      final LocalDate candidate = fromDate.addDays(delta);
      if (schedule.isScheduledOn(candidate)) {
        return candidate;
      }
    }
    return fromDate.addDays(1);
  }

  /// Computes the base `initial` trigger for the next scheduled day strictly
  /// after [afterDate].
  static PlannedReminderTrigger nextScheduledBaseTrigger({
    required ReminderHabitRule rule,
    required LocalDate afterDate,
    LocalWallClockEpochMsBuilder wallClockEpochMs =
        defaultLocalWallClockEpochMs,
  }) {
    final LocalDate nextDate = nextScheduledDateAfter(rule.schedule, afterDate);
    return PlannedReminderTrigger(
      triggerAtEpochMs: wallClockEpochMs(
        date: nextDate,
        hour: rule.hour,
        minute: rule.minute,
      ),
      kind: ReminderTriggerKind.initial,
    );
  }

  /// Computes the single next alarm trigger for [rule] at [nowEpochMs] (used
  /// during `syncHabit`, `reconcileAll`, boot, and timezone/time changes).
  static PlannedReminderTrigger computeNextAlarmTrigger({
    required ReminderHabitRule rule,
    required int nowEpochMs,
    bool rearmIfPastToday = false,
    LocalWallClockEpochMsBuilder wallClockEpochMs =
        defaultLocalWallClockEpochMs,
    LocalDateEpochExtractor localDateOf = defaultLocalDateOfEpochMs,
  }) {
    final LocalDate today = localDateOf(nowEpochMs);
    final String todayIso = today.toIsoDate();

    if (!rule.schedule.isScheduledOn(today)) {
      return nextScheduledBaseTrigger(
        rule: rule,
        afterDate: today,
        wallClockEpochMs: wallClockEpochMs,
      );
    }

    if (rule.resolvedDateIso == todayIso) {
      return nextScheduledBaseTrigger(
        rule: rule,
        afterDate: today,
        wallClockEpochMs: wallClockEpochMs,
      );
    }

    final int? snoozedUntil = rule.snoozedUntilEpochMs;
    if (rule.snoozedDateIso == todayIso &&
        snoozedUntil != null &&
        snoozedUntil > nowEpochMs &&
        localDateOf(snoozedUntil) == today) {
      return PlannedReminderTrigger(
        triggerAtEpochMs: snoozedUntil,
        kind: ReminderTriggerKind.postSnooze,
      );
    }

    final int baseTodayEpochMs = wallClockEpochMs(
      date: today,
      hour: rule.hour,
      minute: rule.minute,
    );
    if (nowEpochMs < baseTodayEpochMs) {
      return PlannedReminderTrigger(
        triggerAtEpochMs: baseTodayEpochMs,
        kind: ReminderTriggerKind.initial,
      );
    }

    final bool effectiveRearm = rearmIfPastToday || rule.rearmIfPastToday;
    final bool shouldResumeNudging =
        rule.baseTriggeredDateIso == todayIso ||
        effectiveRearm ||
        rule.snoozedDateIso == todayIso;

    if (shouldResumeNudging) {
      final int nextNudgeEpochMs = nowEpochMs + _kNudgeIntervalMs;
      if (localDateOf(nextNudgeEpochMs) == today) {
        return PlannedReminderTrigger(
          triggerAtEpochMs: nextNudgeEpochMs,
          kind: ReminderTriggerKind.nudge,
        );
      }
    }

    return nextScheduledBaseTrigger(
      rule: rule,
      afterDate: today,
      wallClockEpochMs: wallClockEpochMs,
    );
  }

  /// Evaluates an incoming alarm fire for [rule] at [nowEpochMs], deciding
  /// whether to notify right now, what state fields to persist, and which
  /// single next alarm to chain.
  static AlarmFireEvaluation evaluateAlarmFire({
    required ReminderHabitRule rule,
    required int nowEpochMs,
    required ReminderTriggerKind scheduledKind,
    LocalWallClockEpochMsBuilder wallClockEpochMs =
        defaultLocalWallClockEpochMs,
    LocalDateEpochExtractor localDateOf = defaultLocalDateOfEpochMs,
  }) {
    final LocalDate today = localDateOf(nowEpochMs);
    final String todayIso = today.toIsoDate();

    // Check 1: Unscheduled today or already resolved today -> suppress silently.
    if (!rule.schedule.isScheduledOn(today) ||
        rule.resolvedDateIso == todayIso) {
      return AlarmFireEvaluation(
        shouldNotify: false,
        notificationKind: null,
        nextBaseTriggeredDateIso: rule.baseTriggeredDateIso,
        nextSnoozedDateIso: null,
        nextSnoozedUntilEpochMs: null,
        nextTrigger: nextScheduledBaseTrigger(
          rule: rule,
          afterDate: today,
          wallClockEpochMs: wallClockEpochMs,
        ),
      );
    }

    // Check 2: Active future snooze today -> hold notification until expiry.
    final int? snoozedUntil = rule.snoozedUntilEpochMs;
    if (rule.snoozedDateIso == todayIso &&
        snoozedUntil != null &&
        nowEpochMs + kTriggerEarlyToleranceMs < snoozedUntil) {
      if (localDateOf(snoozedUntil) == today) {
        return AlarmFireEvaluation(
          shouldNotify: false,
          notificationKind: null,
          nextBaseTriggeredDateIso: rule.baseTriggeredDateIso,
          nextSnoozedDateIso: rule.snoozedDateIso,
          nextSnoozedUntilEpochMs: snoozedUntil,
          nextTrigger: PlannedReminderTrigger(
            triggerAtEpochMs: snoozedUntil,
            kind: ReminderTriggerKind.postSnooze,
          ),
        );
      }
      return AlarmFireEvaluation(
        shouldNotify: false,
        notificationKind: null,
        nextBaseTriggeredDateIso: rule.baseTriggeredDateIso,
        nextSnoozedDateIso: null,
        nextSnoozedUntilEpochMs: null,
        nextTrigger: nextScheduledBaseTrigger(
          rule: rule,
          afterDate: today,
          wallClockEpochMs: wallClockEpochMs,
        ),
      );
    }

    // Check 3: Delayed yesterday alarm firing past midnight (or clock moved
    // backward before today's base time) -> never fire a phantom alert.
    final int baseTodayEpochMs = wallClockEpochMs(
      date: today,
      hour: rule.hour,
      minute: rule.minute,
    );
    if (nowEpochMs + kTriggerEarlyToleranceMs < baseTodayEpochMs) {
      return AlarmFireEvaluation(
        shouldNotify: false,
        notificationKind: null,
        nextBaseTriggeredDateIso: rule.baseTriggeredDateIso,
        nextSnoozedDateIso: null,
        nextSnoozedUntilEpochMs: null,
        nextTrigger: PlannedReminderTrigger(
          triggerAtEpochMs: baseTodayEpochMs,
          kind: ReminderTriggerKind.initial,
        ),
      );
    }

    // Check 4: Due now -> deliver heads-up notification & chain single next
    // trigger (+5m today or next scheduled day across local midnight).
    final ReminderTriggerKind notificationKind;
    if (rule.snoozedDateIso == todayIso && snoozedUntil != null) {
      notificationKind = ReminderTriggerKind.postSnooze;
    } else if (rule.baseTriggeredDateIso != todayIso &&
        scheduledKind == ReminderTriggerKind.initial) {
      notificationKind = ReminderTriggerKind.initial;
    } else {
      notificationKind = ReminderTriggerKind.nudge;
    }

    final int candidateEpochMs = nowEpochMs + _kNudgeIntervalMs;
    final PlannedReminderTrigger nextTrigger =
        localDateOf(candidateEpochMs) == today
        ? PlannedReminderTrigger(
            triggerAtEpochMs: candidateEpochMs,
            kind: ReminderTriggerKind.nudge,
          )
        : nextScheduledBaseTrigger(
            rule: rule,
            afterDate: today,
            wallClockEpochMs: wallClockEpochMs,
          );

    return AlarmFireEvaluation(
      shouldNotify: true,
      notificationKind: notificationKind,
      nextBaseTriggeredDateIso: todayIso,
      nextSnoozedDateIso: null,
      nextSnoozedUntilEpochMs: null,
      nextTrigger: nextTrigger,
    );
  }

  /// Evaluates tapping `"Snooze"` (`+30 min`) on [rule] at [nowEpochMs].
  ///
  /// When `now + 30 min` stays on today's local calendar date and the habit is
  /// still active/unresolved today, schedules `postSnooze` at `now + 30 min`.
  /// When `now + 30 min` crosses local midnight, cleanly ends today's nudges
  /// and arms the next scheduled day's base reminder.
  static SnoozeActionEvaluation evaluateSnoozeAction({
    required ReminderHabitRule rule,
    required int nowEpochMs,
    LocalWallClockEpochMsBuilder wallClockEpochMs =
        defaultLocalWallClockEpochMs,
    LocalDateEpochExtractor localDateOf = defaultLocalDateOfEpochMs,
  }) {
    final LocalDate today = localDateOf(nowEpochMs);
    final String todayIso = today.toIsoDate();
    final int snoozeUntilEpochMs = nowEpochMs + _kSnoozeDurationMs;

    if (localDateOf(snoozeUntilEpochMs) == today &&
        rule.schedule.isScheduledOn(today) &&
        rule.resolvedDateIso != todayIso) {
      return SnoozeActionEvaluation(
        nextBaseTriggeredDateIso: todayIso,
        nextSnoozedDateIso: todayIso,
        nextSnoozedUntilEpochMs: snoozeUntilEpochMs,
        nextTrigger: PlannedReminderTrigger(
          triggerAtEpochMs: snoozeUntilEpochMs,
          kind: ReminderTriggerKind.postSnooze,
        ),
      );
    }

    return SnoozeActionEvaluation(
      nextBaseTriggeredDateIso: null,
      nextSnoozedDateIso: null,
      nextSnoozedUntilEpochMs: null,
      nextTrigger: nextScheduledBaseTrigger(
        rule: rule,
        afterDate: today,
        wallClockEpochMs: wallClockEpochMs,
      ),
    );
  }

  /// Computes a deterministic iOS notification schedule strictly bounded to
  /// `<= [maxSlots]` (`64`) total pending triggers across [rules].
  ///
  /// Pass 1 reserves each habit's immediate next trigger and next-day safety
  /// base trigger; Pass 2 distributes remaining slots fairly round-robin for
  /// every-5-minute follow-up nudges stopping cleanly before local midnight.
  static List<IosScheduledTrigger> computeIosNotificationPlan({
    required List<ReminderHabitRule> rules,
    required int nowEpochMs,
    int maxSlots = kIosMaxPendingNotifications,
    LocalWallClockEpochMsBuilder wallClockEpochMs =
        defaultLocalWallClockEpochMs,
    LocalDateEpochExtractor localDateOf = defaultLocalDateOfEpochMs,
  }) {
    if (rules.isEmpty || maxSlots <= 0) {
      return const <IosScheduledTrigger>[];
    }

    final LocalDate today = localDateOf(nowEpochMs);
    final String todayIso = today.toIsoDate();
    final List<IosScheduledTrigger> plan = <IosScheduledTrigger>[];
    final List<_IosHabitCursor> cursors = <_IosHabitCursor>[];

    for (final ReminderHabitRule rule in rules) {
      final int baseTodayEpochMs = wallClockEpochMs(
        date: today,
        hour: rule.hour,
        minute: rule.minute,
      );
      final PlannedReminderTrigger? todayStart = _todayStartTriggerForIos(
        rule: rule,
        today: today,
        todayIso: todayIso,
        nowEpochMs: nowEpochMs,
        baseTodayEpochMs: baseTodayEpochMs,
        localDateOf: localDateOf,
      );
      final bool canRepeatDaily =
          rule.schedule.frequency == HabitFrequency.daily &&
          nowEpochMs >= baseTodayEpochMs;
      cursors.add(
        _IosHabitCursor(
          rule: rule,
          todayStart: todayStart,
          canRepeatDaily: canRepeatDaily,
        ),
      );
    }

    // Pass 1a: Reserve 1 immediate trigger per habit (today's due/snooze/nudge
    // trigger if active today, otherwise next scheduled day's base trigger).
    for (final _IosHabitCursor cursor in cursors) {
      if (plan.length >= maxSlots) {
        return List<IosScheduledTrigger>.unmodifiable(plan);
      }
      final PlannedReminderTrigger? todayStart = cursor.todayStart;
      if (todayStart != null) {
        plan.add(
          _buildIosTrigger(
            rule: cursor.rule,
            notificationId: iosNudgeNotificationIdForHabit(
              cursor.rule.habitId,
              0,
            ),
            trigger: todayStart,
            repeatsDaily: false,
          ),
        );
        cursor.nextNudgeIndex = 1;
        final int nextNudgeCandidate =
            todayStart.triggerAtEpochMs + _kNudgeIntervalMs;
        cursor.nextNudgeEpochMs = localDateOf(nextNudgeCandidate) == today
            ? nextNudgeCandidate
            : null;
      } else {
        final PlannedReminderTrigger futureBase = nextScheduledBaseTrigger(
          rule: cursor.rule,
          afterDate: today,
          wallClockEpochMs: wallClockEpochMs,
        );
        plan.add(
          _buildIosTrigger(
            rule: cursor.rule,
            notificationId: reminderBaseNotificationId(cursor.rule.habitId),
            trigger: futureBase,
            repeatsDaily: cursor.canRepeatDaily,
          ),
        );
        cursor.hasFutureBase = true;
      }
    }

    // Pass 1b: Reserve 1 next-scheduled-day safety base trigger for habits that
    // received a same-day trigger in Pass 1a.
    for (final _IosHabitCursor cursor in cursors) {
      if (plan.length >= maxSlots) {
        return List<IosScheduledTrigger>.unmodifiable(plan);
      }
      if (cursor.hasFutureBase) {
        continue;
      }
      final PlannedReminderTrigger futureBase = nextScheduledBaseTrigger(
        rule: cursor.rule,
        afterDate: today,
        wallClockEpochMs: wallClockEpochMs,
      );
      plan.add(
        _buildIosTrigger(
          rule: cursor.rule,
          notificationId: reminderBaseNotificationId(cursor.rule.habitId),
          trigger: futureBase,
          repeatsDaily: cursor.canRepeatDaily,
        ),
      );
      cursor.hasFutureBase = true;
    }

    // Pass 2: Distribute remaining slots fairly round-robin for 5-minute
    // follow-up nudges stopping strictly before local midnight (`00:00`).
    while (plan.length < maxSlots) {
      bool addedAny = false;
      for (final _IosHabitCursor cursor in cursors) {
        if (plan.length >= maxSlots) {
          break;
        }
        final int? nextEpochMs = cursor.nextNudgeEpochMs;
        if (nextEpochMs == null ||
            cursor.nextNudgeIndex >= kIosMaxPendingNotifications) {
          cursor.nextNudgeEpochMs = null;
          continue;
        }
        if (localDateOf(nextEpochMs) != today) {
          cursor.nextNudgeEpochMs = null;
          continue;
        }

        plan.add(
          _buildIosTrigger(
            rule: cursor.rule,
            notificationId: iosNudgeNotificationIdForHabit(
              cursor.rule.habitId,
              cursor.nextNudgeIndex,
            ),
            trigger: PlannedReminderTrigger(
              triggerAtEpochMs: nextEpochMs,
              kind: ReminderTriggerKind.nudge,
            ),
            repeatsDaily: false,
          ),
        );
        cursor.nextNudgeIndex += 1;
        final int following = nextEpochMs + _kNudgeIntervalMs;
        cursor.nextNudgeEpochMs = localDateOf(following) == today
            ? following
            : null;
        addedAny = true;
      }
      if (!addedAny) {
        break;
      }
    }

    return List<IosScheduledTrigger>.unmodifiable(plan);
  }

  static PlannedReminderTrigger? _todayStartTriggerForIos({
    required ReminderHabitRule rule,
    required LocalDate today,
    required String todayIso,
    required int nowEpochMs,
    required int baseTodayEpochMs,
    required LocalDateEpochExtractor localDateOf,
  }) {
    if (!rule.schedule.isScheduledOn(today) ||
        rule.resolvedDateIso == todayIso) {
      return null;
    }

    final int? snoozedUntil = rule.snoozedUntilEpochMs;
    if (rule.snoozedDateIso == todayIso && snoozedUntil != null) {
      if (snoozedUntil > nowEpochMs) {
        return localDateOf(snoozedUntil) == today
            ? PlannedReminderTrigger(
                triggerAtEpochMs: snoozedUntil,
                kind: ReminderTriggerKind.postSnooze,
              )
            : null;
      }
      final int resumeNudge = nowEpochMs + _kNudgeIntervalMs;
      return localDateOf(resumeNudge) == today
          ? PlannedReminderTrigger(
              triggerAtEpochMs: resumeNudge,
              kind: ReminderTriggerKind.nudge,
            )
          : null;
    }

    if (nowEpochMs < baseTodayEpochMs) {
      return PlannedReminderTrigger(
        triggerAtEpochMs: baseTodayEpochMs,
        kind: ReminderTriggerKind.initial,
      );
    }

    if (rule.baseTriggeredDateIso != todayIso && !rule.rearmIfPastToday) {
      return null;
    }
    final int nextNudge = nowEpochMs + _kNudgeIntervalMs;
    return localDateOf(nextNudge) == today
        ? PlannedReminderTrigger(
            triggerAtEpochMs: nextNudge,
            kind: ReminderTriggerKind.nudge,
          )
        : null;
  }

  /// Returns `true` if at least one active (`!isArchived`) habit in [habits] is
  /// scheduled on [date] and is not present in [resolvedDateHabitIds].
  static bool hasUnresolvedHabitsOnDate({
    required List<Habit> habits,
    required LocalDate date,
    required Set<String> resolvedDateHabitIds,
  }) {
    for (final Habit habit in habits) {
      if (habit.isArchived) {
        continue;
      }
      if (!habit.schedule.isScheduledOn(date)) {
        continue;
      }
      if (!resolvedDateHabitIds.contains(habit.id)) {
        return true;
      }
    }
    return false;
  }

  /// Computes the conditional iOS End-of-Day notification trigger and whether
  /// it may use `DateTimeComponents.time` (`repeatsDaily`).
  ///
  /// Returns `null` when [activeHabits] contains zero non-archived habits.
  /// Sets `repeatsDaily` to `false` whenever `!hasUnresolvedToday` and
  /// `nowEpochMs < baseTodayEpochMs` so iOS `DateTimeComponents.time` never
  /// fires a rogue trigger today.
  static ({int triggerAtEpochMs, bool repeatsDaily})?
  computeIosEndOfDayTrigger({
    required int hour,
    required int minute,
    required int nowEpochMs,
    required List<Habit> activeHabits,
    required Set<String> resolvedTodayHabitIds,
    LocalWallClockEpochMsBuilder wallClockEpochMs =
        defaultLocalWallClockEpochMs,
    LocalDateEpochExtractor localDateOf = defaultLocalDateOfEpochMs,
  }) {
    final List<Habit> active = <Habit>[
      for (final Habit habit in activeHabits)
        if (!habit.isArchived) habit,
    ];
    if (active.isEmpty) {
      return null;
    }

    final LocalDate today = localDateOf(nowEpochMs);
    final int baseTodayEpochMs = wallClockEpochMs(
      date: today,
      hour: hour,
      minute: minute,
    );
    final bool hasDailyActive = active.any(
      (Habit h) => h.schedule.frequency == HabitFrequency.daily,
    );
    final bool hasUnresolvedToday = hasUnresolvedHabitsOnDate(
      habits: active,
      date: today,
      resolvedDateHabitIds: resolvedTodayHabitIds,
    );

    if (hasUnresolvedToday && nowEpochMs < baseTodayEpochMs) {
      return (triggerAtEpochMs: baseTodayEpochMs, repeatsDaily: hasDailyActive);
    }

    LocalDate nextDate = today.addDays(1);
    for (int offset = 1; offset <= 7; offset++) {
      final LocalDate candidate = today.addDays(offset);
      if (active.any((Habit h) => h.schedule.isScheduledOn(candidate))) {
        nextDate = candidate;
        break;
      }
    }
    return (
      triggerAtEpochMs: wallClockEpochMs(
        date: nextDate,
        hour: hour,
        minute: minute,
      ),
      repeatsDaily: hasDailyActive && nowEpochMs >= baseTodayEpochMs,
    );
  }

  /// Evaluates an incoming daily end-of-day alarm fire at [nowEpochMs].
  ///
  /// When firing earlier than [kTriggerEarlyToleranceMs] before today's base
  /// wall-clock time (e.g., delayed yesterday alarm past midnight or clock
  /// moved backward), suppresses delivery (`shouldNotify: false`) and re-arms
  /// today's base timestamp if [hasUnresolvedToday] is `true`, or tomorrow's
  /// base timestamp if [hasUnresolvedToday] is `false`. At or after today's
  /// wall-clock window, notifies once iff [hasUnresolvedToday] is `true` and
  /// arms tomorrow's base timestamp.
  static ({bool shouldNotify, int nextTriggerEpochMs})
  evaluateEndOfDayAlarmFire({
    required int hour,
    required int minute,
    required int nowEpochMs,
    bool hasUnresolvedToday = true,
    LocalWallClockEpochMsBuilder wallClockEpochMs =
        defaultLocalWallClockEpochMs,
    LocalDateEpochExtractor localDateOf = defaultLocalDateOfEpochMs,
  }) {
    final LocalDate today = localDateOf(nowEpochMs);
    final int baseTodayEpochMs = wallClockEpochMs(
      date: today,
      hour: hour,
      minute: minute,
    );
    final int tomorrowBaseEpochMs = wallClockEpochMs(
      date: today.addDays(1),
      hour: hour,
      minute: minute,
    );
    if (nowEpochMs + kTriggerEarlyToleranceMs < baseTodayEpochMs) {
      return (
        shouldNotify: false,
        nextTriggerEpochMs: hasUnresolvedToday
            ? baseTodayEpochMs
            : tomorrowBaseEpochMs,
      );
    }
    return (
      shouldNotify: hasUnresolvedToday,
      nextTriggerEpochMs: tomorrowBaseEpochMs,
    );
  }

  static IosScheduledTrigger _buildIosTrigger({
    required ReminderHabitRule rule,
    required int notificationId,
    required PlannedReminderTrigger trigger,
    required bool repeatsDaily,
  }) {
    return IosScheduledTrigger(
      notificationId: notificationId,
      habitId: rule.habitId,
      title: rule.title,
      body: formatReminderNotificationBody(note: rule.note, kind: trigger.kind),
      triggerAtEpochMs: trigger.triggerAtEpochMs,
      kind: trigger.kind,
      repeatsDaily: repeatsDaily,
    );
  }
}

final class _IosHabitCursor {
  _IosHabitCursor({
    required this.rule,
    required this.todayStart,
    required this.canRepeatDaily,
  });

  final ReminderHabitRule rule;
  final PlannedReminderTrigger? todayStart;
  final bool canRepeatDaily;
  bool hasFutureBase = false;
  int nextNudgeIndex = 0;
  int? nextNudgeEpochMs;
}
