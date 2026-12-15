import 'package:material_ui/material_ui.dart';

import '../core/themes/design_tokens.dart';

/// Accessible `48x48dp` circular habit check-in toggle button.
///
/// Wraps [InkWell] inside `Semantics(container: true, button: true, ...)` and
/// places [ExcludeSemantics] strictly inside `InkWell.child` so screen readers
/// preserve `SemanticsAction.tap` and keyboard focus. Honors
/// [MediaQuery.disableAnimationsOf] on every transition.
final class const HabitCheckInToggle({
  /// Whether the habit is currently checked off for the target date.
  required final bool isCompleted,

  /// Explicit screen-reader label (e.g., `"Mark 'Morning walk' as done for today"`).
  required final String semanticLabel,

  /// Callback invoked on tap; pass `null` to render disabled.
  required final VoidCallback? onTap,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitCheckInToggle].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Duration duration = disableAnimations
        ? Duration.zero
        : tokens.motionFast;
    final bool enabled = onTap != null;

    final Color fillColor;
    final Color borderColor;
    final Color iconColor;
    if (!enabled) {
      fillColor = scheme.surfaceContainerHighest;
      borderColor = scheme.onSurface.withValues(alpha: 0.38);
      iconColor = scheme.onSurface.withValues(alpha: 0.38);
    } else if (isCompleted) {
      fillColor = scheme.primary;
      borderColor = scheme.primary;
      iconColor = scheme.onPrimary;
    } else {
      fillColor = scheme.surfaceContainerLowest;
      borderColor = scheme.outline;
      iconColor = scheme.onSurfaceVariant;
    }

    return Semantics(
      container: true,
      button: true,
      toggled: isCompleted,
      enabled: enabled,
      label: semanticLabel,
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
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: fillColor,
                    border: Border.all(color: borderColor, width: 1.5),
                  ),
                  child: Icon(Icons.check_rounded, size: 17, color: iconColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
