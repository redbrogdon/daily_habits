import 'package:flutter/widgets.dart';

import '../data/repositories/habit_repository.dart';
import '../data/services/local_storage_service.dart';
import '../data/services/reminder_notification_service.dart';

/// Root dependency container exposing app-wide services and repositories
/// without external dependency-injection packages.
final class const AppDependencies({
  /// On-device versioned JSON persistence service.
  required final LocalStorageService localStorageService,

  /// Single-source-of-truth habit & completion repository.
  required final HabitRepository habitRepository,

  /// Platform-agnostic local daily reminder scheduling service.
  required final ReminderNotificationService reminderNotificationService,

  /// Clock provider enabling deterministic testing across day boundaries.
  required final DateTime Function() clock,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// Creates an [AppDependencies] scope wrapping [child].
  this;

  /// Looks up the nearest [AppDependencies] scope in [context].
  static AppDependencies of(BuildContext context) {
    final AppDependencies? scope = context
        .dependOnInheritedWidgetOfExactType<AppDependencies>();
    assert(scope != null, 'No AppDependencies found in widget tree.');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppDependencies oldWidget) =>
      localStorageService != oldWidget.localStorageService ||
      habitRepository != oldWidget.habitRepository ||
      reminderNotificationService != oldWidget.reminderNotificationService ||
      clock != oldWidget.clock;
}
