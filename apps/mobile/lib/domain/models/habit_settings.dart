import '../../utils/json_validation.dart';

const Object _settingsSentinel = Object();

const Set<String> _habitSettingsAllowedKeys = <String>{
  'lastKnownTimezone',
  'notificationsPermissionPrompted',
};

/// Device-local metadata persisted under `dh_v1_settings`.
final class const HabitSettings({
  /// Most recently observed IANA timezone identifier (e.g., `"America/New_York"`).
  final String? lastKnownTimezone,

  /// Whether the user has already been prompted for OS notification permission.
  final bool notificationsPermissionPrompted = false,
}) {
  /// Creates a [HabitSettings] instance.
  this;

  /// Default metadata used when `dh_v1_settings` does not exist yet.
  const HabitSettings.defaults() : this();

  /// Returns a copy of these settings with selectively replaced fields.
  HabitSettings copyWith({
    Object? lastKnownTimezone = _settingsSentinel,
    bool? notificationsPermissionPrompted,
  }) {
    return HabitSettings(
      lastKnownTimezone: identical(lastKnownTimezone, _settingsSentinel)
          ? this.lastKnownTimezone
          : lastKnownTimezone as String?,
      notificationsPermissionPrompted:
          notificationsPermissionPrompted ??
          this.notificationsPermissionPrompted,
    );
  }

  /// Serializes these settings to a JSON-compatible map.
  Map<String, Object?> toJson() => <String, Object?>{
    'lastKnownTimezone': lastKnownTimezone,
    'notificationsPermissionPrompted': notificationsPermissionPrompted,
  };

  /// Strictly decodes [HabitSettings] from [json], rejecting extra/prototype
  /// keys, wrong types, control characters, or out-of-bounds timezone strings.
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

    return HabitSettings(
      lastKnownTimezone: timezone,
      notificationsPermissionPrompted: rawPrompted,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HabitSettings &&
          lastKnownTimezone == other.lastKnownTimezone &&
          notificationsPermissionPrompted ==
              other.notificationsPermissionPrompted);

  @override
  int get hashCode =>
      Object.hash(lastKnownTimezone, notificationsPermissionPrompted);
}
