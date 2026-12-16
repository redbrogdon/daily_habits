import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../domain/models/habit_appearance.dart';
import '../themes/design_tokens.dart';
import '../themes/habit_appearance_tokens.dart';
import '../themes/habit_color_palette.dart';

/// Standard size presets for [HabitIconBadge].
enum HabitIconBadgeSize {
  /// Compact `32x32dp` container with `18dp` glyph (History day summary &
  /// narrow `200%` text-scale reflow).
  small,

  /// Standard `40x40dp` container with `22dp` glyph (Today & Archived habits cards).
  medium,

  /// Hero `48x48dp` container with `26dp` glyph (Habit Form preview & Detail
  /// overview header).
  large,
}

/// Rounded-square tonal badge rendering a habit's curated [HabitIcon] and
/// [HabitColor] with WCAG 2.1 AA contrast in Light and Dark modes.
///
/// Always wrapped in [ExcludeSemantics] because enclosing habit cards, rows,
/// and form previews announce the complete habit context without redundant
/// decorative icon fragments.
final class const HabitIconBadge({
  /// Curated semantic icon rendered inside the badge.
  required final HabitIcon icon,

  /// Curated semantic color palette token tinting the active badge.
  required final HabitColor color,

  /// Visual size preset (`small`, `medium`, or `large`).
  final HabitIconBadgeSize size = HabitIconBadgeSize.medium,

  /// Renders a neutral archived treatment (`surfaceContainerHigh` /
  /// `onSurfaceVariant` + `1px` `outlineVariant` border) with zero opacity
  /// fading so WCAG AA contrast stays intact.
  final bool muted = false,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitIconBadge].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final HabitColorTokens colorTokens = habitColorTokensFor(context, color);
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Duration duration = disableAnimations
        ? Duration.zero
        : tokens.motionFast;

    final (double boxSize, double iconSize, double radius) = switch (size) {
      HabitIconBadgeSize.small => (32.0, 18.0, tokens.radiusSm),
      HabitIconBadgeSize.medium => (40.0, 22.0, tokens.radiusSm),
      HabitIconBadgeSize.large => (48.0, 26.0, tokens.radiusMd),
    };

    final Color backgroundColor = muted
        ? scheme.surfaceContainerHigh
        : colorTokens.container;
    final Color foregroundColor = muted
        ? scheme.onSurfaceVariant
        : colorTokens.onContainer;
    final BorderSide borderSide;
    if (muted) {
      borderSide = BorderSide(color: scheme.outlineVariant, width: 1);
    } else if (tokens.borderWidth > 0) {
      borderSide = BorderSide(color: scheme.outline, width: tokens.borderWidth);
    } else {
      borderSide = BorderSide(
        color: colorTokens.accent.withValues(alpha: 0.22),
        width: 1,
      );
    }

    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: duration,
        curve: tokens.motionCurve,
        width: boxSize,
        height: boxSize,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(radius),
          border: Border.fromBorderSide(borderSide),
        ),
        child: Center(
          child: Icon(icon.iconData, size: iconSize, color: foregroundColor),
        ),
      ),
    );
  }
}

