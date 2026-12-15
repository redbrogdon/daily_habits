import 'local_date.dart';

/// Per-day visual and semantic completion status for a single habit.
enum HabitDayState {
  /// Habit was completed on this date (includes bonus unscheduled completions).
  completed,

  /// Date is `today`, habit is scheduled, and not yet completed.
  pending,

  /// Date is `< today`, `>= habit.createdLocalDate`, scheduled, and not completed.
  missed,

  /// Date is `<= today`, `>= habit.createdLocalDate`, not scheduled, and not completed.
  notScheduled,

  /// Date is `< habit.createdLocalDate` and not completed (avoids false missed
  /// dots on new habits).
  beforeCreated,

  /// Date is `> today` (future calendar cells; non-interactive).
  future,
}

/// Pair associating a local calendar [date] with its [HabitDayState].
final class const HabitDayStatus({
  /// Calendar date represented by this status entry.
  required final LocalDate date,

  /// Classified completion state for [date].
  required final HabitDayState state,
}) {
  /// Creates a [HabitDayStatus].
  this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HabitDayStatus && date == other.date && state == other.state);

  @override
  int get hashCode => Object.hash(date, state);
}

/// Deterministic streak and recent-activity summary for a single habit.
final class const HabitStreakSummary({
  /// Active consecutive completion run (`>= 0`).
  required final int currentStreak,

  /// Longest historical consecutive completion run (`>= currentStreak`).
  required final int bestStreak,

  /// Total logged completions for this habit on dates `<= today`.
  required final int totalCompletions,

  /// Ordered 7-day window `[today - 6, ..., today]` (oldest to newest).
  required final List<HabitDayStatus> last7Days,
}) {
  /// Creates a [HabitStreakSummary].
  this;
}
