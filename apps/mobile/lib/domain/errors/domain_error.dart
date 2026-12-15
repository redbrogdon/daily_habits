/// Deterministic domain and infrastructure error codes shared across
/// repositories, services, ViewModels, and UI error mappers.
enum DomainErrorCode {
  /// Submitted habit title was empty after trimming.
  validationTitleEmpty('VALIDATION_TITLE_EMPTY'),

  /// Submitted habit title exceeded 80 characters.
  validationTitleTooLong('VALIDATION_TITLE_TOO_LONG'),

  /// Submitted habit note exceeded 240 characters.
  validationNoteTooLong('VALIDATION_NOTE_TOO_LONG'),

  /// Specific-weekday schedule selected with zero weekdays.
  validationWeekdaysEmpty('VALIDATION_WEEKDAYS_EMPTY'),

  /// Specific-weekday schedule contained an ISO weekday outside `1..7`.
  validationWeekdaysInvalid('VALIDATION_WEEKDAYS_INVALID'),

  /// Reminder time had an hour outside `0..23` or minute outside `0..59`.
  validationReminderTimeInvalid('VALIDATION_REMINDER_TIME_INVALID'),

  /// Completion toggle targeted a future date (`> today`) or year `< 2000`.
  validationFutureDateNotAllowed('VALIDATION_FUTURE_DATE_NOT_ALLOWED'),

  /// Skip mutation targeted a date other than today's local calendar date.
  validationSkipDateNotToday('VALIDATION_SKIP_DATE_NOT_TODAY'),

  /// Reorder payload did not match the exact set of active habit IDs.
  validationReorderInvalid('VALIDATION_REORDER_INVALID'),

  /// Requested habit ID was not found in the local catalog.
  habitNotFound('HABIT_NOT_FOUND'),

  /// Attempted to toggle completion on an archived habit.
  habitArchivedCompletionDisallowed('HABIT_ARCHIVED_COMPLETION_DISALLOWED'),

  /// Attempted to skip an active habit not scheduled for today.
  habitUnscheduledSkipDisallowed('HABIT_UNSCHEDULED_SKIP_DISALLOWED'),

  /// Stored JSON failed size, parse, schema version, or domain validation.
  storageCorrupted('STORAGE_CORRUPTED'),

  /// Habit catalog exceeded 200 habits or encoded key exceeded 512 KiB.
  storageCapacityExceeded('STORAGE_CAPACITY_EXCEEDED'),

  /// Platform storage failed while reading or listing keys.
  storageReadFailed('STORAGE_READ_FAILED'),

  /// Platform storage failed while writing or deleting a key.
  storageWriteFailed('STORAGE_WRITE_FAILED'),

  /// OS notification permission was denied on iOS or Android.
  notificationPermissionDenied('NOTIFICATION_PERMISSION_DENIED'),

  /// Current platform (Web or macOS) does not deliver MVP local reminders.
  notificationUnsupportedPlatform('NOTIFICATION_UNSUPPORTED_PLATFORM'),

  /// Native notification plugin failed while scheduling or initializing.
  notificationScheduleFailed('NOTIFICATION_SCHEDULE_FAILED');

  const DomainErrorCode(this.code);

  /// Stable uppercase wire/diagnostic code string.
  final String code;
}

/// Typed exception carried inside `Result.error(...)` across all app layers.
final class const AppException({
  /// Machine-readable deterministic error code.
  required final DomainErrorCode code,

  /// Human-safe message suitable for display (never raw JSON or stack traces).
  required final String userMessage,

  /// Optional non-sensitive diagnostic metadata for tests/logs (never rendered).
  final Map<String, Object?> details = const <String, Object?>{},
}) implements Exception {
  /// Creates an [AppException].
  this;

  /// Creates an [AppException] populated with the default human-safe copy for
  /// [code].
  factory AppException.fromCode(
    DomainErrorCode code, {
    String? userMessage,
    Map<String, Object?> details = const <String, Object?>{},
  }) {
    return AppException(
      code: code,
      userMessage: userMessage ?? defaultMessageForDomainError(code),
      details: details,
    );
  }

  @override
  String toString() => 'AppException(${code.code}): $userMessage';
}

/// Maps every [DomainErrorCode] to its canonical human-safe UI copy.
String defaultMessageForDomainError(DomainErrorCode code) => switch (code) {
  DomainErrorCode.validationTitleEmpty => 'Enter a habit name.',
  DomainErrorCode.validationTitleTooLong =>
    'Habit name must be 80 characters or fewer.',
  DomainErrorCode.validationNoteTooLong =>
    'Note must be 240 characters or fewer.',
  DomainErrorCode.validationWeekdaysEmpty =>
    'Choose at least one day of the week.',
  DomainErrorCode.validationWeekdaysInvalid =>
    'Choose valid days of the week (Monday through Sunday).',
  DomainErrorCode.validationReminderTimeInvalid =>
    'Choose a valid reminder time.',
  DomainErrorCode.validationFutureDateNotAllowed =>
    'You can only log habits for today or past days.',
  DomainErrorCode.validationSkipDateNotToday =>
    'Habits can only be skipped for today.',
  DomainErrorCode.validationReorderInvalid =>
    'Unable to save the new order. Please try again.',
  DomainErrorCode.habitNotFound => 'This habit could not be found.',
  DomainErrorCode.habitArchivedCompletionDisallowed =>
    'Restore this habit to update its check-ins.',
  DomainErrorCode.habitUnscheduledSkipDisallowed =>
    'Only habits scheduled for today can be skipped.',
  DomainErrorCode.storageCorrupted =>
    'Your saved data on this device appears damaged. Nothing has been erased. '
        'Try reloading, or reset local data to start fresh (a local backup '
        'copy will be kept).',
  DomainErrorCode.storageCapacityExceeded =>
    'You have reached the maximum number of habits stored on this device. '
        'Delete unused archived habits to free space.',
  DomainErrorCode.storageReadFailed =>
    'Could not load your habits right now. Please try again.',
  DomainErrorCode.storageWriteFailed =>
    'Could not save your changes right now. Please try again.',
  DomainErrorCode.notificationPermissionDenied =>
    'Habit saved, but notifications are turned off. Enable notifications in '
        'device Settings, then check again.',
  DomainErrorCode.notificationUnsupportedPlatform =>
    'Daily reminder notifications are delivered on iOS and Android. You can '
        'still configure and save your preferred reminder time here.',
  DomainErrorCode.notificationScheduleFailed =>
    'Habit saved, but the reminder could not be scheduled. Open Edit to try '
        'again.',
};
