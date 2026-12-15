import 'package:flutter/widgets.dart';

import 'app.dart';
import 'data/repositories/habit_repository.dart';
import 'data/repositories/local_habit_repository.dart';
import 'data/services/local_storage_service.dart';
import 'data/services/reminder_notification_service.dart';

/// Application entrypoint wiring local-only on-device services into
/// [DailyHabitsApp].
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final LocalStorageService localStorageService =
      SharedPreferencesLocalStorageService();
  final HabitRepository habitRepository = LocalHabitRepository(
    storage: localStorageService,
  );
  final ReminderNotificationService reminderService =
      createPlatformReminderNotificationService();
  runApp(
    DailyHabitsApp(
      localStorageService: localStorageService,
      habitRepository: habitRepository,
      reminderNotificationService: reminderService,
    ),
  );
}
