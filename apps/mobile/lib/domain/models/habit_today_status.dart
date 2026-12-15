/// Mutually exclusive check-in status for a habit on today's local calendar
/// date.
///
/// Only scheduled active habits may enter [skipped]; unscheduled active habits
/// transition strictly between [pending] and [completed] (bonus check-in).
enum HabitTodayStatus {
  /// Habit has neither been completed nor skipped today.
  pending,

  /// Habit has been marked completed today.
  completed,

  /// Scheduled habit has been explicitly skipped for today.
  ///
  /// Treated immediately as missed by streak and history calculations, and
  /// expires automatically at local midnight rollover.
  skipped,
}
