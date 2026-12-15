import 'package:material_ui/material_ui.dart';

import 'design_tokens.dart';
import 'theme_presets.dart';

/// Material 3 light and dark theme factory for Daily Habits.
///
/// Uses [defaultPreset] (`Nordic Calm`, locked via `/dev/design-system`) to
/// build complete light and dark [ThemeData] bundles with [AppDesignTokens]
/// and [AppSemanticColors].
abstract final class AppTheme {
  /// Locked default theme preset for Daily Habits (`Nordic Calm`).
  static DesignThemePreset get defaultPreset => kDailyHabitsThemePresets[1];

  /// Light [ThemeData] built from [defaultPreset].
  static ThemeData light({TargetPlatform? platform}) => defaultPreset
      .buildThemeData(brightness: Brightness.light, platform: platform);

  /// Dark [ThemeData] built from [defaultPreset].
  static ThemeData dark({TargetPlatform? platform}) => defaultPreset
      .buildThemeData(brightness: Brightness.dark, platform: platform);
}
