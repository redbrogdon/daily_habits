import '../../utils/json_validation.dart';
import 'habit.dart';

const Object _settingsSentinel = Object();

/// Default theme preset slug matching `AppTheme.defaultPreset` (`Nordic Calm`).
const String kDefaultThemePresetId = 'nordic-calm';

const Set<String> _habitSettingsAllowedKeys = <String>{
  'lastKnownTimezone',
  'notificationsPermissionPrompted',
  'themeMode',
  'themePresetId',
  'endOfDayReminder',
};

/// User-selectable brightness mode persisted in [HabitSettings].
///
/// Kept pure Dart so the domain layer does not depend on Flutter's UI layer.
enum AppThemeMode {
  /// Follow the operating system's light or dark setting.
  system(storageKey: 'system'),

  /// Always render the light color scheme.
  light(storageKey: 'light'),

  /// Always render the dark color scheme.
  dark(storageKey: 'dark');

  /// Creates an [AppThemeMode] with its canonical persisted [storageKey].
  const AppThemeMode({required this.storageKey});

  /// Canonical lowercase JSON value stored in `dh_v1_settings`.
  final String storageKey;

  /// Parses [value] into an [AppThemeMode], or returns `null` if unrecognized.
  static AppThemeMode? tryFromStorageKey(String value) {
    for (final AppThemeMode mode in AppThemeMode.values) {
      if (mode.storageKey == value) {
        return mode;
      }
    }
    return null;
  }
}

/// Device-local metadata and user preferences persisted under `dh_v1_settings`.
final class const HabitSettings({
  /// Most recently observed IANA timezone identifier (e.g., `"America/New_York"`).
  final String? lastKnownTimezone,

  /// Whether the user has already been prompted for OS notification permission.
  final bool notificationsPermissionPrompted = false,

  /// User-selected app brightness mode (`system`, `light`, or `dark`).
  final AppThemeMode themeMode = AppThemeMode.system,

  /// Identifier of the selected design system theme preset.
  final String themePresetId = kDefaultThemePresetId,

  /// Optional daily end-of-day check-in reminder (`null` when disabled).
  final HabitReminder? endOfDayReminder,
}) {
  /// Creates a [HabitSettings] instance.
  this;

  /// Default metadata used when `dh_v1_settings` does not exist yet.
  const HabitSettings.defaults() : this();

  /// Returns a copy of these settings with selectively replaced fields.
  ///
  /// Passing `lastKnownTimezone: null` or `endOfDayReminder: null` explicitly
  /// clears the corresponding field; omitting them preserves the current value.
  HabitSettings copyWith({
    Object? lastKnownTimezone = _settingsSentinel,
    bool? notificationsPermissionPrompted,
    AppThemeMode? themeMode,
    String? themePresetId,
    Object? endOfDayReminder = _settingsSentinel,
  }) {
    return HabitSettings(
      lastKnownTimezone: identical(lastKnownTimezone, _settingsSentinel)
          ? this.lastKnownTimezone
          : lastKnownTimezone as String?,
      notificationsPermissionPrompted:
          notificationsPermissionPrompted ??
          this.notificationsPermissionPrompted,
      themeMode: themeMode ?? this.themeMode,
      themePresetId: themePresetId ?? this.themePresetId,
      endOfDayReminder: identical(endOfDayReminder, _settingsSentinel)
          ? this.endOfDayReminder
          : endOfDayReminder as HabitReminder?,
    );
  }

  /// Serializes these settings to a JSON-compatible map.
  Map<String, Object?> toJson() => <String, Object?>{
    'lastKnownTimezone': lastKnownTimezone,
    'notificationsPermissionPrompted': notificationsPermissionPrompted,
    'themeMode': themeMode.storageKey,
    'themePresetId': themePresetId,
    'endOfDayReminder': endOfDayReminder?.toJson(),
  };

  /// Strictly decodes [HabitSettings] from [json], rejecting extra/prototype
  /// keys, wrong types, control characters, or out-of-bounds strings while
  /// defaulting omitted appearance and end-of-day reminder fields for
  /// pre-existing v1 records.
  factory HabitSettings.fromJson(Map<String, Object?> json) {
    assertAllowedJsonKeys(
      json,
      _habitSettingsAllowedKeys,
      objectName: 'HabitSettings',
    );
    if (!json.containsKey('lastKnownTimezone') ||
        !json.containsKey('notificationsPermissionPrompted')) {
      throw const FormatException('Invalid HabitSettings JSON format.');
    }

    final Object? rawTimezone = json['lastKnownTimezone'];
    String? timezone;
    if (rawTimezone != null) {
      if (rawTimezone is! String || !isValidTimezoneIdentifier(rawTimezone)) {
        throw const FormatException(
          'lastKnownTimezone must be a valid 1..120 character timezone string.',
        );
      }
      timezone = rawTimezone;
    }

    final Object? rawPrompted = json['notificationsPermissionPrompted'];
    if (rawPrompted is! bool) {
      throw const FormatException(
        'notificationsPermissionPrompted must be a bool.',
      );
    }

    AppThemeMode themeMode = AppThemeMode.system;
    if (json.containsKey('themeMode')) {
      final Object? rawThemeMode = json['themeMode'];
      if (rawThemeMode is! String) {
        throw const FormatException('themeMode must be a string.');
      }
      final AppThemeMode? parsed = AppThemeMode.tryFromStorageKey(rawThemeMode);
      if (parsed == null) {
        throw const FormatException('Unrecognized themeMode value.');
      }
      themeMode = parsed;
    }

    String themePresetId = kDefaultThemePresetId;
    if (json.containsKey('themePresetId')) {
      final Object? rawPresetId = json['themePresetId'];
      if (rawPresetId is! String || !isValidThemePresetId(rawPresetId)) {
        throw const FormatException(
          'themePresetId must be a valid 1..48 character slug.',
        );
      }
      themePresetId = rawPresetId;
    }

    HabitReminder? endOfDayReminder;
    if (json.containsKey('endOfDayReminder')) {
      final Object? rawEndOfDay = json['endOfDayReminder'];
      if (rawEndOfDay != null) {
        if (rawEndOfDay is! Map<Object?, Object?>) {
          throw const FormatException(
            'endOfDayReminder must be a JSON object or null.',
          );
        }
        final Map<String, Object?> reminderMap = <String, Object?>{};
        for (final MapEntry<Object?, Object?> entry in rawEndOfDay.entries) {
          final Object? key = entry.key;
          if (key is! String) {
            throw const FormatException(
              'endOfDayReminder must have string keys.',
            );
          }
          reminderMap[key] = entry.value;
        }
        endOfDayReminder = HabitReminder.fromJson(reminderMap);
      }
    }

    return HabitSettings(
      lastKnownTimezone: timezone,
      notificationsPermissionPrompted: rawPrompted,
      themeMode: themeMode,
      themePresetId: themePresetId,
      endOfDayReminder: endOfDayReminder,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HabitSettings &&
          lastKnownTimezone == other.lastKnownTimezone &&
          notificationsPermissionPrompted ==
              other.notificationsPermissionPrompted &&
          themeMode == other.themeMode &&
          themePresetId == other.themePresetId &&
          endOfDayReminder == other.endOfDayReminder);

  @override
  int get hashCode => Object.hash(
    lastKnownTimezone,
    notificationsPermissionPrompted,
    themeMode,
    themePresetId,
    endOfDayReminder,
  );
}
