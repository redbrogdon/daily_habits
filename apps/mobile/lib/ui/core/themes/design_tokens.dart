import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Structural non-color design tokens attached to [ThemeData.extensions].
///
/// Varying corner geometry, border weights, elevation, spacing density, and
/// motion timings alongside [ColorScheme] and [TextTheme] allows each theme
/// preset to express a distinct visual personality with zero external packages.
@immutable
final class const AppDesignTokens({
  /// Small corner radius used for badges, chips, and compact controls.
  required final double radiusSm,

  /// Medium corner radius used for inputs and standard cards.
  required final double radiusMd,

  /// Large corner radius used for dialogs, sheets, and hero containers.
  required final double radiusLg,

  /// Corner radius applied to primary, secondary, outline, and ghost buttons.
  required final double radiusButton,

  /// Hairline or structural border width (`0.0` for pure tonal/elevated depth).
  required final double borderWidth,

  /// Default Material surface elevation for primary cards.
  required final double cardElevation,

  /// Base spacing unit in logical pixels (`7.0` compact, `8.0` comfortable,
  /// `9.5` airy).
  required final double spacingUnit,

  /// Micro-interaction transition duration for toggles and state shifts.
  required final Duration motionFast,

  /// Standard container and layout transition duration.
  required final Duration motionStandard,

  /// Motion curve used for animated design-system transitions.
  final Curve motionCurve = Curves.easeOutCubic,
}) extends ThemeExtension<AppDesignTokens> {
  /// Creates an immutable set of structural [AppDesignTokens].
  this;

  /// Resolves [AppDesignTokens] from [context], falling back to [fallback] when
  /// no custom extension is registered on the ambient [ThemeData].
  static AppDesignTokens of(BuildContext context) {
    return Theme.of(context).extension<AppDesignTokens>() ?? fallback;
  }

  /// Balanced fallback tokens used when no preset extension is mounted.
  static const AppDesignTokens fallback = AppDesignTokens(
    radiusSm: 8,
    radiusMd: 12,
    radiusLg: 18,
    radiusButton: 12,
    borderWidth: 1,
    cardElevation: 1,
    spacingUnit: 8,
    motionFast: Duration(milliseconds: 140),
    motionStandard: Duration(milliseconds: 200),
  );

  @override
  AppDesignTokens copyWith({
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    double? radiusButton,
    double? borderWidth,
    double? cardElevation,
    double? spacingUnit,
    Duration? motionFast,
    Duration? motionStandard,
    Curve? motionCurve,
  }) {
    return AppDesignTokens(
      radiusSm: radiusSm ?? this.radiusSm,
      radiusMd: radiusMd ?? this.radiusMd,
      radiusLg: radiusLg ?? this.radiusLg,
      radiusButton: radiusButton ?? this.radiusButton,
      borderWidth: borderWidth ?? this.borderWidth,
      cardElevation: cardElevation ?? this.cardElevation,
      spacingUnit: spacingUnit ?? this.spacingUnit,
      motionFast: motionFast ?? this.motionFast,
      motionStandard: motionStandard ?? this.motionStandard,
      motionCurve: motionCurve ?? this.motionCurve,
    );
  }

  @override
  AppDesignTokens lerp(ThemeExtension<AppDesignTokens>? other, double t) {
    if (other is! AppDesignTokens) {
      return this;
    }
    return AppDesignTokens(
      radiusSm: _lerpDouble(from: radiusSm, to: other.radiusSm, t: t),
      radiusMd: _lerpDouble(from: radiusMd, to: other.radiusMd, t: t),
      radiusLg: _lerpDouble(from: radiusLg, to: other.radiusLg, t: t),
      radiusButton: _lerpDouble(
        from: radiusButton,
        to: other.radiusButton,
        t: t,
      ),
      borderWidth: _lerpDouble(from: borderWidth, to: other.borderWidth, t: t),
      cardElevation: _lerpDouble(
        from: cardElevation,
        to: other.cardElevation,
        t: t,
      ),
      spacingUnit: _lerpDouble(from: spacingUnit, to: other.spacingUnit, t: t),
      motionFast: t < 0.5 ? motionFast : other.motionFast,
      motionStandard: t < 0.5 ? motionStandard : other.motionStandard,
      motionCurve: t < 0.5 ? motionCurve : other.motionCurve,
    );
  }

  static double _lerpDouble({
    required double from,
    required double to,
    required double t,
  }) {
    return from + (to - from) * t;
  }
}

