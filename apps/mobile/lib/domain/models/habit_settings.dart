import '../../utils/json_validation.dart';

const Object _settingsSentinel = Object();

/// Default theme preset slug matching `AppTheme.defaultPreset` (`Nordic Calm`).
const String kDefaultThemePresetId = 'nordic-calm';

const Set<String> _habitSettingsAllowedKeys = <String>{
  'lastKnownTimezone',
  'notificationsPermissionPrompted',
  'themeMode',
  'themePresetId',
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
}) {
  /// Creates a [HabitSettings] instance.
  this;

  /// Default metadata used when `dh_v1_settings` does not exist yet.
  const HabitSettings.defaults() : this();

  /// Returns a copy of these settings with selectively replaced fields.
  HabitSettings copyWith({
    Object? lastKnownTimezone = _settingsSentinel,
    bool? notificationsPermissionPrompted,
    AppThemeMode? themeMode,
    String? themePresetId,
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
    );
  }

  /// Serializes these settings to a JSON-compatible map.
  Map<String, Object?> toJson() => <String, Object?>{
    'lastKnownTimezone': lastKnownTimezone,
    'notificationsPermissionPrompted': notificationsPermissionPrompted,
    'themeMode': themeMode.storageKey,
    'themePresetId': themePresetId,
  };

  /// Strictly decodes [HabitSettings] from [json], rejecting extra/prototype
  /// keys, wrong types, control characters, or out-of-bounds strings while
  /// defaulting omitted appearance fields for pre-existing v1 records.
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

    return HabitSettings(
      lastKnownTimezone: timezone,
      notificationsPermissionPrompted: rawPrompted,
      themeMode: themeMode,
      themePresetId: themePresetId,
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
          themePresetId == other.themePresetId);

  @override
  int get hashCode => Object.hash(
    lastKnownTimezone,
    notificationsPermissionPrompted,
    themeMode,
    themePresetId,
  );
}
