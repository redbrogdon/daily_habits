import 'package:material_ui/material_ui.dart';

import '../../../domain/models/habit_appearance.dart';
import 'habit_color_palette.dart';

/// UI glyph and accessible label mapping for [HabitIcon].
extension HabitIconPresentation on HabitIcon {
  /// Material rounded [IconData] glyph rendered for this habit icon.
  IconData get iconData => switch (this) {
    HabitIcon.general => Icons.star_rounded,
    HabitIcon.diet => Icons.restaurant_rounded,
    HabitIcon.hydration => Icons.water_drop_rounded,
    HabitIcon.exercise => Icons.fitness_center_rounded,
    HabitIcon.walk => Icons.directions_walk_rounded,
    HabitIcon.medication => Icons.medication_rounded,
    HabitIcon.sleep => Icons.bedtime_rounded,
    HabitIcon.mindfulness => Icons.self_improvement_rounded,
    HabitIcon.reading => Icons.menu_book_rounded,
    HabitIcon.paperwork => Icons.description_rounded,
    HabitIcon.finance => Icons.savings_rounded,
    HabitIcon.home => Icons.home_rounded,
  };

  /// Concise human-readable and screen-reader label for this icon.
  String get label => switch (this) {
    HabitIcon.general => 'General',
    HabitIcon.diet => 'Diet',
    HabitIcon.hydration => 'Hydration',
    HabitIcon.exercise => 'Exercise',
    HabitIcon.walk => 'Walk',
    HabitIcon.medication => 'Medication',
    HabitIcon.sleep => 'Sleep',
    HabitIcon.mindfulness => 'Mindfulness',
    HabitIcon.reading => 'Reading',
    HabitIcon.paperwork => 'Paperwork',
    HabitIcon.finance => 'Finance',
    HabitIcon.home => 'Home',
  };
}

/// UI accessible label and token lookup helpers for [HabitColor].
extension HabitColorPresentation on HabitColor {
  /// Concise human-readable and screen-reader color name.
  String get label => switch (this) {
    HabitColor.pine => 'Pine',
    HabitColor.teal => 'Teal',
    HabitColor.ocean => 'Ocean',
    HabitColor.indigo => 'Indigo',
    HabitColor.plum => 'Plum',
    HabitColor.rose => 'Rose',
    HabitColor.terracotta => 'Terracotta',
    HabitColor.amber => 'Amber',
    HabitColor.olive => 'Olive',
    HabitColor.slate => 'Slate',
  };

  /// Resolves [HabitColorTokens] for [brightness].
  HabitColorTokens tokensFor(Brightness brightness) =>
      HabitColorPalette.resolve(this, brightness);
}
