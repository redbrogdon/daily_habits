import 'package:material_ui/material_ui.dart';

import '../../../domain/models/habit_appearance.dart';

/// Brightness-specific WCAG 2.1 AA color tokens for a [HabitColor].
@immutable
final class const HabitColorTokens({
  /// High-contrast primary accent used for completed check-ins, completed
  /// calendar cells, pending borders, and swatch fills (`>= 3.0:1` against
  /// Nordic Calm surfaces & containers).
  required final Color accent,

  /// Foreground glyph/text color rendered over [accent] (`>= 4.5:1`).
  required final Color onAccent,

  /// Soft tonal container fill used for `HabitIconBadge` and pending day cells.
  required final Color container,

  /// Foreground icon/text color rendered over [container] (`>= 4.5:1`).
  required final Color onContainer,
}) {
  /// Creates an immutable [HabitColorTokens] bundle.
  this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HabitColorTokens &&
          accent == other.accent &&
          onAccent == other.onAccent &&
          container == other.container &&
          onContainer == other.onContainer);

  @override
  int get hashCode => Object.hash(accent, onAccent, container, onContainer);
}

/// Resolves brightness-aware WCAG 2.1 AA [HabitColorTokens] for every
/// [HabitColor] in the curated Nordic Calm palette.
abstract final class HabitColorPalette {
  /// Returns the [HabitColorTokens] for [color] in [brightness].
  static HabitColorTokens resolve(HabitColor color, Brightness brightness) {
    return brightness == Brightness.dark
        ? _resolveDark(color)
        : _resolveLight(color);
  }

  static HabitColorTokens _resolveLight(HabitColor color) => switch (color) {
    HabitColor.pine => const HabitColorTokens(
      accent: Color(0xFF2A5D52),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFD3E8E2),
      onContainer: Color(0xFF10342C),
    ),
    HabitColor.teal => const HabitColorTokens(
      accent: Color(0xFF13616C),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFCCEAEF),
      onContainer: Color(0xFF09343B),
    ),
    HabitColor.ocean => const HabitColorTokens(
      accent: Color(0xFF1E588A),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFD4E7F7),
      onContainer: Color(0xFF0D2F4D),
    ),
    HabitColor.indigo => const HabitColorTokens(
      accent: Color(0xFF444B8F),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFDFE2FA),
      onContainer: Color(0xFF1E2352),
    ),
    HabitColor.plum => const HabitColorTokens(
      accent: Color(0xFF6B437A),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFEDE0F3),
      onContainer: Color(0xFF391D45),
    ),
    HabitColor.rose => const HabitColorTokens(
      accent: Color(0xFF99354F),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFF9DCE3),
      onContainer: Color(0xFF521526),
    ),
    HabitColor.terracotta => const HabitColorTokens(
      accent: Color(0xFF9C4426),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFFADFD6),
      onContainer: Color(0xFF541E0B),
    ),
    HabitColor.amber => const HabitColorTokens(
      accent: Color(0xFF7F540E),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFF6E7C6),
      onContainer: Color(0xFF422900),
    ),
    HabitColor.olive => const HabitColorTokens(
      accent: Color(0xFF4B6128),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFDFEBCC),
      onContainer: Color(0xFF23320D),
    ),
    HabitColor.slate => const HabitColorTokens(
      accent: Color(0xFF435B6B),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFD9E6EF),
      onContainer: Color(0xFF1B2F3B),
    ),
  };

  static HabitColorTokens _resolveDark(HabitColor color) => switch (color) {
    HabitColor.pine => const HabitColorTokens(
      accent: Color(0xFF9CD4C5),
      onAccent: Color(0xFF0B2B24),
      container: Color(0xFF1D463D),
      onContainer: Color(0xFFD8F3EB),
    ),
    HabitColor.teal => const HabitColorTokens(
      accent: Color(0xFF86D2DC),
      onAccent: Color(0xFF072C32),
      container: Color(0xFF17454D),
      onContainer: Color(0xFFD2F2F7),
    ),
    HabitColor.ocean => const HabitColorTokens(
      accent: Color(0xFF93C8F5),
      onAccent: Color(0xFF092742),
      container: Color(0xFF193E61),
      onContainer: Color(0xFFD8EEFF),
    ),
    HabitColor.indigo => const HabitColorTokens(
      accent: Color(0xFFB6BDF5),
      onAccent: Color(0xFF171C47),
      container: Color(0xFF30366B),
      onContainer: Color(0xFFE4E7FF),
    ),
    HabitColor.plum => const HabitColorTokens(
      accent: Color(0xFFD7B4E6),
      onAccent: Color(0xFF2E1338),
      container: Color(0xFF4E2E5C),
      onContainer: Color(0xFFF2E4FA),
    ),
    HabitColor.rose => const HabitColorTokens(
      accent: Color(0xFFF2A6B8),
      onAccent: Color(0xFF450E1E),
      container: Color(0xFF6B2236),
      onContainer: Color(0xFFFFE2E9),
    ),
    HabitColor.terracotta => const HabitColorTokens(
      accent: Color(0xFFF4AE95),
      onAccent: Color(0xFF471808),
      container: Color(0xFF6B2D17),
      onContainer: Color(0xFFFFE5DC),
    ),
    HabitColor.amber => const HabitColorTokens(
      accent: Color(0xFFE6C17A),
      onAccent: Color(0xFF362100),
      container: Color(0xFF54390B),
      onContainer: Color(0xFFFAECD0),
    ),
    HabitColor.olive => const HabitColorTokens(
      accent: Color(0xFFB8CF93),
      onAccent: Color(0xFF1D2B08),
      container: Color(0xFF36471C),
      onContainer: Color(0xFFE4F2CE),
    ),
    HabitColor.slate => const HabitColorTokens(
      accent: Color(0xFFB4CCD9),
      onAccent: Color(0xFF132632),
      container: Color(0xFF29404F),
      onContainer: Color(0xFFDCEBF5),
    ),
  };
}

/// Resolves [HabitColorTokens] for [color] using the ambient [ThemeData]
/// brightness from [context].
HabitColorTokens habitColorTokensFor(BuildContext context, HabitColor color) {
  return HabitColorPalette.resolve(color, Theme.of(context).brightness);
}
