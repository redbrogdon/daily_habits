import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../themes/design_tokens.dart';

/// Visual hierarchy variants supported by [AppButton].
enum AppButtonVariant {
  /// High-emphasis filled primary call to action.
  primary,

  /// Medium-emphasis tonal secondary action.
  secondary,

  /// Bordered outline button for neutral or alternative actions.
  outline,

  /// Low-emphasis text button for inline or quiet actions.
  ghost,

  /// High-emphasis destructive action styled with `ColorScheme.error`.
  destructive,
}

/// Token-driven accessible action button with loading and disabled states.
///
/// Enforces a minimum `48dp` tap height, reads all visual tokens from
/// [ThemeData.colorScheme] and [AppDesignTokens], and gracefully wraps text
/// under `200%` accessibility font scaling.
final class const AppButton({
  /// Visible button label.
  required final String label,

  /// Callback triggered when pressed; pass `null` to render disabled.
  required final VoidCallback? onPressed,

  /// Visual prominence variant.
  final AppButtonVariant variant = AppButtonVariant.primary,

  /// Optional leading icon paired with [label].
  final IconData? leadingIcon,

  /// When `true`, displays a progress indicator and disables interactions.
  final bool isLoading = false,

  /// When `true`, stretches the button horizontally to fill parent width.
  final bool expand = false,

  /// Optional explicit semantic label overriding [label] for screen readers.
  final String? semanticLabel,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppButton].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final VoidCallback? effectiveOnPressed = isLoading ? null : onPressed;
    final BorderRadius borderRadius = BorderRadius.circular(
      tokens.radiusButton,
    );
    final EdgeInsetsGeometry padding = EdgeInsets.symmetric(
      horizontal: tokens.spacingUnit * 2,
      vertical: tokens.spacingUnit * 1.5,
    );
    final Size minSize = expand
        ? const Size(double.infinity, 48)
        : const Size(64, 48);

    final Color indicatorColor = switch (variant) {
      AppButtonVariant.primary => scheme.onPrimary,
      AppButtonVariant.secondary => scheme.onSecondaryContainer,
      AppButtonVariant.outline => scheme.primary,
      AppButtonVariant.ghost => scheme.primary,
      AppButtonVariant.destructive => scheme.onError,
    };

    final Widget baseContent = _AppButtonContent(
      label: label,
      leadingIcon: leadingIcon,
      isLoading: isLoading,
      indicatorColor: indicatorColor,
    );
    final Widget content = semanticLabel == null
        ? baseContent
        : Semantics(
            label: semanticLabel,
            excludeSemantics: true,
            child: baseContent,
          );

    return switch (variant) {
      AppButtonVariant.primary => FilledButton(
        onPressed: effectiveOnPressed,
        style: FilledButton.styleFrom(
          minimumSize: minSize,
          padding: padding,
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
        ),
        child: content,
      ),
      AppButtonVariant.secondary => FilledButton.tonal(
        onPressed: effectiveOnPressed,
        style: FilledButton.styleFrom(
          minimumSize: minSize,
          padding: padding,
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
        ),
        child: content,
      ),
      AppButtonVariant.outline => OutlinedButton(
        onPressed: effectiveOnPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: minSize,
          padding: padding,
          side: BorderSide(
            color: effectiveOnPressed == null
                ? scheme.onSurface.withValues(alpha: 0.38)
                : scheme.outline,
            width: math.max(1.0, tokens.borderWidth),
          ),
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
        ),
        child: content,
      ),
      AppButtonVariant.ghost => TextButton(
        onPressed: effectiveOnPressed,
        style: TextButton.styleFrom(
          minimumSize: minSize,
          padding: padding,
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
        ),
        child: content,
      ),
      AppButtonVariant.destructive => FilledButton(
        onPressed: effectiveOnPressed,
        style: FilledButton.styleFrom(
          minimumSize: minSize,
          padding: padding,
          backgroundColor: scheme.error,
          foregroundColor: scheme.onError,
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
        ),
        child: content,
      ),
    };
  }
}

final class const _AppButtonContent({
  required final String label,
  required final IconData? leadingIcon,
  required final bool isLoading,
  required final Color indicatorColor,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (isLoading) ...<Widget>[
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: indicatorColor,
              semanticsLabel: 'Loading',
            ),
          ),
          const SizedBox(width: 8),
        ] else if (leadingIcon != null) ...<Widget>[
          Icon(leadingIcon, size: 18),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            softWrap: true,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Accessible icon-only action button enforcing a `48x48dp` minimum target.
///
/// Uses semantic [ColorScheme] surfaces and [AppDesignTokens] corner geometry
/// with resting `ColorScheme.outline` borders when [bordered] is enabled.
final class const AppIconButton({
  /// Material icon rendered inside the button.
  required final IconData icon,

  /// Required accessible tooltip and screen-reader label.
  required final String tooltip,

  /// Callback triggered when pressed; pass `null` to disable.
  required final VoidCallback? onPressed,

  /// Highlights the button as actively selected using `primaryContainer`.
  final bool isSelected = false,

  /// Styles the icon button as a destructive action using `error` roles.
  final bool isDestructive = false,

  /// Renders a WCAG 1.4.11 resting outline border around the target.
  final bool bordered = false,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppIconButton].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double strokeWidth = math.max(1.0, tokens.borderWidth);

    Color? backgroundColor;
    Color foregroundColor = scheme.onSurface;
    BorderSide? side;

    if (isDestructive) {
      backgroundColor = scheme.errorContainer;
      foregroundColor = scheme.onErrorContainer;
      side = bordered
          ? BorderSide(color: scheme.error, width: strokeWidth)
          : null;
    } else if (isSelected) {
      backgroundColor = scheme.primaryContainer;
      foregroundColor = scheme.onPrimaryContainer;
      side = bordered
          ? BorderSide(color: scheme.primary, width: strokeWidth)
          : null;
    } else if (bordered) {
      backgroundColor = scheme.surfaceContainerLow;
      side = BorderSide(color: scheme.outline, width: strokeWidth);
    }

    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      isSelected: isSelected,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        side: side,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusButton),
        ),
      ),
      icon: Icon(icon),
    );
  }
}