/// Brightness-aware semantic feedback colors complementing [ColorScheme].
///
/// Material 3 [ColorScheme] defines `error` roles but omits dedicated `success`
/// and `warning` surfaces; attaching these tokens as a [ThemeExtension] keeps
/// catalog badges and offline banners free of hardcoded hex literals.
@immutable
final class const AppSemanticColors({
  /// Background container color for success badges and confirmation states.
  required final Color successContainer,

  /// Foreground text and icon color rendered over [successContainer].
  required final Color onSuccessContainer,

  /// Background container color for reminder, warning, and offline banners.
  required final Color warningContainer,

  /// Foreground text and icon color rendered over [warningContainer].
  required final Color onWarningContainer,
}) extends ThemeExtension<AppSemanticColors> {
  /// Creates brightness-aware [AppSemanticColors].
  this;

  /// Resolves [AppSemanticColors] from [context], falling back to a light or
  /// dark AA-compliant default matching the ambient theme brightness.
  static AppSemanticColors of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppSemanticColors? registered = theme.extension<AppSemanticColors>();
    if (registered != null) {
      return registered;
    }
    return theme.brightness == Brightness.dark ? fallbackDark : fallbackLight;
  }

  /// AA-compliant default semantic colors for light surfaces.
  static const AppSemanticColors fallbackLight = AppSemanticColors(
    successContainer: Color(0xFFDCF2E4),
    onSuccessContainer: Color(0xFF114B2B),
    warningContainer: Color(0xFFFAECCC),
    onWarningContainer: Color(0xFF5A3B00),
  );

  /// AA-compliant default semantic colors for dark surfaces.
  static const AppSemanticColors fallbackDark = AppSemanticColors(
    successContainer: Color(0xFF153D28),
    onSuccessContainer: Color(0xFFA7EAC2),
    warningContainer: Color(0xFF473308),
    onWarningContainer: Color(0xFFF6D58E),
  );

  @override
  AppSemanticColors copyWith({
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warningContainer,
    Color? onWarningContainer,
  }) {
    return AppSemanticColors(
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) {
      return this;
    }
    return AppSemanticColors(
      successContainer:
          Color.lerp(successContainer, other.successContainer, t) ??
          successContainer,
      onSuccessContainer:
          Color.lerp(onSuccessContainer, other.onSuccessContainer, t) ??
          onSuccessContainer,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t) ??
          warningContainer,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t) ??
          onWarningContainer,
    );
  }
}

