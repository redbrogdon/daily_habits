import 'package:material_ui/material_ui.dart';

import '../themes/design_tokens.dart';

/// Semantic status tone rendered by [AppStatusBadge].
enum AppStatusTone {
  /// Positive completion or verified state.
  success,

  /// Attention, reminder, or offline caution state.
  warning,

  /// Missed goal, validation, or failure state.
  error,

  /// Neutral metadata or default informational state.
  neutral,
}

/// Token-driven surface container supporting static and interactive cards.
///
/// When [onTap] is provided, wraps [InkWell] inside `Semantics(container: true,
/// button: true, ...)` and places [ExcludeSemantics] strictly inside
/// `InkWell.child` (when [semanticLabel] is set) so `SemanticsAction.tap` and
/// keyboard focus stay fully intact for TalkBack and VoiceOver.
final class const AppCard({
  /// Content displayed inside the card surface.
  required final Widget child,

  /// Optional tap callback converting the card into an interactive target.
  final VoidCallback? onTap,

  /// Accessible button label announced when [onTap] is non-null.
  final String? semanticLabel,

  /// Optional inner padding overriding the default `spacingUnit * 2` inset.
  final EdgeInsetsGeometry? padding,

  /// Uses a stepped surface container tone when `true`.
  final bool elevated = false,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppCard].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final EdgeInsetsGeometry resolvedPadding =
        padding ?? EdgeInsets.all(tokens.spacingUnit * 2);
    final BorderRadius borderRadius = BorderRadius.circular(tokens.radiusMd);
    final ShapeBorder shape = RoundedRectangleBorder(
      borderRadius: borderRadius,
      side: tokens.borderWidth > 0
          ? BorderSide(color: scheme.outline, width: tokens.borderWidth)
          : BorderSide.none,
    );
    final Color backgroundColor = elevated
        ? scheme.surfaceContainer
        : scheme.surfaceContainerLow;
    final double effectiveElevation = elevated
        ? tokens.cardElevation + 1
        : tokens.cardElevation;

    if (onTap == null) {
      return Material(
        color: backgroundColor,
        elevation: effectiveElevation,
        shadowColor: scheme.shadow,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: resolvedPadding, child: child),
      );
    }

    return Semantics(
      container: true,
      button: true,
      enabled: true,
      label: semanticLabel,
      child: Material(
        color: backgroundColor,
        elevation: effectiveElevation,
        shadowColor: scheme.shadow,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: ExcludeSemantics(
            excluding: semanticLabel != null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(padding: resolvedPadding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact semantic status pill styled exclusively from theme tokens.
///
/// Supports multi-line text wrapping under `200%` font scaling so badges never
/// trigger `RenderFlex` overflows in narrow layouts.
final class const AppStatusBadge({
  /// Concise status text displayed inside the badge.
  required final String label,

  /// Semantic color tone for the badge surface and foreground.
  final AppStatusTone tone = AppStatusTone.neutral,

  /// Optional leading icon illustrating [tone].
  final IconData? icon,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppStatusBadge].
  this;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppSemanticColors semantics = AppSemanticColors.of(context);

    final (Color bg, Color fg) = switch (tone) {
      AppStatusTone.success => (
        semantics.successContainer,
        semantics.onSuccessContainer,
      ),
      AppStatusTone.warning => (
        semantics.warningContainer,
        semantics.onWarningContainer,
      ),
      AppStatusTone.error => (scheme.errorContainer, scheme.onErrorContainer),
      AppStatusTone.neutral => (scheme.surfaceContainerHigh, scheme.onSurface),
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        border: Border.all(
          color: tokens.borderWidth > 0
              ? scheme.outline
              : fg.withValues(alpha: 0.25),
          width: tokens.borderWidth > 0 ? tokens.borderWidth : 1,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacingUnit * 1.25,
          vertical: tokens.spacingUnit * 0.6,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                softWrap: true,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Adaptive label/value metadata row that stacks cleanly under narrow widths
/// or `200%` accessibility font scaling to prevent horizontal clipping.
final class const AppKeyValueRow({
  /// Descriptive attribute label.
  required final String label,

  /// Formatted value associated with [label].
  required final String value,

  /// Optional leading icon displayed beside [label].
  final IconData? leadingIcon,

  /// Optional trailing widget (such as an [AppStatusBadge] or chevron).
  final Widget? trailing,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppKeyValueRow].
  this;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool stackVertically =
            constraints.maxWidth < 260 || scaledFont >= 22;

        if (stackVertically) {
          return _StackedKeyValueContent(
            label: label,
            value: value,
            leadingIcon: leadingIcon,
            trailing: trailing,
            theme: theme,
            scheme: scheme,
            spacingUnit: tokens.spacingUnit,
          );
        }

        return _HorizontalKeyValueContent(
          label: label,
          value: value,
          leadingIcon: leadingIcon,
          trailing: trailing,
          theme: theme,
          scheme: scheme,
          spacingUnit: tokens.spacingUnit,
        );
      },
    );
  }
}

final class const _StackedKeyValueContent({
  required final String label,
  required final String value,
  required final IconData? leadingIcon,
  required final Widget? trailing,
  required final ThemeData theme,
  required final ColorScheme scheme,
  required final double spacingUnit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacingUnit * 0.75),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (leadingIcon != null) ...<Widget>[
                Icon(leadingIcon, size: 18, color: scheme.onSurfaceVariant),
                SizedBox(width: spacingUnit),
              ],
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: spacingUnit * 0.5),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (trailing != null) ...<Widget>[
            SizedBox(height: spacingUnit * 0.5),
            trailing!,
          ],
        ],
      ),
    );
  }
}

final class const _HorizontalKeyValueContent({
  required final String label,
  required final String value,
  required final IconData? leadingIcon,
  required final Widget? trailing,
  required final ThemeData theme,
  required final ColorScheme scheme,
  required final double spacingUnit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacingUnit * 0.75),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (leadingIcon != null) ...<Widget>[
            Icon(leadingIcon, size: 18, color: scheme.onSurfaceVariant),
            SizedBox(width: spacingUnit),
          ],
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(width: spacingUnit * 1.5),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (trailing != null) ...<Widget>[
            SizedBox(width: spacingUnit),
            trailing!,
          ],
        ],
      ),
    );
  }
}
