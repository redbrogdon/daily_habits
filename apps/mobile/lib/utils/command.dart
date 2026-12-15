import 'package:flutter/foundation.dart';

import 'result.dart';

/// Zero-argument asynchronous action returning a [Result].
typedef CommandAction0<T> = Future<Result<T>> Function();

/// Single-argument asynchronous action returning a [Result].
typedef CommandAction1<T, A> = Future<Result<T>> Function(A argument);

/// Observable wrapper around an asynchronous UI action.
///
/// Tracks [running], [error], and [completed] states so Views can prevent
/// duplicate submissions and render feedback via `ListenableBuilder`, while
/// guarding all post-`await` notifications against disposal.
abstract class Command<T> extends ChangeNotifier {
  bool _running = false;
  bool _disposed = false;
  Result<T>? _result;

  /// Whether the underlying asynchronous action is currently in flight.
  bool get running => _running;

  /// Whether the most recent execution finished with an [Error].
  bool get error => _result is Error<T>;

  /// Whether the most recent execution finished with an [Ok].
  bool get completed => _result is Ok<T>;

  /// The latest execution [Result], or `null` if not yet run or cleared.
  Result<T>? get result => _result;

  /// Resets [result] to `null` and notifies listeners if not disposed.
  void clearResult() {
    if (_disposed) {
      return;
    }
    _result = null;
    notifyListeners();
  }

  /// Runs [action] while guarding against duplicate concurrent executions and
  /// safely skipping state updates if disposed mid-flight.
  Future<void> _execute(CommandAction0<T> action) async {
    if (_running || _disposed) {
      return;
    }

    _running = true;
    _result = null;
    notifyListeners();

    try {
      final Result<T> outcome = await action();
      if (_disposed) {
        return;
      }
      _result = outcome;
    } on Exception catch (exc) {
      if (!_disposed) {
        _result = Result<T>.error(exc);
      }
    } finally {
      _running = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// A [Command] whose action requires no arguments.
final class Command0<T> extends Command<T> {
  /// Creates a [Command0] wrapping [_action].
  Command0(this._action);

  final CommandAction0<T> _action;

  /// Runs the wrapped zero-argument action.
  Future<void> execute() => _execute(_action);
}

/// A [Command] whose action accepts a single typed argument [A].
final class Command1<T, A> extends Command<T> {
  /// Creates a [Command1] wrapping [_action].
  Command1(this._action);

  final CommandAction1<T, A> _action;

  /// Runs the wrapped action with [argument].
  Future<void> execute(A argument) => _execute(() => _action(argument));
}
