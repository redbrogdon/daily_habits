import '../../utils/json_validation.dart';
import 'habit_appearance.dart';
import 'local_date.dart';

const Set<String> _habitScheduleAllowedKeys = <String>{'frequency', 'weekdays'};

const Set<String> _habitReminderAllowedKeys = <String>{'hour', 'minute'};

const Set<String> _habitAllowedKeys = <String>{
  'id',
  'title',
  'note',
  'icon',
  'color',
  'schedule',
  'reminder',
  'sortOrder',
  'isArchived',
  'createdAtIso',
  'updatedAtIso',
  'archivedAtIso',
};

/// Legacy v1 key accepted and ignored on read for zero-loss device upgrades.
const Set<String> _habitLegacyOptionalKeys = <String>{'timeOfDay'};

/// Repetition cadence for a [Habit].
enum HabitFrequency {
  /// Habit is expected every calendar day.
  daily(jsonValue: 'daily'),

  /// Habit is expected only on selected ISO weekdays (`1..7`).
  specificWeekdays(jsonValue: 'specific_weekdays');

  const HabitFrequency({required this.jsonValue});

  /// Canonical JSON string value stored on disk.
  final String jsonValue;

  /// Parses [value] into a [HabitFrequency], or returns `null` if unknown.
  static HabitFrequency? tryFromJson(String value) {
    for (final HabitFrequency freq in HabitFrequency.values) {
      if (freq.jsonValue == value) {
        return freq;
      }
    }
    return null;
  }
}

/// Schedule defining which local calendar days a [Habit] is expected.
final class HabitSchedule {
  /// Creates a daily schedule expecting the habit every day of the week.
  const HabitSchedule.daily()
    : frequency = HabitFrequency.daily,
      weekdays = const <int>{};

  /// Creates a specific-weekday schedule for ISO weekdays (`1` = Mon .. `7` = Sun).
  HabitSchedule.specificWeekdays(Iterable<int> weekdays)
    : frequency = HabitFrequency.specificWeekdays,
      weekdays = Set<int>.unmodifiable(weekdays);

  /// Recurrence cadence mode.
  final HabitFrequency frequency;

  /// ISO-8601 weekdays (`1` = Monday .. `7` = Sunday). Always empty when
  /// [frequency] is [HabitFrequency.daily].
  final Set<int> weekdays;

  /// Ascending sorted copy of [weekdays].
  List<int> get sortedWeekdays {
    final List<int> list = weekdays.toList()..sort();
    return List<int>.unmodifiable(list);
  }

  /// Whether this habit is scheduled on calendar [date].
  bool isScheduledOn(LocalDate date) => isScheduledOnWeekday(date.weekday);

  /// Whether this habit is scheduled on [isoWeekday] (`1` = Mon .. `7` = Sun).
  bool isScheduledOnWeekday(int isoWeekday) =>
      frequency == HabitFrequency.daily || weekdays.contains(isoWeekday);

  /// Serializes this schedule to a JSON-compatible map with sorted weekdays.
  Map<String, Object?> toJson() => <String, Object?>{
    'frequency': frequency.jsonValue,
    'weekdays': frequency == HabitFrequency.daily
        ? const <int>[]
        : sortedWeekdays,
  };

  /// Strictly decodes a [HabitSchedule] from [json], rejecting extra/prototype
  /// keys, invalid cadence values, or duplicate/out-of-range weekdays.
  factory HabitSchedule.fromJson(Map<String, Object?> json) {
    assertAllowedJsonKeys(
      json,
      _habitScheduleAllowedKeys,
      objectName: 'HabitSchedule',
    );
    if (json case {
      'frequency': final String rawFrequency,
      'weekdays': final List<Object?> rawWeekdays,
    }) {
      final HabitFrequency? parsedFrequency = HabitFrequency.tryFromJson(
        rawFrequency,
      );
      if (parsedFrequency == null) {
        throw FormatException('Unknown HabitFrequency: "$rawFrequency".');
      }

      if (parsedFrequency == HabitFrequency.daily) {
        if (rawWeekdays.isNotEmpty) {
          throw const FormatException(
            'Daily HabitSchedule must have an empty weekdays list.',
          );
        }
        return const HabitSchedule.daily();
      }

      if (rawWeekdays.isEmpty || rawWeekdays.length > 7) {
        throw const FormatException(
          'Specific-weekday HabitSchedule requires 1..7 weekdays.',
        );
      }

      final Set<int> parsedDays = <int>{};
      for (final Object? entry in rawWeekdays) {
        if (entry is! int || entry < 1 || entry > 7) {
          throw FormatException('Invalid ISO weekday value: "$entry".');
        }
        if (!parsedDays.add(entry)) {
          throw FormatException('Duplicate ISO weekday value: $entry.');
        }
      }
      return HabitSchedule.specificWeekdays(parsedDays);
    }

    throw const FormatException('Invalid HabitSchedule JSON format.');
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! HabitSchedule || frequency != other.frequency) {
      return false;
    }
    if (weekdays.length != other.weekdays.length) {
      return false;
    }
    return weekdays.containsAll(other.weekdays);
  }

  @override
  int get hashCode => Object.hash(frequency, Object.hashAll(sortedWeekdays));
}

