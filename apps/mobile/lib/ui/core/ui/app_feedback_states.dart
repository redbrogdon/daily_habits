import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../themes/design_tokens.dart';
import 'app_buttons.dart';
import 'app_surfaces.dart';

/// Placeholder card representing in-flight loading content using theme tokens.
final class const AppSkeletonCard({
  /// Number of placeholder text bars displayed in the card body.
  final int lineCount = 3,

  /// Whether to include a leading circular placeholder avatar.
  final bool showAvatar = true,

  /// Accessible announcement for screen readers while content loads.
  final String semanticLabel = 'Loading content',
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppSkeletonCard].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final int resolvedLines = lineCount.clamp(1, 5);

    return Semantics(
      label: semanticLabel,
      container: true,
      child: ExcludeSemantics(
        child: AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (showAvatar) ...<Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(tokens.radiusSm),
                  ),
                  child: const SizedBox(width: 40, height: 40),
                ),
                SizedBox(width: tokens.spacingUnit * 1.5),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (int i = 0; i < resolvedLines; i++) ...<Widget>[
                      FractionallySizedBox(
                        widthFactor: _skeletonLineWidthFactor(i, resolvedLines),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: i == 0
                                ? scheme.surfaceContainerHighest
                                : scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(
                              tokens.radiusSm,
                            ),
                          ),
                          child: SizedBox(height: i == 0 ? 16 : 12),
                        ),
                      ),
                      if (i < resolvedLines - 1)
                        SizedBox(height: tokens.spacingUnit),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double _skeletonLineWidthFactor(int index, int totalLines) {
  if (index == 0) {
    return 0.55;
  }
  if (index == totalLines - 1) {
    return 0.72;
  }
  return 1.0;
}

/// Empty-state card guiding users toward their primary next action.
final class const AppEmptyStateCard({
  /// Illustrative icon displayed above [title].
  required final IconData icon,

  /// Primary empty-state heading.
  required final String title,

  /// Supporting explanation encouraging the first action.
  required final String description,

  /// Optional call-to-action label shown on the primary button.
  final String? actionLabel,

  /// Callback invoked when the optional action button is tapped.
  final VoidCallback? onAction,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppEmptyStateCard].
  this;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return AppCard(
      padding: EdgeInsets.all(tokens.spacingUnit * 3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(tokens.radiusLg),
            ),
            child: Padding(
              padding: EdgeInsets.all(tokens.spacingUnit * 1.5),
              child: Icon(icon, size: 32, color: scheme.onPrimaryContainer),
            ),
          ),
          SizedBox(height: tokens.spacingUnit * 1.5),
          Text(
            title,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          SizedBox(height: tokens.spacingUnit * 0.75),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          if (actionLabel != null) ...<Widget>[
            SizedBox(height: tokens.spacingUnit * 2),
            AppButton(
              label: actionLabel!,
              onPressed: onAction,
              variant: AppButtonVariant.primary,
            ),
          ],
        ],
      ),
    );
  }
}

