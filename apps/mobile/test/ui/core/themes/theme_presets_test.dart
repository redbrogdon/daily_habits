import 'package:checks/checks.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/themes/design_tokens.dart';
import 'package:daily_habits/ui/core/themes/theme_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('kDailyHabitsThemePresets', () {
    test('defines 10 uniquely named presets with multi-axis structural spread', () {
      check(kDailyHabitsThemePresets.length).equals(10);

      final Set<String> ids = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.id)
          .toSet();
      final Set<String> names = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.name)
          .toSet();
      check(ids.length).equals(10);
      check(names.length).equals(10);

      // Axis 1: Distinct light and dark primary & surface palettes.
      final Set<int> lightPrimaries = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.lightScheme.primary.toARGB32())
          .toSet();
      final Set<int> darkSurfaces = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.darkScheme.surface.toARGB32())
          .toSet();
      check(lightPrimaries.length).equals(10);
      check(darkSurfaces.length).equals(10);

      // Axis 2: Distinct typography weights and letter-spacing values.
      final Set<FontWeight> headingWeights = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.headingWeight)
          .toSet();
      final Set<double> headingTrackings = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.headingLetterSpacing)
          .toSet();
      check(headingWeights.length).isGreaterOrEqual(3);
      check(headingTrackings.length).isGreaterOrEqual(5);

      // Axis 3: Corner radii spanning 0px sharp to 20px+ / pill controls.
      final List<double> cardRadii = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.tokens.radiusMd)
          .toList();
      final List<double> buttonRadii = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.tokens.radiusButton)
          .toList();
      check(cardRadii).contains(0);
      check(cardRadii.any((double r) => r >= 20)).isTrue;
      check(buttonRadii.any((double r) => r >= 999)).isTrue;

      // Axis 4: Border widths & elevations varying from 0px tonal to 2px sharp.
      final Set<double> borderWidths = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.tokens.borderWidth)
          .toSet();
      final Set<double> elevations = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.tokens.cardElevation)
          .toSet();
      check(borderWidths).contains(0);
      check(borderWidths).contains(2);
      check(elevations.length).isGreaterOrEqual(3);

      // Axis 5: Spacing density spanning compact, comfortable, and airy.
      final List<double> spacingUnits = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.tokens.spacingUnit)
          .toList();
      check(spacingUnits.any((double s) => s <= 7.0)).isTrue;
      check(spacingUnits.any((double s) => s == 8.0)).isTrue;
      check(spacingUnits.any((double s) => s >= 9.5)).isTrue;

      // Axis 6: Motion timing spanning brisk (<=120ms) to expressive (>=280ms).
      final List<int> standardMotionMs = kDailyHabitsThemePresets
          .map((DesignThemePreset p) => p.tokens.motionStandard.inMilliseconds)
          .toList();
      check(standardMotionMs.any((int ms) => ms <= 120)).isTrue;
      check(standardMotionMs.any((int ms) => ms >= 280)).isTrue;
    });

    test(
      'passes WCAG 2.1 AA contrast for every preset in Light and Dark modes',
      () {
        for (final DesignThemePreset preset in kDailyHabitsThemePresets) {
          for (final Brightness brightness in Brightness.values) {
            final ColorScheme scheme = brightness == Brightness.dark
                ? preset.darkScheme
                : preset.lightScheme;
            final AppSemanticColors semantics = brightness == Brightness.dark
                ? preset.darkSemanticColors
                : preset.lightSemanticColors;
            final String label = '${preset.name} (${brightness.name})';

            check(
              because: '$label: onSurface on surface >= 4.5:1',
              wcagContrastRatio(scheme.onSurface, scheme.surface),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: onSurfaceVariant on surface >= 4.5:1',
              wcagContrastRatio(scheme.onSurfaceVariant, scheme.surface),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: onPrimary on primary >= 4.5:1',
              wcagContrastRatio(scheme.onPrimary, scheme.primary),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: onSecondary on secondary >= 4.5:1',
              wcagContrastRatio(scheme.onSecondary, scheme.secondary),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: onError on error >= 4.5:1',
              wcagContrastRatio(scheme.onError, scheme.error),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: outline on surface >= 3.0:1 (WCAG 1.4.11)',
              wcagContrastRatio(scheme.outline, scheme.surface),
            ).isGreaterOrEqual(3.0);

            check(
              because: '$label: outline on surfaceContainerLow >= 3.0:1',
              wcagContrastRatio(scheme.outline, scheme.surfaceContainerLow),
            ).isGreaterOrEqual(3.0);

            check(
              because: '$label: onSurface on surfaceContainerLow >= 4.5:1',
              wcagContrastRatio(scheme.onSurface, scheme.surfaceContainerLow),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: onSurface on surfaceContainer >= 4.5:1',
              wcagContrastRatio(scheme.onSurface, scheme.surfaceContainer),
            ).isGreaterOrEqual(4.5);

            check(
              because:
                  '$label: onSurfaceVariant on surfaceContainerLow >= 4.5:1',
              wcagContrastRatio(
                scheme.onSurfaceVariant,
                scheme.surfaceContainerLow,
              ),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: onSurfaceVariant on surfaceContainer >= 4.5:1',
              wcagContrastRatio(
                scheme.onSurfaceVariant,
                scheme.surfaceContainer,
              ),
            ).isGreaterOrEqual(4.5);

            check(
              because:
                  '$label: onPrimaryContainer on primaryContainer >= 4.5:1',
              wcagContrastRatio(
                scheme.onPrimaryContainer,
                scheme.primaryContainer,
              ),
            ).isGreaterOrEqual(4.5);

            check(
              because:
                  '$label: onSecondaryContainer on secondaryContainer >= 4.5:1',
              wcagContrastRatio(
                scheme.onSecondaryContainer,
                scheme.secondaryContainer,
              ),
            ).isGreaterOrEqual(4.5);

            check(
              because: '$label: onErrorContainer on errorContainer >= 4.5:1',
              wcagContrastRatio(scheme.onErrorContainer, scheme.errorContainer),
            ).isGreaterOrEqual(4.5);

            check(
              because:
                  '$label: onSuccessContainer on successContainer >= 4.5:1',
              wcagContrastRatio(
                semantics.onSuccessContainer,
                semantics.successContainer,
              ),
            ).isGreaterOrEqual(4.5);

            check(
              because:
                  '$label: onWarningContainer on warningContainer >= 4.5:1',
              wcagContrastRatio(
                semantics.onWarningContainer,
                semantics.warningContainer,
              ),
            ).isGreaterOrEqual(4.5);
          }
        }
      },
    );
  });

  group('AppTheme & DesignTokens', () {
    test('defaults to Nordic Calm and attaches token extensions', () {
      check(AppTheme.defaultPreset.id).equals('nordic-calm');

      final ThemeData lightTheme = AppTheme.light();
      final ThemeData darkTheme = AppTheme.dark();

      check(lightTheme.extension<AppDesignTokens>()).isNotNull();
      check(lightTheme.extension<AppSemanticColors>()).isNotNull();
      check(darkTheme.extension<AppDesignTokens>()).isNotNull();
      check(darkTheme.extension<AppSemanticColors>()).isNotNull();

      // Resting input border uses ColorScheme.outline (WCAG 1.4.11).
      final InputBorder? enabledBorder =
          lightTheme.inputDecorationTheme.enabledBorder;
      check(enabledBorder)
          .isA<OutlineInputBorder>()
          .has('borderColor', (OutlineInputBorder b) => b.borderSide.color)
          .equals(lightTheme.colorScheme.outline);
    });

    test('lerps AppDesignTokens and AppSemanticColors smoothly', () {
      final AppDesignTokens a = kDailyHabitsThemePresets[5].tokens;
      final AppDesignTokens b = kDailyHabitsThemePresets[6].tokens;
      final AppDesignTokens mid = a.lerp(b, 0.5);

      check(mid.radiusMd).equals((a.radiusMd + b.radiusMd) / 2);
      check(mid.spacingUnit).equals((a.spacingUnit + b.spacingUnit) / 2);

      final AppSemanticColors sMid = AppSemanticColors.fallbackLight.lerp(
        AppSemanticColors.fallbackDark,
        0.5,
      );
      check(sMid.successContainer).isNotNull();
    });
  });
}
