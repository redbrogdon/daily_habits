import '../../utils/json_validation.dart';

const Object _settingsSentinel = Object();

/// Default theme preset identifier persisted when no custom style is chosen.
const String kDefaultThemePresetId = 'nordic-calm';

const Set<String> _habitSettingsAllowedKeys = <String>{
  'lastKnownTimezone',
  'notificationsPermissionPrompted',
};

const Set<String> _habitSettingsOptionalKeys = <String>{
  'themeMode',
  'themePresetId',
};

/// User-selected brightness mode persisted in [HabitSettings].
enum AppThemeMode {
  /// Follow the operating system's light or dark appearance.
  system('system'),

  /// Always render the light theme palette.
  light('light'),

  /// Always render the dark theme palette.
  dark('dark');

  const AppThemeMode(this.jsonValue);

  /// Canonical JSON string stored in `dh_v1_settings`.
  final String jsonValue;

  /// Strictly parses [raw] into an [AppThemeMode], throwing [FormatException]
  /// when unrecognized.
  static AppThemeMode fromJsonValue(String raw) {
    return switch (raw) {
      'system' => AppThemeMode.system,
      'light' => AppThemeMode.light,
      'dark' => AppThemeMode.dark,
      _ => throw FormatException('Invalid AppThemeMode value "$raw".'),
    };
  }
}

/// Device-local metadata and preferences persisted under `dh_v1_settings`.
final class const HabitSettings({
  /// Most recently observed IANA timezone identifier (e.g., `"America/New_York"`).
  final String? lastKnownTimezone,

  /// Whether the user has already been prompted for OS notification permission.
  final bool notificationsPermissionPrompted = false,

  /// Preferred light/dark/system brightness mode.
  final AppThemeMode themeMode = AppThemeMode.system,

  /// Selected [DesignThemePreset] slug identifier (`kDefaultThemePresetId` by default).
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
    'themeMode': themeMode.jsonValue,
    'themePresetId': themePresetId,
  };

  /// Strictly decodes [HabitSettings] from [json], rejecting extra/prototype
  /// keys, wrong types, control characters, or out-of-bounds strings.
  factory HabitSettings.fromJson(Map<String, Object?> json) {
    assertAllowedJsonKeys(
      json,
      _habitSettingsAllowedKeys,
      optionalKeys: _habitSettingsOptionalKeys,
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

    AppThemeMode parsedThemeMode = AppThemeMode.system;
    if (json.containsKey('themeMode')) {
      final Object? rawMode = json['themeMode'];
      if (rawMode is! String) {
        throw const FormatException('themeMode must be a string.');
      }
      parsedThemeMode = AppThemeMode.fromJsonValue(rawMode);
    }

    String parsedPresetId = kDefaultThemePresetId;
    if (json.containsKey('themePresetId')) {
      final Object? rawPreset = json['themePresetId'];
      if (rawPreset is! String || !isValidThemePresetId(rawPreset)) {
        throw const FormatException(
          'themePresetId must be a valid 1..40 character slug.',
        );
      }
      parsedPresetId = rawPreset;
    }

    return HabitSettings(
      lastKnownTimezone: timezone,
      notificationsPermissionPrompted: rawPrompted,
      themeMode: parsedThemeMode,
      themePresetId: parsedPresetId,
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