/// Inline responsive picker allowing the user to select one of the 12 curated
/// [HabitIcon] values.
///
/// Enforces `48x48dp` minimum touch targets, WCAG 1.4.11 resting `outline`
/// borders, reduced-motion compliance, and proper `Semantics`-outside-`InkWell`
/// + `ExcludeSemantics`-inside structure.
final class const HabitIconPicker({
  /// Currently selected habit icon.
  required final HabitIcon selectedIcon,

  /// Active habit color used to tint the selected icon tile.
  required final HabitColor activeColor,

  /// Callback invoked when an icon tile is tapped; pass `null` to disable.
  required final ValueChanged<HabitIcon>? onSelected,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitIconPicker].
  this;

  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final HabitColorTokens activeColorTokens = habitColorTokensFor(
      context,
      activeColor,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _AppearancePickerHeader(title: 'Icon', valueLabel: selectedIcon.label),
        SizedBox(height: tokens.spacingUnit),
        Semantics(
          container: true,
          label: 'Choose habit icon',
          child: Wrap(
            spacing: tokens.spacingUnit,
            runSpacing: tokens.spacingUnit,
            children: <Widget>[
              for (final HabitIcon icon in HabitIcon.values)
                _HabitIconTile(
                  icon: icon,
                  isSelected: icon == selectedIcon,
                  activeColorTokens: activeColorTokens,
                  onTap: onSelected == null ? null : () => onSelected!(icon),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Inline responsive picker allowing the user to select one of the 10 curated
/// WCAG 2.1 AA [HabitColor] values.
///
/// Communicates selection through non-color cues simultaneously: inner
/// checkmark (`Icons.check`), `2px` `scheme.onSurface` outer selection ring,
/// visible `"Color · <Name>"` header text, `Tooltip`, and `Semantics(selected)`.
final class const HabitColorPicker({
  /// Currently selected habit color.
  required final HabitColor selectedColor,

  /// Callback invoked when a color swatch is tapped; pass `null` to disable.
  required final ValueChanged<HabitColor>? onSelected,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitColorPicker].
  this;

  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _AppearancePickerHeader(
          title: 'Color',
          valueLabel: selectedColor.label,
        ),
        SizedBox(height: tokens.spacingUnit),
        Semantics(
          container: true,
          label: 'Choose habit color',
          child: Wrap(
            spacing: tokens.spacingUnit * 0.75,
            runSpacing: tokens.spacingUnit * 0.75,
            children: <Widget>[
              for (final HabitColor color in HabitColor.values)
                _HabitColorSwatch(
                  color: color,
                  isSelected: color == selectedColor,
                  onTap: onSelected == null ? null : () => onSelected!(color),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

final class const _AppearancePickerHeader({
  required final String title,
  required final String valueLabel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Semantics(
      header: true,
      child: Wrap(
        spacing: tokens.spacingUnit * 0.6,
        runSpacing: tokens.spacingUnit * 0.25,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(title, style: theme.textTheme.titleSmall),
          Text(
            '· $valueLabel',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

final class const _HabitIconTile({
  required final HabitIcon icon,
  required final bool isSelected,
  required final HabitColorTokens activeColorTokens,
  required final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Duration duration = disableAnimations
        ? Duration.zero
        : tokens.motionFast;
    final bool enabled = onTap != null;
    final BorderRadius borderRadius = BorderRadius.circular(tokens.radiusMd);

    final Color fillColor;
    final Color iconColor;
    final BorderSide borderSide;
    if (!enabled) {
      fillColor = scheme.surfaceContainerHighest;
      iconColor = scheme.onSurface.withValues(alpha: 0.38);
      borderSide = BorderSide(color: scheme.outlineVariant, width: 1);
    } else if (isSelected) {
      fillColor = activeColorTokens.container;
      iconColor = activeColorTokens.onContainer;
      borderSide = BorderSide(color: activeColorTokens.accent, width: 2);
    } else {
      fillColor = scheme.surfaceContainerLowest;
      iconColor = scheme.onSurfaceVariant;
      borderSide = BorderSide(
        color: scheme.outline,
        width: math.max(1.0, tokens.borderWidth),
      );
    }

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      enabled: enabled,
      label: '${icon.label} icon',
      child: Tooltip(
        message: icon.label,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          borderRadius: borderRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: borderRadius,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: AnimatedContainer(
                  duration: duration,
                  curve: tokens.motionCurve,
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: fillColor,
                    borderRadius: borderRadius,
                    border: Border.fromBorderSide(borderSide),
                  ),
                  child: Center(
                    child: Icon(icon.iconData, size: 24, color: iconColor),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _HabitColorSwatch({
  required final HabitColor color,
  required final bool isSelected,
  required final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final HabitColorTokens colorTokens = habitColorTokensFor(context, color);
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Duration duration = disableAnimations
        ? Duration.zero
        : tokens.motionFast;
    final bool enabled = onTap != null;

    final Color swatchFill = enabled
        ? colorTokens.accent
        : colorTokens.accent.withValues(alpha: 0.38);
    final Color checkColor = enabled
        ? colorTokens.onAccent
        : scheme.onSurface.withValues(alpha: 0.38);
    final Color ringColor = enabled
        ? scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.38);

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      enabled: enabled,
      label: '${color.label} color',
      child: Tooltip(
        message: color.label,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: ExcludeSemantics(
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: AnimatedContainer(
                    duration: duration,
                    curve: tokens.motionCurve,
                    width: 42,
                    height: 42,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: isSelected
                          ? Border.all(color: ringColor, width: 2)
                          : Border.all(color: Colors.transparent, width: 2),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: swatchFill,
                        border: isSelected
                            ? null
                            : Border.all(
                                color: scheme.outline.withValues(alpha: 0.35),
                                width: 1,
                              ),
                      ),
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: duration,
                          child: isSelected
                              ? Icon(
                                  Icons.check,
                                  key: const ValueKey<String>('selected'),
                                  size: 18,
                                  color: checkColor,
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey<String>('unselected'),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
