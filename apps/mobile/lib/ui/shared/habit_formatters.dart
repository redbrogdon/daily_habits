import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/errors/domain_error.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/local_date.dart';

const List<String> _shortWeekdays = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _fullWeekdays = <String>[
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const List<String> _weekdayLetters = <String>[
  'M',
  'T',
  'W',
  'T',
  'F',
  'S',
  'S',
];

const List<String> _shortMonths = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> _fullMonths = <String>[
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Formats an ISO weekday (`1` = Monday .. `7` = Sunday) as `'Mon'`..`'Sun'`.
String formatWeekdayShort(int isoWeekday) =>
    _shortWeekdays[(isoWeekday - 1).clamp(0, 6)];

/// Formats an ISO weekday (`1` = Monday .. `7` = Sunday) as `'Monday'`..`'Sunday'`.
String formatWeekdayFull(int isoWeekday) =>
    _fullWeekdays[(isoWeekday - 1).clamp(0, 6)];

/// Formats an ISO weekday (`1` = Monday .. `7` = Sunday) as `'M'`..`'S'`.
String formatWeekdayLetter(int isoWeekday) =>
    _weekdayLetters[(isoWeekday - 1).clamp(0, 6)];

/// Formats [date] for screen headers (e.g., `"Thursday, Dec 3"`).
String formatHeaderDate(LocalDate date) {
  final String weekday = formatWeekdayFull(date.weekday);
  final String month = _shortMonths[(date.month - 1).clamp(0, 11)];
  return '$weekday, $month ${date.day}';
}

/// Formats [date] with full weekday and month names for screen readers
/// (e.g., `"Thursday, December 3"`).
String formatAccessibleDate(LocalDate date) {
  final String weekday = formatWeekdayFull(date.weekday);
  final String month = _fullMonths[(date.month - 1).clamp(0, 11)];
  return '$weekday, $month ${date.day}';
}

/// Formats [date] concisely as `"Nov 28"`.
String formatShortMonthDay(LocalDate date) {
  final String month = _shortMonths[(date.month - 1).clamp(0, 11)];
  return '$month ${date.day}';
}

/// Formats [date] with year as `"Nov 12, 2026"`.
String formatFullMonthDayYear(LocalDate date) {
  final String month = _shortMonths[(date.month - 1).clamp(0, 11)];
  return '$month ${date.day}, ${date.year}';
}

/// Formats Gregorian [year] and [month] as `"December 2026"`.
String formatMonthYear(int year, int month) {
  final String monthName = _fullMonths[(month - 1).clamp(0, 11)];
  return '$monthName $year';
}

/// Formats [schedule] as `"Every day"` or comma-separated Monday-first short
/// weekdays (e.g., `"Mon, Wed, Fri"`).
String formatScheduleSummary(HabitSchedule schedule) {
  if (schedule.frequency == HabitFrequency.daily) {
    return 'Every day';
  }
  return schedule.sortedWeekdays.map(formatWeekdayShort).join(', ');
}

/// Formats [reminder] using Material's localized 12h/24h clock format.
String formatReminderClock(BuildContext context, HabitReminder reminder) {
  final MaterialLocalizations localizations = MaterialLocalizations.of(context);
  return localizations.formatTimeOfDay(
    TimeOfDay(hour: reminder.hour, minute: reminder.minute),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
}

/// Formats a streak day count with singular/plural grammar (`"1 day"`, `"4 days"`).
String formatStreakDays(int count) => count == 1 ? '1 day' : '$count days';

/// Maps any domain or platform [error] to human-safe UI copy without ever
/// exposing raw JSON, storage keys, or exception types.
String domainErrorToUiMessage(Object error) {
  if (error is AppException) {
    return error.userMessage;
  }
  return defaultMessageForDomainError(DomainErrorCode.storageWriteFailed);
}

/// Computes standard responsive horizontal page padding (`24dp` on expanded,
/// `20dp` on medium, `16dp` on compact, `12dp` on ultra-narrow `<360px`
/// viewports).
double responsiveHorizontalPadding(double viewportWidth, double spacingUnit) {
  if (viewportWidth >= 840) {
    return spacingUnit * 3;
  }
  if (viewportWidth >= 600) {
    return spacingUnit * 2.5;
  }
  if (viewportWidth < 360) {
    return 12;
  }
  return spacingUnit * 2;
}

/// Computes responsive horizontal padding for screens hosting 7-column calendar
/// grids so compact phone viewports (`360–439px`) preserve `>= 48dp` wide day
/// tap targets (`(360 - 24) / 7 = 48.0dp`).
double compactCalendarHorizontalPadding(
  double viewportWidth,
  double spacingUnit,
) {
  if (viewportWidth >= 840) {
    return spacingUnit * 3;
  }
  if (viewportWidth >= 600) {
    return spacingUnit * 2.5;
  }
  if (viewportWidth >= 440) {
    return spacingUnit * 2;
  }
  return math.min(spacingUnit * 1.5, 12.0);
}