/// Local wall-clock reminder time (`hour: 0..23`, `minute: 0..59`).
final class const HabitReminder({
  /// Local hour in 24-hour clock (`0..23`).
  required final int hour,

  /// Local minute (`0..59`).
  required final int minute,
}) {
  /// Creates a [HabitReminder].
  this;

  /// Serializes this reminder to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'hour': hour,
    'minute': minute,
  };

  /// Strictly decodes a [HabitReminder] from [json], rejecting extra/prototype
  /// keys or out-of-range hour/minute values.
  factory HabitReminder.fromJson(Map<String, Object?> json) {
    assertAllowedJsonKeys(
      json,
      _habitReminderAllowedKeys,
      objectName: 'HabitReminder',
    );
    if (json case {'hour': final int hour, 'minute': final int minute}
        when hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
      return HabitReminder(hour: hour, minute: minute);
    }
    throw const FormatException('Invalid HabitReminder JSON format.');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HabitReminder && hour == other.hour && minute == other.minute);

  @override
  int get hashCode => Object.hash(hour, minute);
}

const Object _copyWithSentinel = Object();

/// Persisted daily habit entity.
final class const Habit({
  /// Immutable opaque URL-safe identifier (`^[a-zA-Z0-9_-]{1,64}$`, excluding `'new'`).
  required final String id,

  /// Trimmed single-line human-readable habit title (`1..80` chars).
  required final String title,

  /// Trimmed optional habit note (`0..240` chars; `""` when omitted).
  required final String note,

  /// Curated visual icon identifying this habit category.
  final HabitIcon icon = HabitIcon.defaultValue,

  /// Curated Nordic Calm color palette token for this habit.
  final HabitColor color = HabitColor.defaultValue,

  /// Daily or specific-weekday recurrence schedule.
  required final HabitSchedule schedule,

  /// Optional local wall-clock reminder (`null` when disabled).
  required final HabitReminder? reminder,

  /// Non-negative bounded manual ordering index (`0..1000000`).
  required final int sortOrder,

  /// Whether the habit is archived (hidden from Today; read-only history).
  required final bool isArchived,

  /// Immutable UTC creation timestamp.
  required final DateTime createdAt,

  /// UTC timestamp of the latest mutation.
  required final DateTime updatedAt,

  /// UTC archive timestamp (`null` when active; non-null when archived).
  required final DateTime? archivedAt,
}) {
  /// Creates a [Habit].
  this;

  /// Local calendar date on which this habit was created.
  LocalDate get createdLocalDate => LocalDate.fromDateTime(createdAt.toLocal());

  /// Returns a copy of this habit with selectively replaced fields.
  ///
  /// Passing `reminder: null` or `archivedAt: null` explicitly clears the
  /// corresponding field; omitting them preserves the current value.
  Habit copyWith({
    String? title,
    String? note,
    HabitIcon? icon,
    HabitColor? color,
    HabitSchedule? schedule,
    Object? reminder = _copyWithSentinel,
    int? sortOrder,
    bool? isArchived,
    DateTime? updatedAt,
    Object? archivedAt = _copyWithSentinel,
  }) {
    return Habit(
      id: id,
      title: title ?? this.title,
      note: note ?? this.note,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      schedule: schedule ?? this.schedule,
      reminder: identical(reminder, _copyWithSentinel)
          ? this.reminder
          : reminder as HabitReminder?,
      sortOrder: sortOrder ?? this.sortOrder,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      archivedAt: identical(archivedAt, _copyWithSentinel)
          ? this.archivedAt
          : archivedAt as DateTime?,
    );
  }

  /// Serializes this habit to a JSON-compatible map matching `dh_v1_habits`
  /// (strictly the 12 canonical keys; omits legacy `timeOfDay`).
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'note': note,
    'icon': icon.storageKey,
    'color': color.storageKey,
    'schedule': schedule.toJson(),
    'reminder': reminder?.toJson(),
    'sortOrder': sortOrder,
    'isArchived': isArchived,
    'createdAtIso': createdAt.toUtc().toIso8601String(),
    'updatedAtIso': updatedAt.toUtc().toIso8601String(),
    'archivedAtIso': archivedAt?.toUtc().toIso8601String(),
  };

  /// Strictly decodes a [Habit] from [json], rejecting extra/prototype keys,
  /// reserved IDs, raw length/line-break violations, out-of-range sort order,
  /// invalid calendar timestamps, invalid appearance values, or archive
  /// timestamp mismatches.
  ///
  /// For zero-loss upgrades from earlier v1 payloads:
  /// - An omitted `'icon'` key defaults to [HabitIcon.defaultValue].
  /// - An omitted `'color'` key defaults to [HabitColor.defaultValue].
  /// - An optional legacy `'timeOfDay'` key is accepted and ignored when its
  ///   value is a [String] of at most 32 characters, and rejected with
  ///   [FormatException] otherwise.
  ///
  /// When `'icon'` or `'color'` IS present, explicit `null`, non-[String]
  /// values, or unrecognized storage keys throw [FormatException].
  factory Habit.fromJson(Map<String, Object?> json) {
    assertAllowedJsonKeys(
      json,
      _habitAllowedKeys,
      optionalKeys: _habitLegacyOptionalKeys,
      objectName: 'Habit',
    );
    if (json.containsKey('timeOfDay')) {
      final Object? rawTimeOfDay = json['timeOfDay'];
      if (rawTimeOfDay is! String || rawTimeOfDay.length > 32) {
        throw const FormatException(
          'Legacy Habit timeOfDay field must be a String of at most 32 '
          'characters when present.',
        );
      }
    }
    final HabitIcon icon = _parseOptionalHabitIcon(json);
    final HabitColor color = _parseOptionalHabitColor(json);
    if (json
        case {
          'id': final String id,
          'title': final String rawTitle,
          'note': final String rawNote,
          'schedule': final Map<Object?, Object?> rawSchedule,
          'sortOrder': final int sortOrder,
          'isArchived': final bool isArchived,
          'createdAtIso': final String createdAtIso,
          'updatedAtIso': final String updatedAtIso,
        }
        when json.containsKey('reminder') &&
            json.containsKey('archivedAtIso')) {
      return _decodeValidatedHabit(
        id: id,
        rawTitle: rawTitle,
        rawNote: rawNote,
        icon: icon,
        color: color,
        rawSchedule: rawSchedule,
        rawReminder: json['reminder'],
        sortOrder: sortOrder,
        isArchived: isArchived,
        createdAtIso: createdAtIso,
        updatedAtIso: updatedAtIso,
        rawArchivedAt: json['archivedAtIso'],
      );
    }

    throw const FormatException('Invalid Habit JSON format.');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Habit &&
          id == other.id &&
          title == other.title &&
          note == other.note &&
          icon == other.icon &&
          color == other.color &&
          schedule == other.schedule &&
          reminder == other.reminder &&
          sortOrder == other.sortOrder &&
          isArchived == other.isArchived &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt &&
          archivedAt == other.archivedAt);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    note,
    icon,
    color,
    schedule,
    reminder,
    sortOrder,
    isArchived,
    createdAt,
    updatedAt,
    archivedAt,
  );
}

