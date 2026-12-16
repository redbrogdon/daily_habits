import '../domain/logic/habit_validator.dart';

/// Declarative route path constants and URI builders for Daily Habits.
abstract final class Routes {
  /// Shell Branch 0: Today Checklist screen.
  static const String home = '/';

  /// Shell Branch 1: History & Streaks screen.
  static const String history = '/history';

  /// Shell Branch 2: Settings screen.
  static const String settings = '/settings';

  /// Push route: Archived habits management sub-screen under Settings.
  static const String settingsArchived = '/settings/archived';

  /// Top-level push route: Create Habit form (always opens blank).
  static const String habitNew = '/habits/new';

  /// Top-level push route pattern: Habit Detail screen.
  static const String habitDetailPattern = '/habits/:habitId';

  /// Top-level push route pattern: Edit Habit form.
  static const String habitEditPattern = '/habits/:habitId/edit';

  /// Debug-only route rendering the 10-theme design system workbench.
  static const String designSystem = '/dev/design-system';

  /// Builds the concrete Habit Detail path for [habitId], falling back to
  /// [home] if [habitId] fails strict URL-segment validation.
  static String habitDetail(String habitId) {
    if (!HabitValidator.isValidHabitId(habitId)) {
      return home;
    }
    return '/habits/$habitId';
  }

  /// Builds the concrete Edit Habit path for [habitId], falling back to
  /// [home] if [habitId] fails strict URL-segment validation.
  static String habitEdit(String habitId) {
    if (!HabitValidator.isValidHabitId(habitId)) {
      return home;
    }
    return '/habits/$habitId/edit';
  }
}
