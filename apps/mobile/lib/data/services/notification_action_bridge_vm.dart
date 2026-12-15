import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show DartPluginRegistrant, IsolateNameServer;

import '../../domain/logic/habit_validator.dart';

/// Named [IsolateNameServer] port used to notify an open foreground UI isolate
/// when a background notification action updates a habit (e.g. `"Mark done"` or
/// `"Skip"`).
const String kNotificationActionSyncPortName =
    'daily_habits_notification_action_sync_v1';

/// VM cross-isolate bridge connecting background notification action handlers
/// to an active foreground UI isolate via [IsolateNameServer].
final class NotificationActionBridge {
  /// Creates a [NotificationActionBridge], registers a named [ReceivePort]
  /// under [kNotificationActionSyncPortName], and dispatches validated habit
  /// IDs to [onHabitCompleted].
  NotificationActionBridge({required this._onHabitCompleted}) {
    _subscription = _receivePort.listen(_handleMessage);
    IsolateNameServer.removePortNameMapping(kNotificationActionSyncPortName);
    IsolateNameServer.registerPortWithName(
      _receivePort.sendPort,
      kNotificationActionSyncPortName,
    );
  }

  final void Function(String habitId) _onHabitCompleted;
  final ReceivePort _receivePort = ReceivePort();
  StreamSubscription<Object?>? _subscription;
  bool _isDisposed = false;

  void _handleMessage(Object? message) {
    if (_isDisposed) {
      return;
    }
    if (message is! String || !HabitValidator.isValidHabitId(message)) {
      return;
    }
    try {
      _onHabitCompleted(message);
    } on Object {
      // Isolate UI sync listener failures from the background port stream.
    }
  }

  /// Unregisters this bridge's [IsolateNameServer] mapping (if still active)
  /// and closes its [ReceivePort].
  void dispose() {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    if (_subscription != null) {
      unawaited(_subscription!.cancel());
      _subscription = null;
    }
    // Only clear the named mapping if it still points to this receive port so
    // replacing a widget tree cannot unregister the newly mounted bridge.
    final SendPort? registered = IsolateNameServer.lookupPortByName(
      kNotificationActionSyncPortName,
    );
    if (registered == _receivePort.sendPort) {
      IsolateNameServer.removePortNameMapping(kNotificationActionSyncPortName);
    }
    _receivePort.close();
  }
}

/// Validates [habitId] and sends it to any active foreground UI isolate
/// registered under [kNotificationActionSyncPortName].
///
/// Returns `true` if a foreground port was registered and signaled, or `false`
/// if [habitId] is invalid, no foreground isolate is listening, or delivery
/// failed.
bool notifyForegroundHabitCompleted(String habitId) {
  if (!HabitValidator.isValidHabitId(habitId)) {
    return false;
  }
  try {
    final SendPort? foregroundPort = IsolateNameServer.lookupPortByName(
      kNotificationActionSyncPortName,
    );
    if (foregroundPort == null) {
      return false;
    }
    foregroundPort.send(habitId);
    return true;
  } on Object {
    return false;
  }
}

/// Ensures Dart-only platform plugins (such as `shared_preferences`) are
/// registered inside background isolates before accessing platform channels.
void ensureBackgroundPluginsInitialized() {
  DartPluginRegistrant.ensureInitialized();
}
