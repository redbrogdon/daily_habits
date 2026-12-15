import 'package:material_ui/material_ui.dart';

import '../core/themes/design_tokens.dart';
import '../core/ui/app_buttons.dart';
import '../core/ui/app_feedback_states.dart';

/// Full-pane non-destructive recovery surface shown when on-device storage
/// enters `STORAGE_CORRUPTED`.
///
/// Offers `"Retry loading"` and a confirmed destructive `"Reset local data"`
/// action gated strictly behind [showAppConfirmDialog].
final class const StorageCorruptedRecoveryView({
  /// Callback triggered when the user taps `"Retry loading"`.
  required final VoidCallback onRetryLoad,

  /// Callback triggered ONLY after the user confirms `"Reset local data"`.
  required final Future<void> Function() onConfirmedReset,

  /// Disables actions and displays loading feedback while recovering.
  final bool isBusy = false,
  super.key,
}) extends StatelessWidget {
  /// Creates a [StorageCorruptedRecoveryView].
  this;

  Future<void> _confirmAndReset(BuildContext context) async {
    final bool? confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Reset local data?',
      message:
          'This starts Daily Habits fresh on this device. A local backup copy '
          'of the unreadable data will be saved before resetting.',
      confirmLabel: 'Reset local data',
      cancelLabel: 'Cancel',
      isDestructive: true,
    );
    if (confirmed == true) {
      await onConfirmedReset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(tokens.spacingUnit * 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const AppErrorBanner(
                title: "Couldn't read saved habits",
                message:
                    'Your saved data on this device appears damaged. Nothing '
                    'has been erased. Try reloading, or reset local data to '
                    'start fresh (a local backup copy will be kept).',
              ),
              SizedBox(height: tokens.spacingUnit * 2),
              Wrap(
                spacing: tokens.spacingUnit * 1.25,
                runSpacing: tokens.spacingUnit * 1.25,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  AppButton(
                    label: 'Reset local data',
                    variant: AppButtonVariant.destructive,
                    leadingIcon: Icons.restore_from_trash_outlined,
                    isLoading: isBusy,
                    onPressed: isBusy ? null : () => _confirmAndReset(context),
                  ),
                  AppButton(
                    label: 'Retry loading',
                    variant: AppButtonVariant.primary,
                    leadingIcon: Icons.refresh,
                    isLoading: isBusy,
                    onPressed: isBusy ? null : onRetryLoad,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-pane retryable error view shown when platform storage reads fail
/// (`STORAGE_READ_FAILED`).
final class const StorageReadFailedView({
  /// Callback triggered when the user taps `"Retry"`.
  required final VoidCallback onRetry,

  /// Optional custom message overriding the default load-failure copy.
  final String message =
      'Could not load your habits right now. Please try again.',
  super.key,
}) extends StatelessWidget {
  /// Creates a [StorageReadFailedView].
  this;

  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(tokens.spacingUnit * 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: AppErrorBanner(
            title: "Couldn't load your habits",
            message: message,
            retryLabel: 'Retry',
            onRetry: onRetry,
          ),
        ),
      ),
    );
  }
}