HabitIcon _parseOptionalHabitIcon(Map<String, Object?> json) {
  if (!json.containsKey('icon')) {
    return HabitIcon.defaultValue;
  }
  final Object? rawIcon = json['icon'];
  if (rawIcon is! String) {
    throw const FormatException('Habit icon must be a String when present.');
  }
  return HabitIcon.fromStorageKey(rawIcon);
}

HabitColor _parseOptionalHabitColor(Map<String, Object?> json) {
  if (!json.containsKey('color')) {
    return HabitColor.defaultValue;
  }
  final Object? rawColor = json['color'];
  if (rawColor is! String) {
    throw const FormatException('Habit color must be a String when present.');
  }
  return HabitColor.fromStorageKey(rawColor);
}

Habit _decodeValidatedHabit({
  required String id,
  required String rawTitle,
  required String rawNote,
  required HabitIcon icon,
  required HabitColor color,
  required Map<Object?, Object?> rawSchedule,
  required Object? rawReminder,
  required int sortOrder,
  required bool isArchived,
  required String createdAtIso,
  required String updatedAtIso,
  required Object? rawArchivedAt,
}) {
  if (!isValidHabitIdentifier(id)) {
    throw FormatException('Invalid habit id: "$id".');
  }
  if (rawTitle.length > 80 ||
      rawTitle.contains('\r') ||
      rawTitle.contains('\n')) {
    throw const FormatException(
      'Habit title must be a single line of at most 80 characters.',
    );
  }
  final String trimmedTitle = rawTitle.trim();
  if (trimmedTitle.isEmpty) {
    throw const FormatException('Habit title must be non-empty.');
  }
  if (rawNote.length > 240) {
    throw const FormatException('Habit note must be <= 240 characters.');
  }
  if (sortOrder < 0 || sortOrder > kMaxHabitSortOrder) {
    throw const FormatException('Habit sortOrder out of bounds.');
  }

  final HabitSchedule schedule = HabitSchedule.fromJson(
    _castStringMap(rawSchedule, fieldName: 'schedule'),
  );
  final HabitReminder? reminder = _parseOptionalReminder(rawReminder);

  final DateTime? createdAt = tryParseStrictIsoTimestamp(createdAtIso);
  final DateTime? updatedAt = tryParseStrictIsoTimestamp(updatedAtIso);
  if (createdAt == null || updatedAt == null) {
    throw const FormatException('Invalid createdAtIso or updatedAtIso.');
  }

  final DateTime? archivedAt = _parseArchivedAt(
    isArchived: isArchived,
    rawArchivedAt: rawArchivedAt,
  );

  return Habit(
    id: id,
    title: trimmedTitle,
    note: rawNote,
    icon: icon,
    color: color,
    schedule: schedule,
    reminder: reminder,
    sortOrder: sortOrder,
    isArchived: isArchived,
    createdAt: createdAt.toUtc(),
    updatedAt: updatedAt.toUtc(),
    archivedAt: archivedAt?.toUtc(),
  );
}