/// Complete candidate theme preset spanning light/dark palettes, typography,
/// geometry, elevation, spacing density, and motion timing.
@immutable
final class const DesignThemePreset({
  /// Stable slug identifier (e.g., `botanical-studio`).
  required final String id,

  /// Human-readable display title shown in the 10-theme workbench selector.
  required final String name,

  /// Concise summary describing the preset's aesthetic archetype and rhythm.
  required final String tagline,

  /// Semantic Material 3 light [ColorScheme].
  required final ColorScheme lightScheme,

  /// Semantic Material 3 dark [ColorScheme].
  required final ColorScheme darkScheme,

  /// Structural geometry, border, elevation, spacing, and motion tokens.
  required final AppDesignTokens tokens,

  /// Brightness-paired semantic feedback colors for light mode.
  final AppSemanticColors lightSemanticColors = AppSemanticColors.fallbackLight,

  /// Brightness-paired semantic feedback colors for dark mode.
  final AppSemanticColors darkSemanticColors = AppSemanticColors.fallbackDark,

  /// Optional platform font family applied across the preset's [TextTheme].
  final String? fontFamily,

  /// Weight applied to display, headline, and large title text styles.
  final FontWeight headingWeight = FontWeight.w700,

  /// Letter-spacing applied to headline and title text styles.
  final double headingLetterSpacing = -0.3,
}) {
  /// Creates a named [DesignThemePreset] spanning light and dark modes.
  this;

  /// Builds a complete Material 3 [ThemeData] for [brightness] and [platform].
  ///
  /// Uses [ColorScheme.outline] (never `outlineVariant`) for resting input and
  /// control borders to satisfy WCAG 1.4.11 (`>= 3:1` non-text contrast).
  ThemeData buildThemeData({
    required Brightness brightness,
    TargetPlatform? platform,
  }) {
    final bool isDark = brightness == Brightness.dark;
    final ColorScheme scheme = isDark ? darkScheme : lightScheme;
    final AppSemanticColors semanticColors = isDark
        ? darkSemanticColors
        : lightSemanticColors;
    final ThemeData base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      platform: platform,
    );

    final TextTheme textTheme = base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontWeight: headingWeight,
        letterSpacing: headingLetterSpacing,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: headingWeight,
        letterSpacing: headingLetterSpacing,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: headingWeight,
        letterSpacing: headingLetterSpacing * 0.75,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: headingWeight,
        letterSpacing: headingLetterSpacing * 0.5,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );

    final double controlStrokeWidth = math.max(1.0, tokens.borderWidth);
    final BorderSide cardBorderSide = tokens.borderWidth > 0
        ? BorderSide(color: scheme.outline, width: tokens.borderWidth)
        : BorderSide.none;
    final BorderRadius buttonRadius = BorderRadius.circular(
      tokens.radiusButton,
    );
    final EdgeInsetsGeometry buttonPadding = EdgeInsets.symmetric(
      horizontal: tokens.spacingUnit * 2.25,
      vertical: tokens.spacingUnit * 1.5,
    );

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[tokens, semanticColors],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: scheme.surfaceTint,
        elevation: 0,
        scrolledUnderElevation: tokens.borderWidth > 0 ? 0 : 1,
      ),
      cardTheme: CardThemeData(
        elevation: tokens.cardElevation,
        color: scheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          side: cardBorderSide,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusSm),
        ),
        side: BorderSide(color: scheme.outline, width: controlStrokeWidth),
        selectedColor: scheme.primaryContainer,
        labelStyle: textTheme.labelLarge?.copyWith(color: scheme.onSurface),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(
          color: scheme.onPrimaryContainer,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        contentPadding: EdgeInsets.symmetric(
          horizontal: tokens.spacingUnit * 2,
          vertical: tokens.spacingUnit * 1.75,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          borderSide: BorderSide(
            color: scheme.outline,
            width: controlStrokeWidth,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          borderSide: BorderSide(
            color: scheme.outline,
            width: controlStrokeWidth,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          borderSide: BorderSide(
            color: scheme.primary,
            width: math.max(2.0, tokens.borderWidth),
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          borderSide: BorderSide(
            color: scheme.error,
            width: math.max(1.5, tokens.borderWidth),
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          borderSide: BorderSide(
            color: scheme.error,
            width: math.max(2.0, tokens.borderWidth),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: buttonPadding,
          shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: buttonPadding,
          side: BorderSide(color: scheme.outline, width: controlStrokeWidth),
          shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: buttonPadding,
          shape: RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusLg),
          side: cardBorderSide,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(tokens.radiusLg),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outline, thickness: 1),
    );
  }
}

/// Interactive component state simulated across the design system workbench.
enum WorkbenchComponentState {
  /// Standard interactive resting state.
  idle('Idle'),

  /// In-flight async or skeleton loading state.
  loading('Loading'),

  /// Non-interactive disabled state.
  disabled('Disabled'),

  /// Validation or submission failure state.
  error('Error'),

  /// Degraded offline / cached connectivity state.
  offline('Offline');

  const WorkbenchComponentState(this.label);

  /// Short human-readable label displayed in the workbench inspector bar.
  final String label;
}

/// Computes the WCAG 2.1 contrast ratio (`1.0` to `21.0`) between
/// [foreground] and [background].
double wcagContrastRatio(Color foreground, Color background) {
  final double lumA = _relativeLuminance(foreground);
  final double lumB = _relativeLuminance(background);
  final double lighter = math.max(lumA, lumB);
  final double darker = math.min(lumA, lumB);
  return (lighter + 0.05) / (darker + 0.05);
}

double _relativeLuminance(Color color) {
  double linearize(double channel) {
    if (channel <= 0.03928) {
      return channel / 12.92;
    }
    return math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * linearize(color.r) +
      0.7152 * linearize(color.g) +
      0.0722 * linearize(color.b);
}
