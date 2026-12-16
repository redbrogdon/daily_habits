import '../../utils/json_validation.dart';
import '../../utils/result.dart';
import '../errors/domain_error.dart';
import '../models/habit.dart';
import '../models/local_date.dart';

/// Maximum total habits (active + archived) stored on a single device.
const int kMaxHabitsTotal = 200;

/// Maximum trimmed character length for a habit title.
const int kMaxHabitTitleLength = 80;

/// Maximum trimmed character length for an optional habit note.
const int kMaxHabitNoteLength = 240;

/// Earliest calendar year accepted for completion check-in dates.
const int kMinCompletionYear = 2000;

/// Pure domain validation rules shared across repositories and form ViewModels.
abstract final class HabitValidator {
  static final RegExp _lineBreakPattern = RegExp(r'[\r\n]+');

  /// Collapses line breaks to single spaces and trims outer whitespace.
  static String normalizeTitle(String raw) {
    return raw.replaceAll(_lineBreakPattern, ' ').trim();
  }

  /// Trims outer whitespace from an optional note.
  static String normalizeNote(String raw) => raw.trim();

  /// Validates a [HabitDraft] against all title, note, schedule, and reminder
  /// constraints.
  static Result<void> validateDraft(HabitDraft draft) {
    final String title = normalizeTitle(draft.title);
    if (title.isEmpty) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.validationTitleEmpty),
      );
    }
    if (title.length > kMaxHabitTitleLength) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.validationTitleTooLong),
      );
    }

    final String note = normalizeNote(draft.note);
    if (note.length > kMaxHabitNoteLength) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.validationNoteTooLong),
      );
    }

    if (draft.schedule.frequency == HabitFrequency.specificWeekdays) {
      if (draft.schedule.weekdays.isEmpty) {
        return Result<void>.error(
          AppException.fromCode(DomainErrorCode.validationWeekdaysEmpty),
        );
      }
      for (final int weekday in draft.schedule.weekdays) {
        if (weekday < 1 || weekday > 7) {
          return Result<void>.error(
            AppException.fromCode(DomainErrorCode.validationWeekdaysInvalid),
          );
        }
      }
    }

    final HabitReminder? reminder = draft.reminder;
    if (reminder != null && !isValidReminder(reminder)) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.validationReminderTimeInvalid),
      );
    }

    return const Result<void>.ok(null);
  }

  /// Returns whether [reminder] carries a valid 24-hour local clock time.
  static bool isValidReminder(HabitReminder reminder) {
    return reminder.hour >= 0 &&
        reminder.hour <= 23 &&
        reminder.minute >= 0 &&
        reminder.minute <= 59;
  }

  /// Validates that [date] is editable (`year >= 2000` and `date <= today`).
  static Result<void> validateCompletionDate({
    required LocalDate date,
    required LocalDate today,
  }) {
    if (date.isAfter(today) || date.year < kMinCompletionYear) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.validationFutureDateNotAllowed),
      );
    }
    return const Result<void>.ok(null);
  }

  /// Checks whether [habitId] matches the URL-safe habit identifier pattern
  /// and is not the reserved `'new'` route segment.
  static bool isValidHabitId(String habitId) => isValidHabitIdentifier(habitId);

  /// Validates that [orderedActiveHabitIds] is an exact permutation of the
  /// current [activeHabits] identifiers.
  static Result<void> validateReorderIds({
    required List<String> orderedActiveHabitIds,
    required List<Habit> activeHabits,
  }) {
    if (orderedActiveHabitIds.length != activeHabits.length) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.validationReorderInvalid),
      );
    }
    final Set<String> expectedIds = <String>{
      for (final Habit habit in activeHabits) habit.id,
    };
    final Set<String> seenIds = <String>{};
    for (final String id in orderedActiveHabitIds) {
      if (!expectedIds.contains(id) || !seenIds.add(id)) {
        return Result<void>.error(
          AppException.fromCode(DomainErrorCode.validationReorderInvalid),
        );
      }
    }
    return const Result<void>.ok(null);
  }
}
