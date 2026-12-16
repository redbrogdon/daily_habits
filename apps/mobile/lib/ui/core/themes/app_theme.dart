import 'package:material_ui/material_ui.dart';

import 'design_tokens.dart';
import 'theme_presets.dart';

/// Material 3 light and dark theme factory for Daily Habits.
///
/// Uses [defaultPreset] (`Nordic Calm`) by default or resolves a user-chosen
/// preset via [presetById] to build complete light and dark [ThemeData]
/// bundles with [AppDesignTokens] and [AppSemanticColors].
abstract final class AppTheme {
  /// Default theme preset for Daily Habits (`Nordic Calm`).
  static DesignThemePreset get defaultPreset => kDailyHabitsThemePresets[1];

  /// Resolves [presetId] from [kDailyHabitsThemePresets], falling back to
  /// [defaultPreset] when `null` or unrecognized.
  static DesignThemePreset presetById(String? presetId) {
    if (presetId == null) {
      return defaultPreset;
    }
    for (final DesignThemePreset preset in kDailyHabitsThemePresets) {
      if (preset.id == presetId) {
        return preset;
      }
    }
    return defaultPreset;
  }

  /// Light [ThemeData] built from [preset] (defaults to [defaultPreset]).
  static ThemeData light({
    DesignThemePreset? preset,
    TargetPlatform? platform,
  }) => (preset ?? defaultPreset).buildThemeData(
    brightness: Brightness.light,
    platform: platform,
  );

  /// Dark [ThemeData] built from [preset] (defaults to [defaultPreset]).
  static ThemeData dark({
    DesignThemePreset? preset,
    TargetPlatform? platform,
  }) => (preset ?? defaultPreset).buildThemeData(
    brightness: Brightness.dark,
    platform: platform,
  );
}
