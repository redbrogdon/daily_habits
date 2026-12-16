import 'package:material_ui/material_ui.dart';

import 'design_tokens.dart';
import 'theme_presets.dart';

/// Material 3 light and dark theme factory for Daily Habits.
///
/// Defaults to [defaultPreset] (`Nordic Calm`, locked via `/dev/design-system`)
/// and supports resolving any curated [DesignThemePreset] by `id` when
/// configured in Settings.
abstract final class AppTheme {
  /// Default theme preset for Daily Habits (`Nordic Calm`).
  static DesignThemePreset get defaultPreset => kDailyHabitsThemePresets[1];

  /// Resolves the [DesignThemePreset] matching [presetId], falling back to
  /// [defaultPreset] when [presetId] is `null` or unrecognized.
  static DesignThemePreset presetForId(String? presetId) {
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

  /// Light [ThemeData] built from [presetId] (defaults to [defaultPreset]).
  static ThemeData light({TargetPlatform? platform, String? presetId}) =>
      presetForId(presetId)
          .buildThemeData(brightness: Brightness.light, platform: platform);

  /// Dark [ThemeData] built from [presetId] (defaults to [defaultPreset]).
  static ThemeData dark({TargetPlatform? platform, String? presetId}) =>
      presetForId(presetId)
          .buildThemeData(brightness: Brightness.dark, platform: platform);
}
