/// Curated semantic icon identifier persisted on a [Habit].
///
/// Visual Material `IconData` glyphs and localized display labels are mapped in
/// `lib/ui/core/themes/habit_appearance_tokens.dart` so the domain layer stays
/// strictly pure Dart.
enum HabitIcon {
  /// Neutral default icon used for general habits and legacy v1 records.
  general(storageKey: 'general'),

  /// Meals, healthy breakfast, cooking, and nutrition habits.
  diet(storageKey: 'diet'),

  /// Water, tea, and daily hydration habits.
  hydration(storageKey: 'hydration'),

  /// Strength training, stretching, and structured workouts.
  exercise(storageKey: 'exercise'),

  /// Daily walk, step count, running, and outdoor movement.
  walk(storageKey: 'walk'),

  /// Prescriptions, vitamins, and supplements.
  medication(storageKey: 'medication'),

  /// Bedtime routines, wind-down, and sleep hygiene.
  sleep(storageKey: 'sleep'),

  /// Meditation, breathwork, journaling, and quiet reflection.
  mindfulness(storageKey: 'mindfulness'),

  /// Books, study, and daily learning.
  reading(storageKey: 'reading'),

  /// Bills, forms, inbox cleanup, and administrative paperwork.
  paperwork(storageKey: 'paperwork'),

  /// Budgeting, saving, and expense check-ins.
  finance(storageKey: 'finance'),

  /// Tidying, dishes, plant care, and household chores.
  home(storageKey: 'home');

  /// Creates a [HabitIcon] with its canonical persisted [storageKey].
  const HabitIcon({required this.storageKey});

  /// Canonical default icon for new habits and legacy v1 records missing `icon`.
  static const HabitIcon defaultValue = HabitIcon.general;

  /// Stable lowercase string persisted in `dh_v1_habits`.
  final String storageKey;

  /// Parses [value] into a [HabitIcon], or returns `null` if unrecognized.
  static HabitIcon? tryFromStorageKey(String value) {
    for (final HabitIcon icon in HabitIcon.values) {
      if (icon.storageKey == value) {
        return icon;
      }
    }
    return null;
  }

  /// Strictly parses [value] into a [HabitIcon], throwing [FormatException]
  /// when [value] does not match any canonical [storageKey].
  static HabitIcon fromStorageKey(String value) {
    final HabitIcon? parsed = tryFromStorageKey(value);
    if (parsed == null) {
      throw FormatException('Unknown HabitIcon storageKey: "$value".');
    }
    return parsed;
  }
}

/// Curated semantic color identifier persisted on a [Habit].
///
/// Light and Dark WCAG 2.1 AA `Color` tokens are resolved in
/// `lib/ui/core/themes/habit_color_palette.dart` so persisted records remain
/// theme-adaptive and domain code remains pure Dart.
enum HabitColor {
  /// Default muted pine matching Nordic Calm's primary accent.
  pine(storageKey: 'pine'),

  /// Cool glacial sea-teal.
  teal(storageKey: 'teal'),

  /// Crisp fjord ocean blue.
  ocean(storageKey: 'ocean'),

  /// Deep dusk blue-violet.
  indigo(storageKey: 'indigo'),

  /// Nordic heather plum.
  plum(storageKey: 'plum'),

  /// Muted berry rose.
  rose(storageKey: 'rose'),

  /// Warm Nordic clay terracotta.
  terracotta(storageKey: 'terracotta'),

  /// Warm honey ochre amber.
  amber(storageKey: 'amber'),

  /// Botanical moss olive green.
  olive(storageKey: 'olive'),

  /// Calm Nordic slate matching Nordic Calm's secondary accent.
  slate(storageKey: 'slate');

  /// Creates a [HabitColor] with its canonical persisted [storageKey].
  const HabitColor({required this.storageKey});

  /// Canonical default color for new habits and legacy v1 records missing
  /// `color`.
  static const HabitColor defaultValue = HabitColor.pine;

  /// Stable lowercase string persisted in `dh_v1_habits`.
  final String storageKey;

  /// Parses [value] into a [HabitColor], or returns `null` if unrecognized.
  static HabitColor? tryFromStorageKey(String value) {
    for (final HabitColor color in HabitColor.values) {
      if (color.storageKey == value) {
        return color;
      }
    }
    return null;
  }

  /// Strictly parses [value] into a [HabitColor], throwing [FormatException]
  /// when [value] does not match any canonical [storageKey].
  static HabitColor fromStorageKey(String value) {
    final HabitColor? parsed = tryFromStorageKey(value);
    if (parsed == null) {
      throw FormatException('Unknown HabitColor storageKey: "$value".');
    }
    return parsed;
  }
}