/// Retryable inline error banner styled with `errorContainer` tokens.
final class const AppErrorBanner({
  /// Human-readable description of what went wrong.
  required final String message,

  /// Optional bold summary line displayed above [message].
  final String? title,

  /// Button label for [onRetry].
  final String retryLabel = 'Retry',

  /// Optional retry action callback.
  final VoidCallback? onRetry,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppErrorBanner].
  this;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double strokeWidth = math.max(1.0, tokens.borderWidth);

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          border: Border.all(color: scheme.error, width: strokeWidth),
        ),
        child: Padding(
          padding: EdgeInsets.all(tokens.spacingUnit * 1.75),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.error_outline, color: scheme.onErrorContainer),
                  SizedBox(width: tokens.spacingUnit * 1.25),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (title != null) ...<Widget>[
                          Text(
                            title!,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: scheme.onErrorContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: tokens.spacingUnit * 0.5),
                        ],
                        Text(
                          message,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (onRetry != null) ...<Widget>[
                SizedBox(height: tokens.spacingUnit * 1.25),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: AppButton(
                    label: retryLabel,
                    onPressed: onRetry,
                    variant: AppButtonVariant.destructive,
                    leadingIcon: Icons.refresh,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Offline or cached-data indicator banner using warning semantic tokens.
final class const AppOfflineBanner({
  /// Informative message explaining local-only persistence status.
  final String message = 'Working offline. Changes stay saved on this device.',

  /// Optional trailing action label (e.g., `'Sync now'`).
  final String? actionLabel,

  /// Optional callback invoked when the banner action is pressed.
  final VoidCallback? onAction,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppOfflineBanner].
  this;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppSemanticColors semantics = AppSemanticColors.of(context);
    final double strokeWidth = math.max(1.0, tokens.borderWidth);

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: semantics.warningContainer,
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          border: Border.all(color: scheme.outline, width: strokeWidth),
        ),
        child: Padding(
          padding: EdgeInsets.all(tokens.spacingUnit * 1.75),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.cloud_off_outlined,
                    color: semantics.onWarningContainer,
                  ),
                  SizedBox(width: tokens.spacingUnit * 1.25),
                  Expanded(
                    child: Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: semantics.onWarningContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (actionLabel != null && onAction != null) ...<Widget>[
                SizedBox(height: tokens.spacingUnit),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: AppButton(
                    label: actionLabel!,
                    onPressed: onAction,
                    variant: AppButtonVariant.outline,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Displays a non-persisting [SnackBar] via [messenger], hiding any currently
/// visible toast first.
///
/// Explicitly sets `persist: false` so toasts with an action button (such as
/// `"Undo"`) auto-dismiss after [duration] under `material_ui`.
void showAppSnackBar({
  required ScaffoldMessengerState messenger,
  required String message,
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 4),
}) {
  if (!messenger.mounted) {
    return;
  }
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: duration,
      persist: false,
      content: Text(message),
      action: action,
    ),
  );
}

/// Pops only the enclosing [ModalRoute] for [context] when it is still the
/// active topmost non-root route on its [Navigator].
///
/// Prevents downward bottom-sheet drags, scrim taps, or async callbacks from
/// accidentally popping the underlying `GoRouter` page.
void popOwnModalRoute<T>(BuildContext context, [T? result]) {
  final ModalRoute<Object?>? route = ModalRoute.of(context);
  if (route == null || !route.isCurrent || route.isFirst) {
    return;
  }
  Navigator.of(context).pop<T>(result);
}

/// Opens a route-guarded Material confirmation dialog.
///
/// Guards opening with `callerRoute.isCurrent` and pops strictly via
/// [popOwnModalRoute] so rapid double-taps or scrim dismissals never pop the
/// underlying navigation route.
Future<bool?> showAppConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool isDestructive = false,
}) {
  final ModalRoute<Object?>? callerRoute = ModalRoute.of(context);
  if (callerRoute != null && !callerRoute.isCurrent) {
    return Future<bool?>.value();
  }

  return showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: <Widget>[
          AppButton(
            label: cancelLabel,
            variant: AppButtonVariant.ghost,
            onPressed: () => popOwnModalRoute<bool>(dialogContext, false),
          ),
          AppButton(
            label: confirmLabel,
            variant: isDestructive
                ? AppButtonVariant.destructive
                : AppButtonVariant.primary,
            onPressed: () => popOwnModalRoute<bool>(dialogContext, true),
          ),
        ],
      );
    },
  );
}

/// Opens a route-guarded modal bottom sheet with an accessible header and
/// safe-area scrollable body.
Future<T?> showAppModalSheet<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder bodyBuilder,
  String closeLabel = 'Close',
}) {
  final ModalRoute<Object?>? callerRoute = ModalRoute.of(context);
  if (callerRoute != null && !callerRoute.isCurrent) {
    return Future<T?>.value();
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (BuildContext sheetContext) {
      return _AppModalSheetFrame(
        title: title,
        closeLabel: closeLabel,
        onClose: () => popOwnModalRoute<T>(sheetContext),
        child: bodyBuilder(sheetContext),
      );
    },
  );
}

final class const _AppModalSheetFrame({
  required final String title,
  required final String closeLabel,
  required final VoidCallback onClose,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final EdgeInsets viewInsets = MediaQuery.viewInsetsOf(context);

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spacingUnit * 2.5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(title, style: theme.textTheme.titleLarge),
                    ),
                  ),
                  AppIconButton(
                    icon: Icons.close,
                    tooltip: closeLabel,
                    onPressed: onClose,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit * 1.5),
              child,
            ],
          ),
        ),
      ),
    );
  }
}
