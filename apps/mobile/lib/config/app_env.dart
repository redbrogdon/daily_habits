/// Compile-time environment configuration populated via `--dart-define-from-file`.
abstract final class AppEnv {
  /// Human-readable application display name.
  static const String appDisplayName = String.fromEnvironment(
    'APP_DISPLAY_NAME',
    defaultValue: 'Daily Habits',
  );

  /// Active environment label (`dev`, `staging`, `prod`).
  static const String appEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'dev',
  );
}
