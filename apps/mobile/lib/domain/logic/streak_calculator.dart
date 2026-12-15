import '../models/daily_progress_summary.dart';
import '../models/habit.dart';
import '../models/habit_streak_summary.dart';
import '../models/local_date.dart';

/// Pure deterministic streak, day-state, and daily progress calculator.
abstract final class StreakCalculator {
  /// Classifies a single calendar [date] for [habit] relative to [today].
  ///
  /// When [isSkippedToday] is `true`, [date] equals [today], [habit] is
  /// scheduled on [date], and [date] is not in [completedDates], returns
  /// [HabitDayState.missed] instead of [HabitDayState.pending].
  static HabitDayState classifyDay({
    required Habit habit,
    required LocalDate date,
    required Set<LocalDate> completedDates,
    required LocalDate today,
    bool isSkippedToday = false,
  }) {
    if (date.isAfter(today)) {
      return HabitDayState.future;
    }
    if (completedDates.contains(date)) {
      return HabitDayState.completed;
    }
    if (date == today && habit.schedule.isScheduledOn(date)) {
      return isSkippedToday ? HabitDayState.missed : HabitDayState.pending;
    }
    if (date.isBefore(habit.createdLocalDate)) {
      return HabitDayState.beforeCreated;
    }
    if (habit.schedule.isScheduledOn(date)) {
      return HabitDayState.missed;
    }
    return HabitDayState.notScheduled;
  }

  /// Computes the active consecutive completion streak for [habit] on [today].
  ///
  /// Honors today-pending grace (walking back from `today - 1` when today is
  /// not yet checked off) unless [isSkippedToday] is `true` on a scheduled
  /// [today] without a completion, in which case grace forfeits immediately
  /// (`0`). Skips unscheduled rest days without breaking the active run and
  /// ignores completion dates strictly after [today].
  static int computeCurrentStreak({
    required Habit habit,
    required Set<LocalDate> completedDates,
    required LocalDate today,
    bool isSkippedToday = false,
  }) {
    final Set<LocalDate> validCompleted = _filterNonFuture(
      completedDates,
      today,
    );
    if (validCompleted.isEmpty) {
      return 0;
    }
    if (isSkippedToday &&
        habit.schedule.isScheduledOn(today) &&
        !validCompleted.contains(today)) {
      return 0;
    }

    final LocalDate earliest = validCompleted.reduce(
      (LocalDate a, LocalDate b) => a.isBefore(b) ? a : b,
    );
    LocalDate cursor = validCompleted.contains(today)
        ? today
        : today.addDays(-1);
    int streak = 0;

    while (!cursor.isBefore(earliest)) {
      if (validCompleted.contains(cursor)) {
        streak += 1;
        cursor = cursor.addDays(-1);
      } else if (!habit.schedule.isScheduledOn(cursor)) {
        cursor = cursor.addDays(-1);
      } else {
        break;
      }
    }

    return streak;
  }

  /// Computes the longest historical consecutive completion streak for [habit]
  /// on dates `<= today`, guaranteed `>= currentStreak`.
  static int computeBestStreak({
    required Habit habit,
    required Set<LocalDate> completedDates,
    required LocalDate today,
  }) {
    final Set<LocalDate> validCompleted = _filterNonFuture(
      completedDates,
      today,
    );
    if (validCompleted.isEmpty) {
      return 0;
    }

    final List<LocalDate> sorted = validCompleted.toList()..sort();
    int best = 1;
    int run = 1;

    for (int i = 1; i < sorted.length; i++) {
      final bool missedScheduledBetween = _hasMissedScheduledDayBetween(
        schedule: habit.schedule,
        startExclusive: sorted[i - 1],
        endExclusive: sorted[i],
      );
      if (!missedScheduledBetween) {
        run += 1;
      } else {
        run = 1;
      }
      if (run > best) {
        best = run;
      }
    }

    return best;
  }

