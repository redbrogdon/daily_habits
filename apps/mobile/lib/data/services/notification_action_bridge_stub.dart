/// Port name constant matching the VM isolate bridge (unused on Web).
const String kNotificationActionSyncPortName =
    'daily_habits_notification_action_sync_v1';

/// Web no-op implementation of the cross-isolate notification action bridge.
///
/// Platforms without `dart:isolate` do not execute background notification
/// isolate handlers, so registration and disposal are safe no-ops.
final class NotificationActionBridge {
  /// Creates a no-op [NotificationActionBridge] on platforms without
  /// `dart:isolate`.
  NotificationActionBridge({
    required void Function(String habitId) onHabitCompleted,
  });

  /// Releases any bridge resources (no-op on Web).
  void dispose() {}
}

/// Signals an active foreground UI isolate that [habitId] was updated (marked
/// complete or skipped) in a background isolate (always a no-op returning
/// `false` on Web).
bool notifyForegroundHabitCompleted(String habitId) => false;

/// Ensures Dart platform plugins are registered inside background isolates
/// (no-op on Web platforms without `dart:isolate`).
void ensureBackgroundPluginsInitialized() {}