HabitReminder? _parseOptionalReminder(Object? rawReminder) {
  if (rawReminder == null) {
    return null;
  }
  if (rawReminder is! Map<Object?, Object?>) {
    throw const FormatException('Habit reminder must be object or null.');
  }
  return HabitReminder.fromJson(
    _castStringMap(rawReminder, fieldName: 'reminder'),
  );
}

DateTime? _parseArchivedAt({
  required bool isArchived,
  required Object? rawArchivedAt,
}) {
  if (!isArchived) {
    if (rawArchivedAt != null) {
      throw const FormatException(
        'Active habit must have archivedAtIso == null.',
      );
    }
    return null;
  }
  if (rawArchivedAt is! String) {
    throw const FormatException(
      'Archived habit must have a non-null archivedAtIso string.',
    );
  }
  final DateTime? parsed = tryParseStrictIsoTimestamp(rawArchivedAt);
  if (parsed == null) {
    throw const FormatException('Invalid archivedAtIso timestamp.');
  }
  return parsed;
}

/// Immutable create/update input payload validated before persistence.
final class const HabitDraft({
  /// Habit name entered by the user (`1..80` trimmed chars).
  required final String title,

  /// Optional short cue or goal (`0..240` trimmed chars).
  final String note = '',

  /// Curated visual icon chosen for the habit.
  final HabitIcon icon = HabitIcon.defaultValue,

  /// Curated color chosen for the habit.
  final HabitColor color = HabitColor.defaultValue,

  /// Daily or specific-weekday recurrence schedule.
  final HabitSchedule schedule = const HabitSchedule.daily(),

  /// Optional local daily reminder (`null` when disabled).
  final HabitReminder? reminder,
}) {
  /// Creates a [HabitDraft].
  this;
}

Map<String, Object?> _castStringMap(
  Map<Object?, Object?> raw, {
  required String fieldName,
}) {
  final Map<String, Object?> result = <String, Object?>{};
  for (final MapEntry<Object?, Object?> entry in raw.entries) {
    final Object? key = entry.key;
    if (key is! String) {
      throw FormatException('Map "$fieldName" has non-string key.');
    }
    result[key] = entry.value;
  }
  return result;
}