  /// Produces the full [HabitStreakSummary] including the ordered 7-day strip
  /// `[today - 6, ..., today]`.
  ///
  /// When [isSkippedToday] is `true`, forwards it to both
  /// [computeCurrentStreak] and [classifyDay] while leaving `bestStreak` and
  /// `totalCompletions` purely driven by [completedDates].
  static HabitStreakSummary summarizeHabit({
    required Habit habit,
    required Set<LocalDate> completedDates,
    required LocalDate today,
    bool isSkippedToday = false,
  }) {
    final Set<LocalDate> validCompleted = _filterNonFuture(
      completedDates,
      today,
    );
    final int currentStreak = computeCurrentStreak(
      habit: habit,
      completedDates: validCompleted,
      today: today,
      isSkippedToday: isSkippedToday,
    );
    final int bestStreak = computeBestStreak(
      habit: habit,
      completedDates: validCompleted,
      today: today,
    );
    final List<HabitDayStatus> last7Days = List<HabitDayStatus>.generate(7, (
      int index,
    ) {
      final LocalDate day = today.addDays(index - 6);
      return HabitDayStatus(
        date: day,
        state: classifyDay(
          habit: habit,
          date: day,
          completedDates: validCompleted,
          today: today,
          isSkippedToday: isSkippedToday,
        ),
      );
    }, growable: false);

    return HabitStreakSummary(
      currentStreak: currentStreak,
      bestStreak: bestStreak,
      totalCompletions: validCompleted.length,
      last7Days: List<HabitDayStatus>.unmodifiable(last7Days),
    );
  }

  /// Computes [DailyProgressSummary] across active habits for [date].
  ///
  /// Archived habits are automatically excluded even if passed in [habits].
  static DailyProgressSummary summarizeDay({
    required List<Habit> habits,
    required Set<String> completedHabitIds,
    required LocalDate date,
  }) {
    int scheduledCount = 0;
    int completedScheduledCount = 0;
    int bonusCompletedCount = 0;

    for (final Habit habit in habits) {
      if (habit.isArchived) {
        continue;
      }
      final bool scheduled = habit.schedule.isScheduledOn(date);
      final bool completed = completedHabitIds.contains(habit.id);
      if (scheduled) {
        scheduledCount += 1;
        if (completed) {
          completedScheduledCount += 1;
        }
      } else if (completed) {
        bonusCompletedCount += 1;
      }
    }

    return DailyProgressSummary(
      date: date,
      scheduledCount: scheduledCount,
      completedScheduledCount: completedScheduledCount,
      bonusCompletedCount: bonusCompletedCount,
    );
  }

  /// Computes the integer completion percentage (`0..100`) across scheduled
  /// occurrences in the trailing `[today - (days - 1), ..., today]` window,
  /// or `null` when zero scheduled occurrences fall in the window.
  static int? computeWindowCompletionRate({
    required List<Habit> habits,
    required Map<LocalDate, Set<String>> completionsByDate,
    required LocalDate today,
    required int days,
  }) {
    if (days <= 0 || habits.isEmpty) {
      return null;
    }
    int totalScheduled = 0;
    int completedScheduled = 0;

    for (int offset = days - 1; offset >= 0; offset--) {
      final LocalDate date = today.addDays(-offset);
      final Set<String> doneOnDate =
          completionsByDate[date] ?? const <String>{};
      for (final Habit habit in habits) {
        if (!habit.schedule.isScheduledOn(date)) {
          continue;
        }
        final bool done = doneOnDate.contains(habit.id);
        if (date.isBefore(habit.createdLocalDate) && !done) {
          continue;
        }
        totalScheduled += 1;
        if (done) {
          completedScheduled += 1;
        }
      }
    }

    if (totalScheduled == 0) {
      return null;
    }
    return ((completedScheduled * 100) / totalScheduled).round().clamp(0, 100);
  }

  /// Counts total completions for [habits] within Gregorian [year]/[month] on
  /// dates `<= today`.
  static int countCompletionsInMonth({
    required List<Habit> habits,
    required Map<LocalDate, Set<String>> completionsByDate,
    required int year,
    required int month,
    required LocalDate today,
  }) {
    if (habits.isEmpty) {
      return 0;
    }
    final Set<String> scopedIds = <String>{
      for (final Habit habit in habits) habit.id,
    };
    int count = 0;
    for (final MapEntry<LocalDate, Set<String>> entry
        in completionsByDate.entries) {
      final LocalDate date = entry.key;
      if (date.year != year || date.month != month || date.isAfter(today)) {
        continue;
      }
      for (final String habitId in entry.value) {
        if (scopedIds.contains(habitId)) {
          count += 1;
        }
      }
    }
    return count;
  }

  static Set<LocalDate> _filterNonFuture(
    Set<LocalDate> dates,
    LocalDate today,
  ) {
    return <LocalDate>{
      for (final LocalDate d in dates)
        if (!d.isAfter(today)) d,
    };
  }

  static bool _hasMissedScheduledDayBetween({
    required HabitSchedule schedule,
    required LocalDate startExclusive,
    required LocalDate endExclusive,
  }) {
    LocalDate probe = startExclusive.addDays(1);
    while (probe.isBefore(endExclusive)) {
      if (schedule.isScheduledOn(probe)) {
        return true;
      }
      probe = probe.addDays(1);
    }
    return false;
  }
}
