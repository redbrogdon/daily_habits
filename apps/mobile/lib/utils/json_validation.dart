import '../domain/models/local_date.dart';

/// Upper bound enforced on persisted `Habit.sortOrder` indices.
const int kMaxHabitSortOrder = 1000000;

/// Maximum allowed length for a persisted IANA timezone identifier.
const int kMaxTimezoneIdentifierLength = 120;

const Set<String> _forbiddenPrototypeKeys = <String>{
  '__proto__',
  'constructor',
  'prototype',
};

final RegExp _habitIdPattern = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
final RegExp _isoTimestampPattern = RegExp(
  r'^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})?$',
);

/// Checks whether [habitId] is a safe URL-segment habit identifier that does
/// not collide with the reserved `/habits/new` route segment.
bool isValidHabitIdentifier(String habitId) =>
    habitId != 'new' && _habitIdPattern.hasMatch(habitId);

/// Validates that [json] contains only keys in [allowedKeys] (or
/// [optionalKeys]) and never carries prototype-pollution keys (`__proto__`,
/// `constructor`, `prototype`).
void assertAllowedJsonKeys(
  Map<String, Object?> json,
  Set<String> allowedKeys, {
  required String objectName,
  Set<String> optionalKeys = const <String>{},
}) {
  for (final String key in json.keys) {
    final bool isAllowed =
        allowedKeys.contains(key) || optionalKeys.contains(key);
    if (_forbiddenPrototypeKeys.contains(key) || !isAllowed) {
      throw FormatException('Unexpected key "$key" in $objectName JSON.');
    }
  }
}

/// Strictly parses an ISO-8601 timestamp [raw], rejecting impossible calendar
/// dates (such as `2026-02-30`) and out-of-range clock fields that
/// `DateTime.tryParse` would otherwise normalize silently.
DateTime? tryParseStrictIsoTimestamp(String raw) {
  final RegExpMatch? match = _isoTimestampPattern.firstMatch(raw);
  if (match == null) {
    return null;
  }

  final String datePrefix = match.group(1)!;
  if (LocalDate.tryParse(datePrefix) == null) {
    return null;
  }

  final int hour = int.parse(match.group(2)!);
  final int minute = int.parse(match.group(3)!);
  final int second = int.parse(match.group(4)!);
  if (hour > 23 || minute > 59 || second > 59) {
    return null;
  }

  return DateTime.tryParse(raw);
}

/// Validates a persisted IANA timezone identifier [raw], rejecting empty
/// strings, newlines, ASCII control characters, or excessive length.
bool isValidTimezoneIdentifier(String raw) {
  if (raw.isEmpty || raw.length > kMaxTimezoneIdentifierLength) {
    return false;
  }
  if (raw.trim() != raw) {
    return false;
  }
  for (final int unit in raw.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) {
      return false;
    }
  }
  return true;
}

final RegExp _themePresetIdPattern = RegExp(r'^[a-z0-9-]{1,40}$');

/// Validates a persisted theme preset slug [raw], permitting only lowercase
/// ASCII letters, digits, and hyphens within `1..40` characters.
bool isValidThemePresetId(String raw) => _themePresetIdPattern.hasMatch(raw);
