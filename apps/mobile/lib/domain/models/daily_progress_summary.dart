import 'local_date.dart';

/// Aggregated completion summary across all active habits for a single [date].
final class const DailyProgressSummary({
  /// Local calendar date represented by this summary.
  required final LocalDate date,

  /// Count of active habits scheduled for [date].
  required final int scheduledCount,

  /// Count of active habits both scheduled and completed on [date].
  required final int completedScheduledCount,

  /// Count of active habits not scheduled on [date] but completed as a bonus.
  required final int bonusCompletedCount,
}) {
  /// Creates a [DailyProgressSummary].
  this;

  /// Combined count of scheduled and bonus completions on [date].
  int get totalCompletedCount => completedScheduledCount + bonusCompletedCount;

  /// Integer completion percentage (`0..100`) for scheduled habits.
  ///
  /// Pass `'$completionPercent'` to `LinearProgressIndicator.semanticsValue`.
  int get completionPercent => scheduledCount == 0
      ? 0
      : ((completedScheduledCount * 100) / scheduledCount).round().clamp(
          0,
          100,
        );

  /// Fractional progress (`0.0..1.0`) for `LinearProgressIndicator.value`.
  double get progressValue => scheduledCount == 0
      ? 0.0
      : (completedScheduledCount / scheduledCount).clamp(0.0, 1.0);

  /// Whether zero active habits are scheduled on [date].
  bool get isRestDay => scheduledCount == 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DailyProgressSummary &&
          date == other.date &&
          scheduledCount == other.scheduledCount &&
          completedScheduledCount == other.completedScheduledCount &&
          bonusCompletedCount == other.bonusCompletedCount);

  @override
  int get hashCode => Object.hash(
    date,
    scheduledCount,
    completedScheduledCount,
    bonusCompletedCount,
  );
}
