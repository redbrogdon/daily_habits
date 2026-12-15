import 'package:checks/checks.dart';
import 'package:daily_habits/domain/models/habit_appearance.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/themes/design_tokens.dart';
import 'package:daily_habits/ui/core/themes/habit_appearance_tokens.dart';
import 'package:daily_habits/ui/core/themes/habit_color_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('HabitIconPresentation & HabitColorPresentation', () {
    test('maps all 12 HabitIcons to distinct IconData glyphs and labels', () {
      final Set<int> codePoints = <int>{};
      final Set<String> labels = <String>{};

      for (final HabitIcon icon in HabitIcon.values) {
        check(icon.label.trim()).isNotEmpty;
        check(labels.add(icon.label)).isTrue;
        check(codePoints.add(icon.iconData.codePoint)).isTrue;
      }

      // Default icon must be star_rounded and never collide with checkmarks.
      check(HabitIcon.general.iconData).equals(Icons.star_rounded);
      check(HabitIcon.general.iconData == Icons.check).isFalse;
      check(HabitIcon.general.iconData == Icons.check_circle).isFalse;
    });

    test(
      'maps all 10 HabitColors to distinct accents (Light & Dark) and labels',
      () {
        final Set<String> labels = <String>{};
        final Set<int> lightAccents = <int>{};
        final Set<int> darkAccents = <int>{};

        for (final HabitColor color in HabitColor.values) {
          check(color.label.trim()).isNotEmpty;
          check(labels.add(color.label)).isTrue;

          final HabitColorTokens light = color.tokensFor(Brightness.light);
          final HabitColorTokens dark = color.tokensFor(Brightness.dark);
          check(light)
              .equals(HabitColorPalette.resolve(color, Brightness.light));
          check(dark).equals(HabitColorPalette.resolve(color, Brightness.dark));
          check(
            light.hashCode,
          ).equals(HabitColorPalette.resolve(color, Brightness.light).hashCode);
          check(light == dark).isFalse;

          check(lightAccents.add(light.accent.toARGB32())).isTrue;
          check(darkAccents.add(dark.accent.toARGB32())).isTrue;
        }
      },
    );
  });

  group('HabitColorPalette WCAG 2.1 AA mechanical contrast matrix', () {
    test('aligns HabitColor.pine with Nordic Calm primary and HabitColor.slate '
        'with Nordic Calm secondary in both Light and Dark modes', () {
      final DesignThemePreset nordic = AppTheme.defaultPreset;
      for (final Brightness brightness in Brightness.values) {
        final ColorScheme scheme = brightness == Brightness.dark
            ? nordic.darkScheme
            : nordic.lightScheme;

        final HabitColorTokens pine = HabitColorPalette.resolve(
          HabitColor.pine,
          brightness,
        );
        check(pine.accent).equals(scheme.primary);
        check(pine.onAccent).equals(scheme.onPrimary);
        check(pine.container).equals(scheme.primaryContainer);
        check(pine.onContainer).equals(scheme.onPrimaryContainer);

        final HabitColorTokens slate = HabitColorPalette.resolve(
          HabitColor.slate,
          brightness,
        );
        check(slate.accent).equals(scheme.secondary);
        check(slate.onAccent).equals(scheme.onSecondary);
        check(slate.container).equals(scheme.secondaryContainer);
        check(slate.onContainer).equals(scheme.onSecondaryContainer);
      }
    });

    test('passes all 6 WCAG 2.1 AA contrast pairs across all 10 HabitColors in '
        'Light and Dark Nordic Calm modes, plus muted badge & selected-date ring', () {
      final DesignThemePreset nordic = AppTheme.defaultPreset;

      for (final Brightness brightness in Brightness.values) {
        final ColorScheme scheme = brightness == Brightness.dark
            ? nordic.darkScheme
            : nordic.lightScheme;

        // Muted archived badge treatment (zero Opacity fading).
        check(
          because:
              'Muted badge (${brightness.name}): onSurfaceVariant on '
              'surfaceContainerHigh >= 4.5:1',
          wcagContrastRatio(
            scheme.onSurfaceVariant,
            scheme.surfaceContainerHigh,
          ),
        ).isGreaterOrEqual(4.5);

        // Selected-date calendar ring contrast on surface.
        check(
          because:
              'Selected ring (${brightness.name}): onSurface on surface >= 4.5:1',
          wcagContrastRatio(scheme.onSurface, scheme.surface),
        ).isGreaterOrEqual(4.5);

        for (final HabitColor color in HabitColor.values) {
          final HabitColorTokens tokens = HabitColorPalette.resolve(
            color,
            brightness,
          );
          final String label = '${color.label} (${brightness.name})';

          check(
            because: '$label: onAccent over accent >= 4.5:1',
            wcagContrastRatio(tokens.onAccent, tokens.accent),
          ).isGreaterOrEqual(4.5);

          check(
            because: '$label: onContainer over container >= 4.5:1',
            wcagContrastRatio(tokens.onContainer, tokens.container),
          ).isGreaterOrEqual(4.5);

          check(
            because: '$label: accent over surface >= 3.0:1',
            wcagContrastRatio(tokens.accent, scheme.surface),
          ).isGreaterOrEqual(3.0);

          check(
            because: '$label: accent over surfaceContainerLow >= 3.0:1',
            wcagContrastRatio(tokens.accent, scheme.surfaceContainerLow),
          ).isGreaterOrEqual(3.0);

          check(
            because: '$label: accent over surfaceContainer >= 3.0:1',
            wcagContrastRatio(tokens.accent, scheme.surfaceContainer),
          ).isGreaterOrEqual(3.0);

          check(
            because: '$label: accent over container >= 3.0:1',
            wcagContrastRatio(tokens.accent, tokens.container),
          ).isGreaterOrEqual(3.0);

          // Selected-date 2px scheme.onSurface ring contrasts cleanly against
          // every habit's pending container background.
          check(
            because: '$label: onSurface selected ring over container >= 3.0:1',
            wcagContrastRatio(scheme.onSurface, tokens.container),
          ).isGreaterOrEqual(3.0);
        }
      }
    });
  });
}
