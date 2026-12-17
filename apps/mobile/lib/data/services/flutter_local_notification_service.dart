import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../domain/errors/domain_error.dart';
import '../../domain/logic/habit_validator.dart';
import '../../domain/logic/reminder_schedule_engine.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/habit_today_status.dart';
import '../../domain/models/local_date.dart';
import '../../utils/json_validation.dart';
import '../../utils/result.dart';
import '../repositories/habit_repository.dart';
import '../repositories/local_habit_repository.dart';
import 'android_reminder_bridge.dart';
import 'local_storage_service.dart';
import 'notification_action_bridge.dart';
import 'reminder_notification_service.dart';

/// Ephemeral `SharedPreferencesAsync` key storing active same-day iOS snooze
/// expirations. Owned strictly by [FlutterLocalNotificationService] (never
/// scanned by `LocalHabitRepository.load()`).
const String kIosReminderSnoozesStorageKey = 'dh_v1_ios_reminder_snoozes';

/// Pre-parse UTF-8 byte cap (`512 KiB`) enforced on ephemeral scheduler caches.
const int kMaxEphemeralSchedulerBytes = 512 * 1024;

/// Maximum number of active snooze entries accepted in
/// [kIosReminderSnoozesStorageKey].
const int kMaxIosSnoozeEntries = 200;

const Set<String> _kForbiddenSnoozeKeys = <String>{
  '__proto__',
  'constructor',
  'prototype',
};

Future<void> _backgroundActionQueueTail = Future<void>.value();

/// Ephemeral same-day iOS snooze entry persisted under
/// [kIosReminderSnoozesStorageKey].
final class const IosHabitSnoozeEntry({
  /// Local calendar date (`YYYY-MM-DD`) on which snooze was triggered.
  required final String dateIso,

  /// UTC epoch milliseconds when the 30-minute snooze expires.
  required final int snoozedUntilEpochMs,
}) {
  /// Creates an [IosHabitSnoozeEntry].
  this;
}

/// Self-healing store for [kIosReminderSnoozesStorageKey].
///
/// Enforces the `512 KiB` pre-parse byte cap, prototype-pollution key checks,
/// strict habit ID/date validation, and max-entry bounds. Any malformed or
/// corrupted entry resets silently to empty without impacting core
/// `HabitRepository` storage.
final class IosReminderSnoozeStore {
  /// Creates an [IosReminderSnoozeStore].
  IosReminderSnoozeStore({this._preferences});

  SharedPreferencesAsync? _preferences;

  SharedPreferencesAsync get _prefs =>
      _preferences ??= SharedPreferencesAsync();

  /// Reads valid, non-expired same-day snooze entries for [today] and
  /// [nowEpochMs]. Resets the key silently if raw bytes are corrupt.
  Future<Map<String, IosHabitSnoozeEntry>> readActive({
    required LocalDate today,
    required int nowEpochMs,
  }) async {
    try {
      final String? raw = await _prefs.getString(kIosReminderSnoozesStorageKey);
      if (raw == null || raw.isEmpty) {
        return <String, IosHabitSnoozeEntry>{};
      }
      if (utf8.encode(raw).length > kMaxEphemeralSchedulerBytes) {
        await _resetSilently();
        return <String, IosHabitSnoozeEntry>{};
      }

      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        await _resetSilently();
        return <String, IosHabitSnoozeEntry>{};
      }
      assertAllowedJsonKeys(decoded, const <String>{
        'schemaVersion',
        'snoozes',
      }, objectName: 'IosReminderSnoozes');
      if (decoded['schemaVersion'] != 1) {
        await _resetSilently();
        return <String, IosHabitSnoozeEntry>{};
      }
      final Object? rawSnoozes = decoded['snoozes'];
      if (rawSnoozes is! Map<String, Object?>) {
        await _resetSilently();
        return <String, IosHabitSnoozeEntry>{};
      }
      if (rawSnoozes.length > kMaxIosSnoozeEntries) {
        await _resetSilently();
        return <String, IosHabitSnoozeEntry>{};
      }

      final String todayIso = today.toIsoDate();
      final Map<String, IosHabitSnoozeEntry> result =
          <String, IosHabitSnoozeEntry>{};
      for (final MapEntry<String, Object?> entry in rawSnoozes.entries) {
        final String habitId = entry.key;
        if (_kForbiddenSnoozeKeys.contains(habitId) ||
            !HabitValidator.isValidHabitId(habitId)) {
          await _resetSilently();
          return <String, IosHabitSnoozeEntry>{};
        }
        final Object? value = entry.value;
        if (value is! Map<String, Object?>) {
          await _resetSilently();
          return <String, IosHabitSnoozeEntry>{};
        }
        assertAllowedJsonKeys(value, const <String>{
          'dateIso',
          'snoozedUntilEpochMs',
        }, objectName: 'IosHabitSnoozeEntry');
        final Object? rawDateIso = value['dateIso'];
        final Object? rawUntil = value['snoozedUntilEpochMs'];
        if (rawDateIso is! String ||
            LocalDate.tryParse(rawDateIso) == null ||
            rawUntil is! int ||
            rawUntil <= 0) {
          await _resetSilently();
          return <String, IosHabitSnoozeEntry>{};
        }
        if (rawDateIso == todayIso && rawUntil > nowEpochMs) {
          result[habitId] = IosHabitSnoozeEntry(
            dateIso: rawDateIso,
            snoozedUntilEpochMs: rawUntil,
          );
        }
      }
      return result;
    } on Object {
      await _resetSilently();
      return <String, IosHabitSnoozeEntry>{};
    }
  }

  /// Writes [entry] for [habitId], pruning expired or non-today entries.
  Future<void> put({
    required String habitId,
    required IosHabitSnoozeEntry entry,
    required LocalDate today,
    required int nowEpochMs,
  }) async {
    if (!HabitValidator.isValidHabitId(habitId)) {
      return;
    }
    final Map<String, IosHabitSnoozeEntry> current = await readActive(
      today: today,
      nowEpochMs: nowEpochMs,
    );
    current[habitId] = entry;
    await _writeMap(current);
  }

  /// Removes any active snooze entry for [habitId].
  Future<void> remove({
    required String habitId,
    required LocalDate today,
    required int nowEpochMs,
  }) async {
    final Map<String, IosHabitSnoozeEntry> current = await readActive(
      today: today,
      nowEpochMs: nowEpochMs,
    );
    if (!current.containsKey(habitId)) {
      return;
    }
    current.remove(habitId);
    await _writeMap(current);
  }

  /// Persists only active [entries] belonging to valid [allowedHabitIds].
  Future<void> pruneTo({
    required Map<String, IosHabitSnoozeEntry> entries,
    required Set<String> allowedHabitIds,
  }) async {
    final Map<String, IosHabitSnoozeEntry> filtered =
        <String, IosHabitSnoozeEntry>{
          for (final MapEntry<String, IosHabitSnoozeEntry> e in entries.entries)
            if (allowedHabitIds.contains(e.key)) e.key: e.value,
        };
    await _writeMap(filtered);
  }

  Future<void> _writeMap(Map<String, IosHabitSnoozeEntry> entries) async {
    try {
      final Map<String, Object?> encodedSnoozes = <String, Object?>{};
      int count = 0;
      for (final MapEntry<String, IosHabitSnoozeEntry> e in entries.entries) {
        if (count >= kMaxIosSnoozeEntries) {
          break;
        }
        encodedSnoozes[e.key] = <String, Object?>{
          'dateIso': e.value.dateIso,
          'snoozedUntilEpochMs': e.value.snoozedUntilEpochMs,
        };
        count += 1;
      }
      final String encoded = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'snoozes': encodedSnoozes,
      });
      if (utf8.encode(encoded).length > kMaxEphemeralSchedulerBytes) {
        await _resetSilently();
        return;
      }
      await _prefs.setString(kIosReminderSnoozesStorageKey, encoded);
    } on Object {
      // Ephemeral cache write failures must never block core persistence.
    }
  }

  Future<void> _resetSilently() async {
    try {
      await _prefs.remove(kIosReminderSnoozesStorageKey);
    } on Object {
      // Ignore ephemeral cache cleanup errors.
    }
  }
}

/// Computes the next strictly-future daily [tz.TZDateTime] trigger in
/// [location] for wall-clock ([hour], [minute]) relative to [now].
tz.TZDateTime computeNextDailyTrigger({
  required tz.Location location,
  required tz.TZDateTime now,
  required int hour,
  required int minute,
}) {
  final tz.TZDateTime candidate = tz.TZDateTime(
    location,
    now.year,
    now.month,
    now.day,
    hour,
    minute,
  );
  if (candidate.isAfter(now)) {
    return candidate;
  }
  return tz.TZDateTime(
    location,
    now.year,
    now.month,
    now.day + 1,
    hour,
    minute,
  );
}

/// Computes the next strictly-future weekly [tz.TZDateTime] trigger in
/// [location] matching ISO [isoWeekday] (`1` = Mon .. `7` = Sun) at wall-clock
/// ([hour], [minute]) relative to [now].
tz.TZDateTime computeNextWeekdayTrigger({
  required tz.Location location,
  required tz.TZDateTime now,
  required int isoWeekday,
  required int hour,
  required int minute,
}) {
  RangeError.checkValueInInterval(isoWeekday, 1, 7, 'isoWeekday');
  final int dayDelta = (isoWeekday - now.weekday + 7) % 7;
  final tz.TZDateTime candidate = tz.TZDateTime(
    location,
    now.year,
    now.month,
    now.day + dayDelta,
    hour,
    minute,
  );
  if (candidate.isAfter(now)) {
    return candidate;
  }
  return tz.TZDateTime(
    location,
    now.year,
    now.month,
    now.day + dayDelta + 7,
    hour,
    minute,
  );
}

/// Builds platform [InitializationSettings] for Daily Habits reminders,
/// registering the exact 3 iOS background actions (`'Done'`, `'Skipped'`,
/// `'Snooze'`) without requesting OS permissions on startup.
InitializationSettings buildHabitReminderInitializationSettings() {
  const AndroidInitializationSettings androidSettings =
      AndroidInitializationSettings('@drawable/ic_stat_daily_habits');
  final DarwinInitializationSettings darwinSettings =
      DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        notificationCategories: <DarwinNotificationCategory>[
          DarwinNotificationCategory(
            kHabitReminderCategoryId,
            actions: <DarwinNotificationAction>[
              DarwinNotificationAction.plain(
                kNotificationActionMarkDone,
                kNotificationActionLabelDone,
              ),
              DarwinNotificationAction.plain(
                kNotificationActionSkipToday,
                kNotificationActionLabelSkipped,
              ),
              DarwinNotificationAction.plain(
                kNotificationActionSnooze,
                kNotificationActionLabelSnooze,
              ),
            ],
          ),
        ],
      );
  return InitializationSettings(android: androidSettings, iOS: darwinSettings);
}

/// Builds shared [NotificationDetails] for Daily Habits reminders:
/// - Android channel v2 (`daily_habits_reminders_v2`, `Importance.high`,
///   `Priority.high`, vibration `[0, 250, 150, 250]` ms, `onlyAlertOnce: false`)
///   with 3 non-UI actions (`'Done'`, `'Skipped'`, `'Snooze'`);
/// - iOS `DarwinNotificationDetails` with `presentAlert`, `presentBanner`,
///   `presentSound`, `presentList`, and [kHabitReminderCategoryId].
NotificationDetails buildHabitReminderNotificationDetails() {
  return NotificationDetails(
    android: AndroidNotificationDetails(
      kHabitReminderChannelId,
      kHabitReminderChannelName,
      channelDescription: kHabitReminderChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
      enableVibration: true,
      vibrationPattern: Int64List.fromList(kReminderVibrationPatternMs),
      onlyAlertOnce: false,
      actions: const <AndroidNotificationAction>[
        AndroidNotificationAction(
          kNotificationActionMarkDone,
          kNotificationActionLabelDone,
          showsUserInterface: false,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          kNotificationActionSkipToday,
          kNotificationActionLabelSkipped,
          showsUserInterface: false,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          kNotificationActionSnooze,
          kNotificationActionLabelSnooze,
          showsUserInterface: false,
          cancelNotification: true,
        ),
      ],
    ),
    iOS: const DarwinNotificationDetails(
      categoryIdentifier: kHabitReminderCategoryId,
      presentAlert: true,
      presentBanner: true,
      presentSound: true,
      presentList: true,
    ),
  );
}

/// Builds [NotificationDetails] for the optional daily end-of-day reminder:
/// - Android channel v2 (`daily_habits_reminders_v2`, `Importance.high`,
///   `Priority.high`, vibration `[0, 250, 150, 250]` ms, `onlyAlertOnce: false`)
///   with NO action buttons;
/// - iOS `DarwinNotificationDetails` with `presentAlert`, `presentBanner`,
///   `presentSound`, `presentList`, and NO `categoryIdentifier` (tap opens app).
NotificationDetails buildEndOfDayNotificationDetails() {
  return NotificationDetails(
    android: AndroidNotificationDetails(
      kHabitReminderChannelId,
      kHabitReminderChannelName,
      channelDescription: kHabitReminderChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
      enableVibration: true,
      vibrationPattern: Int64List.fromList(kReminderVibrationPatternMs),
      onlyAlertOnce: false,
    ),
    iOS: const DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentSound: true,
      presentList: true,
    ),
  );
}

bool _isSupportedRepositoryActionId(String? actionId) =>
    actionId == kNotificationActionMarkDone ||
    actionId == kNotificationActionSkipToday;

bool _isSupportedBackgroundActionId(String? actionId) =>
    _isSupportedRepositoryActionId(actionId) ||
    actionId == kNotificationActionSnooze;

/// Applies a supported interactive repository notification action
/// ([kNotificationActionMarkDone] or [kNotificationActionSkipToday]) for
/// today against [repository].
///
/// Returns:
/// - `Ok(true)` if an active habit was idempotently updated;
/// - `Ok(false)` if [responseType], [actionId], or [payload] is ignored,
///   storage is corrupted or unreadable, the habit is missing or archived,
///   or `skip_today` targets a habit not scheduled for today;
/// - `Error(...)` if persisting the status transition failed.
Future<Result<bool>> applyHabitNotificationAction({
  required String? payload,
  required String? actionId,
  required NotificationResponseType responseType,
  required HabitRepository repository,
  DateTime Function()? clock,
  void Function(String habitId)? onActionApplied,
}) async {
  if (responseType != NotificationResponseType.selectedNotificationAction) {
    return const Result<bool>.ok(false);
  }
  if (!_isSupportedRepositoryActionId(actionId)) {
    return const Result<bool>.ok(false);
  }
  if (payload == null || !HabitValidator.isValidHabitId(payload)) {
    return const Result<bool>.ok(false);
  }

  final Result<HabitStoreSnapshot> loadResult = await repository.load();
  final HabitStoreSnapshot snapshot;
  switch (loadResult) {
    case Error<HabitStoreSnapshot>():
      return const Result<bool>.ok(false);
    case Ok<HabitStoreSnapshot>(value: final HabitStoreSnapshot loaded):
      snapshot = loaded;
  }

  if (snapshot.health is! StorageHealthReady) {
    return const Result<bool>.ok(false);
  }

  final Habit? habit = snapshot.habitById(payload);
  if (habit == null || habit.isArchived) {
    return const Result<bool>.ok(false);
  }

  final LocalDate today = LocalDate.today(clock);
  final HabitTodayStatus targetStatus;
  if (actionId == kNotificationActionSkipToday) {
    if (!habit.schedule.isScheduledOn(today)) {
      return const Result<bool>.ok(false);
    }
    targetStatus = HabitTodayStatus.skipped;
  } else {
    targetStatus = HabitTodayStatus.completed;
  }

  final Result<HabitTodayStatus> statusResult = await repository
      .setHabitDayStatus(habitId: payload, date: today, status: targetStatus);
  if (statusResult case Error<HabitTodayStatus>(:final Exception error)) {
    return Result<bool>.error(error);
  }

  try {
    onActionApplied?.call(payload);
  } on Object {
    // Isolate foreground signaling errors from background persistence.
  }
  return const Result<bool>.ok(true);
}

/// Marks a habit complete for today in response to an interactive `"Done"`
/// notification action.
///
/// Preserved as a backward-compatible wrapper around
/// [applyHabitNotificationAction] strictly scoped to
/// [kNotificationActionMarkDone].
Future<Result<bool>> completeHabitFromNotificationAction({
  required String? payload,
  required String? actionId,
  required NotificationResponseType responseType,
  required HabitRepository repository,
  DateTime Function()? clock,
  void Function(String habitId)? onCompleted,
}) {
  if (actionId != kNotificationActionMarkDone) {
    return Future<Result<bool>>.value(const Result<bool>.ok(false));
  }
  return applyHabitNotificationAction(
    payload: payload,
    actionId: actionId,
    responseType: responseType,
    repository: repository,
    clock: clock,
    onActionApplied: onCompleted,
  );
}

Future<Result<bool>> _handleBackgroundSnooze({
  required String habitId,
  required HabitRepository repository,
  Future<void> Function(Habit habit, String actionId)? onSyncIosReminder,
}) async {
  final Result<HabitStoreSnapshot> loadResult = await repository.load();
  if (loadResult
      case Ok<HabitStoreSnapshot>(value: final HabitStoreSnapshot snap)
      when snap.health is StorageHealthReady) {
    final Habit? habit = snap.habitById(habitId);
    if (habit == null || habit.isArchived || habit.reminder == null) {
      return const Result<bool>.ok(false);
    }
    if (onSyncIosReminder != null) {
      await onSyncIosReminder(habit, kNotificationActionSnooze);
    }
    return const Result<bool>.ok(true);
  }
  return const Result<bool>.ok(false);
}

/// Serializes background `"Done"`, `"Skipped"`, and `"Snooze"` notification
/// actions through a non-poisoning FIFO queue so rapid concurrent taps on
/// multiple notifications never race on shared monthly completion shards,
/// `dh_v1_skips`, or iOS reminder schedules.
Future<Result<bool>> enqueueBackgroundNotificationAction({
  required NotificationResponse response,
  required HabitRepository Function() repositoryFactory,
  DateTime Function()? clock,
  void Function(String habitId)? onCompleted,
  Future<void> Function(Habit habit, String actionId)? onSyncIosReminder,
  Future<void> Function(HabitStoreSnapshot snapshot)? onSyncIosEndOfDay,
}) {
  if (response.notificationResponseType !=
          NotificationResponseType.selectedNotificationAction ||
      !_isSupportedBackgroundActionId(response.actionId)) {
    return Future<Result<bool>>.value(const Result<bool>.ok(false));
  }
  final String? payload = response.payload;
  if (payload == null || !HabitValidator.isValidHabitId(payload)) {
    return Future<Result<bool>>.value(const Result<bool>.ok(false));
  }

  final Completer<Result<bool>> completer = Completer<Result<bool>>();
  // Catch all throwables so a failed background action never poisons the queue.
  _backgroundActionQueueTail = _backgroundActionQueueTail.then((_) async {
    HabitRepository? repository;
    try {
      repository = repositoryFactory();
      final String actionId = response.actionId!;
      if (actionId == kNotificationActionSnooze) {
        completer.complete(
          await _handleBackgroundSnooze(
            habitId: payload,
            repository: repository,
            onSyncIosReminder: onSyncIosReminder,
          ),
        );
        return;
      }

      final Result<bool> result = await applyHabitNotificationAction(
        payload: payload,
        actionId: actionId,
        responseType: response.notificationResponseType,
        repository: repository,
        clock: clock,
        onActionApplied: onCompleted,
      );
      if (result case Ok<bool>(value: true)) {
        final HabitStoreSnapshot snap = repository.snapshot.value;
        final Habit? habit = snap.habitById(payload);
        if (habit != null &&
            habit.reminder != null &&
            onSyncIosReminder != null) {
          try {
            await onSyncIosReminder(habit, actionId);
          } on Object {
            // Isolate notification reschedule failures from repository write.
          }
        }
        if (snap.settings.endOfDayReminder != null &&
            onSyncIosEndOfDay != null) {
          try {
            await onSyncIosEndOfDay(snap);
          } on Object {
            // Isolate EoD reschedule failures from repository write.
          }
        }
      }
      completer.complete(result);
    } on Object catch (error) {
      completer.complete(
        Result<bool>.error(
          error is Exception
              ? error
              : AppException.fromCode(DomainErrorCode.storageWriteFailed),
        ),
      );
    } finally {
      repository?.dispose();
    }
  });
  return completer.future;
}

/// Top-level background isolate entrypoint invoked by
/// `flutter_local_notifications` on iOS when the user taps `"Done"`,
/// `"Skipped"`, or `"Snooze"` on a delivered reminder notification without
/// opening the app.
@pragma('vm:entry-point')
Future<void> handleBackgroundNotificationResponse(
  NotificationResponse response,
) async {
  if (response.notificationResponseType !=
          NotificationResponseType.selectedNotificationAction ||
      !_isSupportedBackgroundActionId(response.actionId)) {
    return;
  }
  final String? payload = response.payload;
  if (payload == null || !HabitValidator.isValidHabitId(payload)) {
    return;
  }

  try {
    WidgetsFlutterBinding.ensureInitialized();
    ensureBackgroundPluginsInitialized();
    final FlutterLocalNotificationService service =
        FlutterLocalNotificationService();
    await enqueueBackgroundNotificationAction(
      response: response,
      repositoryFactory: () =>
          LocalHabitRepository(storage: SharedPreferencesLocalStorageService()),
      onCompleted: notifyForegroundHabitCompleted,
      onSyncIosReminder: (Habit habit, String actionId) async {
        if (actionId == kNotificationActionSnooze) {
          await service.snoozeHabit(habit);
        } else {
          await service.syncHabit(habit, isResolvedToday: true);
        }
      },
      onSyncIosEndOfDay: (HabitStoreSnapshot snap) async {
        final HabitReminder? eod = snap.settings.endOfDayReminder;
        if (eod == null) {
          return;
        }
        final LocalDate today = LocalDate.today();
        final Set<String> resolvedIds = <String>{
          for (final Habit h in snap.activeHabits)
            if (snap.statusOn(h.id, today) != HabitTodayStatus.pending) h.id,
        };
        await service.syncEndOfDayReminder(
          eod,
          activeHabits: snap.activeHabits,
          resolvedTodayHabitIds: resolvedIds,
        );
      },
    );
  } on Object {
    // Never allow an unhandled exception to crash a background isolate.
  }
}

/// Production iOS and Android [ReminderNotificationService]:
/// - **Android:** Routes scheduling, vibration channel v2, exact-alarm checks,
///   and durable background action draining through [AndroidReminderBridge]
///   (`MethodChannel('dev.redbrogdon.dailyhabits/reminders')`) backed by the
///   native Kotlin self-chaining `AlarmManager` engine (1 alarm per habit).
/// - **iOS:** Uses `flutter_local_notifications` with 3 background actions
///   (`'Done'`, `'Skipped'`, `'Snooze'`), deterministic `<= 64`-slot budget
///   planning via [ReminderScheduleEngine], and self-healing
///   [IosReminderSnoozeStore].
///
/// Contains ZERO `dart:io` imports so Web targets compile cleanly.
final class FlutterLocalNotificationService
    implements ReminderNotificationService {
  /// Creates a [FlutterLocalNotificationService].
  FlutterLocalNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    AndroidReminderBridge? androidBridge,
    IosReminderSnoozeStore? iosSnoozeStore,
    DateTime Function()? clock,
    @visibleForTesting this._platformOverride,
    @visibleForTesting this._timezoneProvider,
    @visibleForTesting this._permissionStatusProvider,
    @visibleForTesting this._requestPermissionProvider,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _androidBridge = androidBridge ?? MethodChannelAndroidReminderBridge(),
       _iosSnoozeStore = iosSnoozeStore ?? IosReminderSnoozeStore(),
       _clock = clock ?? DateTime.now;

  final FlutterLocalNotificationsPlugin _plugin;
  final AndroidReminderBridge _androidBridge;
  final IosReminderSnoozeStore _iosSnoozeStore;
  final DateTime Function() _clock;
  final TargetPlatform? _platformOverride;
  final Future<String?> Function()? _timezoneProvider;
  final Future<NotificationPermissionStatus> Function()?
  _permissionStatusProvider;
  final Future<NotificationPermissionStatus> Function()?
  _requestPermissionProvider;

  bool _initialized = false;
  bool _timeZonesInitialized = false;
  void Function(String habitId)? _onNotificationTap;
  void Function()? _onEndOfDayReminderTap;
  void Function(String habitId)? _onMarkHabitDone;
  void Function(String habitId)? _onSkipHabitToday;
  void Function(String habitId)? _onSnoozeHabit;
  void Function()? _onPendingNativeActions;

  TargetPlatform get _effectivePlatform =>
      _platformOverride ?? defaultTargetPlatform;

  bool get _isAndroid =>
      (_platformOverride != null || !kIsWeb) &&
      _effectivePlatform == TargetPlatform.android;

  bool get _isIos =>
      (_platformOverride != null || !kIsWeb) &&
      _effectivePlatform == TargetPlatform.iOS;

  bool get _isSupportedMobilePlatform => _isAndroid || _isIos;

  @override
  Future<Result<void>> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function(String habitId)? onMarkHabitDone,
    void Function(String habitId)? onSkipHabitToday,
    void Function(String habitId)? onSnoozeHabit,
    void Function()? onPendingNativeActions,
  }) async {
    _onNotificationTap = onNotificationTap;
    _onEndOfDayReminderTap = onEndOfDayReminderTap;
    _onMarkHabitDone = onMarkHabitDone;
    _onSkipHabitToday = onSkipHabitToday;
    _onSnoozeHabit = onSnoozeHabit;
    _onPendingNativeActions = onPendingNativeActions;
    if (!_isSupportedMobilePlatform) {
      return const Result<void>.ok(null);
    }

    try {
      _ensureTimeZonesInitialized();
      await _refreshLocalTimezone();

      final InitializationSettings settings =
          buildHabitReminderInitializationSettings();
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            handleBackgroundNotificationResponse,
      );

      if (_isAndroid) {
        // Purge any pre-upgrade repeating triggers created by the legacy
        // flutter_local_notifications scheduler without clearing live native
        // notifications on ordinary cold starts.
        if ((await _plugin.pendingNotificationRequests()).isNotEmpty) {
          await _plugin.cancelAll();
        }
        final AndroidReminderInitResult initResult = await _androidBridge
            .initialize(
              onNotificationTap: _dispatchNotificationTap,
              onEndOfDayReminderTap: _dispatchEndOfDayReminderTap,
              onPendingNativeActions: _dispatchPendingNativeActions,
            );
        _initialized = true;
        final String? coldStartTap = initResult.initialTapHabitId;
        if (coldStartTap != null) {
          _dispatchNotificationTap(coldStartTap);
        }
        if (initResult.initialTapEndOfDay) {
          _dispatchEndOfDayReminderTap();
        }
        return const Result<void>.ok(null);
      }

      _initialized = true;

      final NotificationAppLaunchDetails? launchDetails = await _plugin
          .getNotificationAppLaunchDetails();
      final NotificationResponse? launchResponse =
          launchDetails?.notificationResponse;
      if ((launchDetails?.didNotificationLaunchApp ?? false) &&
          launchResponse != null) {
        _handleNotificationResponse(launchResponse);
      }

      return const Result<void>.ok(null);
    } on Object {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.notificationScheduleFailed),
      );
    }
  }

  @override
  Future<NotificationPermissionStatus> getPermissionStatus() async {
    if (!_isSupportedMobilePlatform) {
      return NotificationPermissionStatus.unsupported;
    }
    if (_permissionStatusProvider != null) {
      return _permissionStatusProvider();
    }

    try {
      if (_isAndroid) {
        final AndroidFlutterLocalNotificationsPlugin? androidPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final bool? enabled = await androidPlugin?.areNotificationsEnabled();
        if (enabled == null) {
          return NotificationPermissionStatus.notDetermined;
        }
        return enabled
            ? NotificationPermissionStatus.granted
            : NotificationPermissionStatus.denied;
      }

      if (_isIos) {
        final IOSFlutterLocalNotificationsPlugin? iosPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final NotificationsEnabledOptions? options = await iosPlugin
            ?.checkPermissions();
        if (options == null) {
          return NotificationPermissionStatus.notDetermined;
        }
        return options.isEnabled
            ? NotificationPermissionStatus.granted
            : NotificationPermissionStatus.denied;
      }
    } on Object {
      return NotificationPermissionStatus.notDetermined;
    }

    return NotificationPermissionStatus.unsupported;
  }

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    if (!_isSupportedMobilePlatform) {
      return NotificationPermissionStatus.unsupported;
    }
    if (_requestPermissionProvider != null) {
      return _requestPermissionProvider();
    }

    try {
      if (_isAndroid) {
        final AndroidFlutterLocalNotificationsPlugin? androidPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final bool? granted = await androidPlugin
            ?.requestNotificationsPermission();
        if (granted == null) {
          return await getPermissionStatus();
        }
        return granted
            ? NotificationPermissionStatus.granted
            : NotificationPermissionStatus.denied;
      }

      if (_isIos) {
        final IOSFlutterLocalNotificationsPlugin? iosPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final bool? granted = await iosPlugin?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        if (granted == null) {
          return await getPermissionStatus();
        }
        return granted
            ? NotificationPermissionStatus.granted
            : NotificationPermissionStatus.denied;
      }
    } on Object {
      return NotificationPermissionStatus.denied;
    }

    return NotificationPermissionStatus.unsupported;
  }

  @override
  Future<ExactAlarmPermissionStatus> getExactAlarmPermissionStatus() async {
    if (!_isAndroid) {
      return ExactAlarmPermissionStatus.notApplicable;
    }
    try {
      final bool granted = await _androidBridge.getExactAlarmPermissionStatus();
      return granted
          ? ExactAlarmPermissionStatus.granted
          : ExactAlarmPermissionStatus.denied;
    } on Object {
      return ExactAlarmPermissionStatus.denied;
    }
  }

  @override
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() async {
    if (!_isAndroid) {
      return ExactAlarmPermissionStatus.notApplicable;
    }
    try {
      final bool granted = await _androidBridge.requestExactAlarmPermission();
      return granted
          ? ExactAlarmPermissionStatus.granted
          : ExactAlarmPermissionStatus.denied;
    } on Object {
      return ExactAlarmPermissionStatus.denied;
    }
  }

  @override
  Future<NotificationSyncOutcome> syncHabit(
    Habit habit, {
    bool isResolvedToday = false,
    bool rearmIfPastToday = false,
  }) async {
    if (!_isSupportedMobilePlatform) {
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.unsupported,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: habit.reminder != null && !habit.isArchived
            ? AppException.fromCode(
                DomainErrorCode.notificationUnsupportedPlatform,
              )
            : null,
      );
    }

    if (_isAndroid) {
      return _syncHabitAndroid(
        habit,
        isResolvedToday: isResolvedToday,
        rearmIfPastToday: rearmIfPastToday,
      );
    }
    return _syncHabitIos(
      habit,
      isResolvedToday: isResolvedToday,
      rearmIfPastToday: rearmIfPastToday,
    );
  }

  @override
  Future<Result<void>> cancelHabit(String habitId) async {
    if (!_isSupportedMobilePlatform) {
      return const Result<void>.ok(null);
    }
    if (_isAndroid) {
      try {
        await _androidBridge.cancelHabit(habitId);
        return const Result<void>.ok(null);
      } on Object {
        return Result<void>.error(
          AppException.fromCode(DomainErrorCode.notificationScheduleFailed),
        );
      }
    }

    try {
      await _cancelIosHabitRequests(habitId);
      final DateTime now = _clock();
      await _iosSnoozeStore.remove(
        habitId: habitId,
        today: LocalDate.fromDateTime(now.toLocal()),
        nowEpochMs: now.millisecondsSinceEpoch,
      );
      return const Result<void>.ok(null);
    } on Object {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.notificationScheduleFailed),
      );
    }
  }

  @override
  Future<NotificationSyncOutcome> syncEndOfDayReminder(
    HabitReminder? reminder, {
    List<Habit> activeHabits = const <Habit>[],
    Set<String> resolvedTodayHabitIds = const <String>{},
  }) async {
    if (!_isSupportedMobilePlatform) {
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.unsupported,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: reminder != null
            ? AppException.fromCode(
                DomainErrorCode.notificationUnsupportedPlatform,
              )
            : null,
      );
    }

    if (_isAndroid) {
      return _syncEndOfDayAndroid(
        reminder,
        activeHabits: activeHabits,
        resolvedTodayHabitIds: resolvedTodayHabitIds,
      );
    }
    return _syncEndOfDayIos(
      reminder,
      activeHabits: activeHabits,
      resolvedTodayHabitIds: resolvedTodayHabitIds,
    );
  }

  @override
  Future<NotificationSyncOutcome> reconcileAll(
    List<Habit> habits, {
    Set<String> resolvedTodayHabitIds = const <String>{},
    HabitReminder? endOfDayReminder,
  }) async {
    if (!_isSupportedMobilePlatform) {
      final bool hasAnyReminder =
          endOfDayReminder != null ||
          habits.any((Habit h) => !h.isArchived && h.reminder != null);
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.unsupported,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: hasAnyReminder
            ? AppException.fromCode(
                DomainErrorCode.notificationUnsupportedPlatform,
              )
            : null,
      );
    }

    if (_isAndroid) {
      return _reconcileAllAndroid(
        habits,
        resolvedTodayHabitIds: resolvedTodayHabitIds,
        endOfDayReminder: endOfDayReminder,
      );
    }
    return _reconcileAllIos(
      habits,
      resolvedTodayHabitIds: resolvedTodayHabitIds,
      endOfDayReminder: endOfDayReminder,
    );
  }

  @override
  Future<Result<void>> snoozeHabit(Habit habit) async {
    if (!_isIos || habit.isArchived || habit.reminder == null) {
      return const Result<void>.ok(null);
    }

    try {
      await _ensureIosReady();
      final tz.Location location = tz.local;
      final tz.TZDateTime now = tz.TZDateTime.from(_clock(), location);
      final int nowEpochMs = now.millisecondsSinceEpoch;
      final LocalDate today = LocalDate(
        year: now.year,
        month: now.month,
        day: now.day,
      );
      final ReminderHabitRule rule = ReminderHabitRule.fromHabit(habit);
      final SnoozeActionEvaluation eval =
          ReminderScheduleEngine.evaluateSnoozeAction(
            rule: rule,
            nowEpochMs: nowEpochMs,
            wallClockEpochMs:
                ({
                  required LocalDate date,
                  required int hour,
                  required int minute,
                }) => tz.TZDateTime(
                  location,
                  date.year,
                  date.month,
                  date.day,
                  hour,
                  minute,
                ).millisecondsSinceEpoch,
            localDateOf: (int ms) => _tzLocalDateOf(location, ms),
          );

      if (eval.nextSnoozedDateIso != null &&
          eval.nextSnoozedUntilEpochMs != null) {
        await _iosSnoozeStore.put(
          habitId: habit.id,
          entry: IosHabitSnoozeEntry(
            dateIso: eval.nextSnoozedDateIso!,
            snoozedUntilEpochMs: eval.nextSnoozedUntilEpochMs!,
          ),
          today: today,
          nowEpochMs: nowEpochMs,
        );
      } else {
        await _iosSnoozeStore.remove(
          habitId: habit.id,
          today: today,
          nowEpochMs: nowEpochMs,
        );
      }

      await _cancelIosHabitRequests(habit.id);
      final List<PendingNotificationRequest> remainingPending = await _plugin
          .pendingNotificationRequests();
      final int availableSlots =
          (kIosMaxPendingNotifications - remainingPending.length).clamp(
            0,
            kIosMaxPendingNotifications,
          );
      if (availableSlots == 0) {
        return const Result<void>.ok(null);
      }

      final ReminderHabitRule snoozedRule = ReminderHabitRule.fromHabit(
        habit,
        baseTriggeredDateIso: eval.nextBaseTriggeredDateIso,
        snoozedDateIso: eval.nextSnoozedDateIso,
        snoozedUntilEpochMs: eval.nextSnoozedUntilEpochMs,
      );
      final List<IosScheduledTrigger> triggers =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: <ReminderHabitRule>[snoozedRule],
            nowEpochMs: nowEpochMs,
            maxSlots: availableSlots,
            wallClockEpochMs:
                ({
                  required LocalDate date,
                  required int hour,
                  required int minute,
                }) => tz.TZDateTime(
                  location,
                  date.year,
                  date.month,
                  date.day,
                  hour,
                  minute,
                ).millisecondsSinceEpoch,
            localDateOf: (int ms) => _tzLocalDateOf(location, ms),
          );
      await _scheduleIosTriggers(triggers, location: location);
      return const Result<void>.ok(null);
    } on Object {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.notificationScheduleFailed),
      );
    }
  }

  @override
  Future<List<PendingNativeReminderAction>> getPendingNativeActions() async {
    if (!_isAndroid) {
      return const <PendingNativeReminderAction>[];
    }
    try {
      return await _androidBridge.getPendingActions();
    } on Object {
      return const <PendingNativeReminderAction>[];
    }
  }

  @override
  Future<Result<void>> acknowledgePendingNativeActions(
    List<String> actionIds,
  ) async {
    if (!_isAndroid || actionIds.isEmpty) {
      return const Result<void>.ok(null);
    }
    try {
      await _androidBridge.acknowledgePendingActions(actionIds);
      return const Result<void>.ok(null);
    } on Object {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
  }

  @override
  Future<String?> currentTimezoneIdentifier() async {
    if (!_isSupportedMobilePlatform) {
      return null;
    }
    if (_timezoneProvider != null) {
      return _timezoneProvider();
    }
    try {
      final TimezoneInfo timezoneInfo =
          await FlutterTimezone.getLocalTimezone();
      final String identifier = timezoneInfo.identifier.trim();
      return identifier.isEmpty ? null : identifier;
    } on Object {
      return null;
    }
  }

  /// Exposes platform notification response routing for unit tests.
  @visibleForTesting
  void handleNotificationResponse(NotificationResponse response) {
    _handleNotificationResponse(response);
  }

  Future<NotificationSyncOutcome> _syncHabitAndroid(
    Habit habit, {
    required bool isResolvedToday,
    required bool rearmIfPastToday,
  }) async {
    final HabitReminder? reminder = habit.reminder;
    if (habit.isArchived || reminder == null) {
      try {
        await _androidBridge.cancelHabit(habit.id);
      } on Object {
        // Best-effort cancellation on inactive habit.
      }
      final NotificationPermissionStatus status = await getPermissionStatus();
      final ExactAlarmPermissionStatus exactStatus =
          await getExactAlarmPermissionStatus();
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactStatus,
      );
    }

    final NotificationPermissionStatus status = await getPermissionStatus();
    final bool notificationsAllowed =
        status == NotificationPermissionStatus.granted;
    final DateTime now = _clock();
    final String todayIso = LocalDate.fromDateTime(now.toLocal()).toIsoDate();

    try {
      if (!_initialized) {
        await initialize(
          onNotificationTap: _onNotificationTap,
          onEndOfDayReminderTap: _onEndOfDayReminderTap,
          onMarkHabitDone: _onMarkHabitDone,
          onSkipHabitToday: _onSkipHabitToday,
          onSnoozeHabit: _onSnoozeHabit,
          onPendingNativeActions: _onPendingNativeActions,
        );
      }
      final AndroidReminderSyncResult res = await _androidBridge.syncHabit(
        habitPayload: _toAndroidHabitPayload(
          habit,
          resolvedDateIso: isResolvedToday ? todayIso : null,
        ),
        notificationsAllowed: notificationsAllowed,
        rearmIfPastToday: rearmIfPastToday,
        nowEpochMs: now.millisecondsSinceEpoch,
      );
      final ExactAlarmPermissionStatus exactStatus = res.exactAlarmGranted
          ? ExactAlarmPermissionStatus.granted
          : ExactAlarmPermissionStatus.denied;
      if (!notificationsAllowed) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: exactStatus,
          warning: AppException.fromCode(
            DomainErrorCode.notificationPermissionDenied,
          ),
        );
      }
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.granted,
        scheduledTriggerCount: res.scheduledCount,
        exactAlarmStatus: exactStatus,
      );
    } on Object {
      final ExactAlarmPermissionStatus exactStatus =
          await getExactAlarmPermissionStatus();
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }
  }

  Future<NotificationSyncOutcome> _syncEndOfDayAndroid(
    HabitReminder? reminder, {
    required List<Habit> activeHabits,
    required Set<String> resolvedTodayHabitIds,
  }) async {
    final NotificationPermissionStatus status = await getPermissionStatus();
    final bool notificationsAllowed =
        status == NotificationPermissionStatus.granted;
    final DateTime now = _clock();
    final String todayIso = LocalDate.fromDateTime(now.toLocal()).toIsoDate();

    try {
      if (!_initialized) {
        await initialize(
          onNotificationTap: _onNotificationTap,
          onEndOfDayReminderTap: _onEndOfDayReminderTap,
          onMarkHabitDone: _onMarkHabitDone,
          onSkipHabitToday: _onSkipHabitToday,
          onSnoozeHabit: _onSnoozeHabit,
          onPendingNativeActions: _onPendingNativeActions,
        );
      }
      final AndroidReminderSyncResult res = await _androidBridge
          .syncEndOfDayReminder(
            endOfDayPayload: reminder != null
                ? _toAndroidEndOfDayPayload(reminder)
                : null,
            eodHabitPayloads: _toAndroidEodHabitPayloads(
              activeHabits,
              resolvedTodayHabitIds: resolvedTodayHabitIds,
              todayIso: todayIso,
            ),
            notificationsAllowed: notificationsAllowed,
            nowEpochMs: now.millisecondsSinceEpoch,
          );
      final ExactAlarmPermissionStatus exactStatus = res.exactAlarmGranted
          ? ExactAlarmPermissionStatus.granted
          : ExactAlarmPermissionStatus.denied;
      if (reminder == null) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: exactStatus,
        );
      }
      if (!notificationsAllowed) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: exactStatus,
          warning: AppException.fromCode(
            DomainErrorCode.notificationPermissionDenied,
          ),
        );
      }
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.granted,
        scheduledTriggerCount: res.scheduledCount,
        exactAlarmStatus: exactStatus,
      );
    } on Object {
      final ExactAlarmPermissionStatus exactStatus =
          await getExactAlarmPermissionStatus();
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }
  }

  Future<NotificationSyncOutcome> _reconcileAllAndroid(
    List<Habit> habits, {
    required Set<String> resolvedTodayHabitIds,
    HabitReminder? endOfDayReminder,
  }) async {
    final List<Habit> reminderHabits = <Habit>[
      for (final Habit h in habits)
        if (!h.isArchived && h.reminder != null) h,
    ];
    final NotificationPermissionStatus status = await getPermissionStatus();
    final bool notificationsAllowed =
        status == NotificationPermissionStatus.granted;
    final DateTime now = _clock();
    final String todayIso = LocalDate.fromDateTime(now.toLocal()).toIsoDate();

    try {
      if (!_initialized) {
        await initialize(
          onNotificationTap: _onNotificationTap,
          onEndOfDayReminderTap: _onEndOfDayReminderTap,
          onMarkHabitDone: _onMarkHabitDone,
          onSkipHabitToday: _onSkipHabitToday,
          onSnoozeHabit: _onSnoozeHabit,
          onPendingNativeActions: _onPendingNativeActions,
        );
      }
      final List<Map<String, Object?>> payloads = <Map<String, Object?>>[
        for (final Habit habit in reminderHabits)
          _toAndroidHabitPayload(
            habit,
            resolvedDateIso: resolvedTodayHabitIds.contains(habit.id)
                ? todayIso
                : null,
          ),
      ];
      final AndroidReminderSyncResult res = await _androidBridge.reconcileAll(
        habitPayloads: payloads,
        endOfDayPayload: endOfDayReminder != null
            ? _toAndroidEndOfDayPayload(endOfDayReminder)
            : null,
        eodHabitPayloads: _toAndroidEodHabitPayloads(
          habits,
          resolvedTodayHabitIds: resolvedTodayHabitIds,
          todayIso: todayIso,
        ),
        notificationsAllowed: notificationsAllowed,
        nowEpochMs: now.millisecondsSinceEpoch,
      );
      final ExactAlarmPermissionStatus exactStatus = res.exactAlarmGranted
          ? ExactAlarmPermissionStatus.granted
          : ExactAlarmPermissionStatus.denied;

      if (reminderHabits.isEmpty && endOfDayReminder == null) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: exactStatus,
        );
      }
      if (!notificationsAllowed) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: exactStatus,
          warning: AppException.fromCode(
            DomainErrorCode.notificationPermissionDenied,
          ),
        );
      }
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.granted,
        scheduledTriggerCount: res.scheduledCount,
        exactAlarmStatus: exactStatus,
      );
    } on Object {
      final ExactAlarmPermissionStatus exactStatus =
          await getExactAlarmPermissionStatus();
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: exactStatus,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }
  }

  Future<NotificationSyncOutcome> _syncHabitIos(
    Habit habit, {
    required bool isResolvedToday,
    required bool rearmIfPastToday,
  }) async {
    final DateTime nowDate = _clock();
    final LocalDate todayLocal = LocalDate.fromDateTime(nowDate.toLocal());

    await _cancelIosHabitRequests(habit.id);
    if (isResolvedToday || habit.isArchived || habit.reminder == null) {
      await _iosSnoozeStore.remove(
        habitId: habit.id,
        today: todayLocal,
        nowEpochMs: nowDate.millisecondsSinceEpoch,
      );
    }

    final HabitReminder? reminder = habit.reminder;
    if (habit.isArchived || reminder == null) {
      final NotificationPermissionStatus status = await getPermissionStatus();
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
      );
    }

    final NotificationPermissionStatus status = await getPermissionStatus();
    if (status != NotificationPermissionStatus.granted) {
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: AppException.fromCode(
          DomainErrorCode.notificationPermissionDenied,
        ),
      );
    }

    try {
      await _ensureIosReady();
      final tz.Location location = tz.local;
      final tz.TZDateTime now = tz.TZDateTime.from(nowDate, location);
      final int nowEpochMs = now.millisecondsSinceEpoch;
      final LocalDate today = LocalDate(
        year: now.year,
        month: now.month,
        day: now.day,
      );
      final String todayIso = today.toIsoDate();

      final Map<String, IosHabitSnoozeEntry> snoozes = await _iosSnoozeStore
          .readActive(today: today, nowEpochMs: nowEpochMs);
      final IosHabitSnoozeEntry? snooze = isResolvedToday
          ? null
          : snoozes[habit.id];

      final List<PendingNotificationRequest> existing = await _plugin
          .pendingNotificationRequests();
      final int availableSlots = (kIosMaxPendingNotifications - existing.length)
          .clamp(0, kIosMaxPendingNotifications);

      final ReminderHabitRule rule = ReminderHabitRule.fromHabit(
        habit,
        resolvedDateIso: isResolvedToday ? todayIso : null,
        snoozedDateIso: snooze?.dateIso,
        snoozedUntilEpochMs: snooze?.snoozedUntilEpochMs,
        rearmIfPastToday: rearmIfPastToday,
      );
      final List<IosScheduledTrigger> plan =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: <ReminderHabitRule>[rule],
            nowEpochMs: nowEpochMs,
            maxSlots: availableSlots,
            wallClockEpochMs:
                ({
                  required LocalDate date,
                  required int hour,
                  required int minute,
                }) => tz.TZDateTime(
                  location,
                  date.year,
                  date.month,
                  date.day,
                  hour,
                  minute,
                ).millisecondsSinceEpoch,
            localDateOf: (int ms) => _tzLocalDateOf(location, ms),
          );
      await _scheduleIosTriggers(plan, location: location);
      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.granted,
        scheduledTriggerCount: plan.length,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
      );
    } on Object {
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }
  }

  Future<NotificationSyncOutcome> _syncEndOfDayIos(
    HabitReminder? reminder, {
    required List<Habit> activeHabits,
    required Set<String> resolvedTodayHabitIds,
  }) async {
    try {
      await _plugin.cancel(id: kEndOfDayNotificationId);
      final NotificationPermissionStatus status = await getPermissionStatus();
      if (reminder == null) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        );
      }
      if (status != NotificationPermissionStatus.granted) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
          warning: AppException.fromCode(
            DomainErrorCode.notificationPermissionDenied,
          ),
        );
      }

      await _ensureIosReady();
      final tz.Location location = tz.local;
      final tz.TZDateTime now = tz.TZDateTime.from(_clock(), location);
      final ({int triggerAtEpochMs, bool repeatsDaily})? trigger =
          ReminderScheduleEngine.computeIosEndOfDayTrigger(
            hour: reminder.hour,
            minute: reminder.minute,
            nowEpochMs: now.millisecondsSinceEpoch,
            activeHabits: activeHabits,
            resolvedTodayHabitIds: resolvedTodayHabitIds,
            wallClockEpochMs: _tzWallClockBuilder(location),
            localDateOf: (int ms) => _tzLocalDateOf(location, ms),
          );
      if (trigger == null) {
        return const NotificationSyncOutcome(
          permissionStatus: NotificationPermissionStatus.granted,
          scheduledTriggerCount: 0,
          exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        );
      }

      final List<PendingNotificationRequest> existing = await _plugin
          .pendingNotificationRequests();
      if (existing.length >= kIosMaxPendingNotifications) {
        return const NotificationSyncOutcome(
          permissionStatus: NotificationPermissionStatus.granted,
          scheduledTriggerCount: 0,
          exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        );
      }

      await _scheduleIosEndOfDayTrigger(trigger: trigger, location: location);
      return const NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.granted,
        scheduledTriggerCount: 1,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
      );
    } on Object {
      final NotificationPermissionStatus status = await getPermissionStatus();
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }
  }

  Future<NotificationSyncOutcome> _reconcileAllIos(
    List<Habit> habits, {
    required Set<String> resolvedTodayHabitIds,
    HabitReminder? endOfDayReminder,
  }) async {
    final List<Habit> reminderHabits = <Habit>[
      for (final Habit h in habits)
        if (!h.isArchived && h.reminder != null) h,
    ]..sort((Habit a, Habit b) => a.sortOrder.compareTo(b.sortOrder));

    try {
      await _ensureIosReady();
      await _plugin.cancelAll();

      final DateTime nowDate = _clock();
      final tz.Location location = tz.local;
      final tz.TZDateTime now = tz.TZDateTime.from(nowDate, location);
      final int nowEpochMs = now.millisecondsSinceEpoch;
      final LocalDate today = LocalDate(
        year: now.year,
        month: now.month,
        day: now.day,
      );
      final String todayIso = today.toIsoDate();

      final Set<String> activeReminderIds = <String>{
        for (final Habit h in reminderHabits)
          if (!resolvedTodayHabitIds.contains(h.id)) h.id,
      };
      final Map<String, IosHabitSnoozeEntry> snoozes = await _iosSnoozeStore
          .readActive(today: today, nowEpochMs: nowEpochMs);
      await _iosSnoozeStore.pruneTo(
        entries: snoozes,
        allowedHabitIds: activeReminderIds,
      );

      if (reminderHabits.isEmpty && endOfDayReminder == null) {
        final NotificationPermissionStatus status = await getPermissionStatus();
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        );
      }

      final NotificationPermissionStatus status = await getPermissionStatus();
      if (status != NotificationPermissionStatus.granted) {
        return NotificationSyncOutcome(
          permissionStatus: status,
          scheduledTriggerCount: 0,
          exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
          warning: AppException.fromCode(
            DomainErrorCode.notificationPermissionDenied,
          ),
        );
      }

      final ({int triggerAtEpochMs, bool repeatsDaily})? eodTrigger =
          endOfDayReminder != null
          ? ReminderScheduleEngine.computeIosEndOfDayTrigger(
              hour: endOfDayReminder.hour,
              minute: endOfDayReminder.minute,
              nowEpochMs: nowEpochMs,
              activeHabits: habits,
              resolvedTodayHabitIds: resolvedTodayHabitIds,
              wallClockEpochMs: _tzWallClockBuilder(location),
              localDateOf: (int ms) => _tzLocalDateOf(location, ms),
            )
          : null;
      final int reservedEndOfDaySlots = eodTrigger != null ? 1 : 0;
      final int habitMaxSlots =
          (kIosMaxPendingNotifications - reservedEndOfDaySlots).clamp(
            0,
            kIosMaxPendingNotifications,
          );
      final List<ReminderHabitRule> rules = <ReminderHabitRule>[
        for (final Habit habit in reminderHabits)
          ReminderHabitRule.fromHabit(
            habit,
            resolvedDateIso: resolvedTodayHabitIds.contains(habit.id)
                ? todayIso
                : null,
            snoozedDateIso: resolvedTodayHabitIds.contains(habit.id)
                ? null
                : snoozes[habit.id]?.dateIso,
            snoozedUntilEpochMs: resolvedTodayHabitIds.contains(habit.id)
                ? null
                : snoozes[habit.id]?.snoozedUntilEpochMs,
          ),
      ];
      final List<IosScheduledTrigger> plan =
          ReminderScheduleEngine.computeIosNotificationPlan(
            rules: rules,
            nowEpochMs: nowEpochMs,
            maxSlots: habitMaxSlots,
            wallClockEpochMs: _tzWallClockBuilder(location),
            localDateOf: (int ms) => _tzLocalDateOf(location, ms),
          );
      await _scheduleIosTriggers(plan, location: location);

      int scheduledCount = plan.length;
      if (eodTrigger != null && scheduledCount < kIosMaxPendingNotifications) {
        await _scheduleIosEndOfDayTrigger(
          trigger: eodTrigger,
          location: location,
        );
        scheduledCount += 1;
      }

      return NotificationSyncOutcome(
        permissionStatus: NotificationPermissionStatus.granted,
        scheduledTriggerCount: scheduledCount,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
      );
    } on Object {
      final NotificationPermissionStatus status = await getPermissionStatus();
      return NotificationSyncOutcome(
        permissionStatus: status,
        scheduledTriggerCount: 0,
        exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
        warning: AppException.fromCode(
          DomainErrorCode.notificationScheduleFailed,
        ),
      );
    }
  }

  Future<void> _ensureIosReady() async {
    if (!_initialized) {
      await initialize(
        onNotificationTap: _onNotificationTap,
        onEndOfDayReminderTap: _onEndOfDayReminderTap,
        onMarkHabitDone: _onMarkHabitDone,
        onSkipHabitToday: _onSkipHabitToday,
        onSnoozeHabit: _onSnoozeHabit,
        onPendingNativeActions: _onPendingNativeActions,
      );
    }
    await _refreshLocalTimezone();
  }

  Future<void> _cancelIosHabitRequests(String habitId) async {
    final Set<int> idsToCancel = <int>{
      for (int slot = 0; slot <= 7; slot++)
        notificationIdForHabitSlot(habitId, slot),
    };
    final Set<int> habitNudgeIds = <int>{
      for (int index = 0; index < kIosMaxPendingNotifications; index++)
        iosNudgeNotificationIdForHabit(habitId, index),
    };
    try {
      final List<PendingNotificationRequest> pending = await _plugin
          .pendingNotificationRequests();
      for (final PendingNotificationRequest req in pending) {
        if (req.payload == habitId) {
          idsToCancel.add(req.id);
        }
      }
    } on Object {
      // Fall back to cancelling deterministic base slots 0..7.
    }
    try {
      final List<ActiveNotification> active = await _plugin
          .getActiveNotifications();
      for (final ActiveNotification notification in active) {
        final int? id = notification.id;
        if (id == null) {
          continue;
        }
        if (notification.payload == habitId || habitNudgeIds.contains(id)) {
          idsToCancel.add(id);
        }
      }
    } on Object {
      // Some platforms do not implement active notification lookup; ignore.
    }
    for (final int id in idsToCancel) {
      await _plugin.cancel(id: id);
    }
  }

  Future<void> _scheduleIosTriggers(
    List<IosScheduledTrigger> triggers, {
    required tz.Location location,
  }) async {
    final NotificationDetails details = buildHabitReminderNotificationDetails();
    for (final IosScheduledTrigger trigger in triggers) {
      final tz.TZDateTime scheduledDate =
          tz.TZDateTime.fromMillisecondsSinceEpoch(
            location,
            trigger.triggerAtEpochMs,
          );
      await _plugin.zonedSchedule(
        id: trigger.notificationId,
        title: trigger.title,
        body: trigger.body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: trigger.repeatsDaily
            ? DateTimeComponents.time
            : null,
        payload: trigger.habitId,
      );
    }
  }

  Future<void> _scheduleIosEndOfDayTrigger({
    required ({int triggerAtEpochMs, bool repeatsDaily}) trigger,
    required tz.Location location,
  }) async {
    final tz.TZDateTime scheduledDate =
        tz.TZDateTime.fromMillisecondsSinceEpoch(
          location,
          trigger.triggerAtEpochMs,
        );
    await _plugin.zonedSchedule(
      id: kEndOfDayNotificationId,
      title: kEndOfDayReminderTitle,
      body: kEndOfDayReminderBody,
      scheduledDate: scheduledDate,
      notificationDetails: buildEndOfDayNotificationDetails(),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: trigger.repeatsDaily
          ? DateTimeComponents.time
          : null,
      payload: kEndOfDayReminderPayload,
    );
  }

  Map<String, Object?> _toAndroidHabitPayload(
    Habit habit, {
    required String? resolvedDateIso,
  }) {
    final HabitReminder reminder = habit.reminder!;
    return <String, Object?>{
      'id': habit.id,
      'title': habit.title,
      'note': habit.note,
      'hour': reminder.hour,
      'minute': reminder.minute,
      'weekdays': habit.schedule.frequency == HabitFrequency.daily
          ? const <int>[]
          : habit.schedule.sortedWeekdays,
      'resolvedDateIso': resolvedDateIso,
    };
  }

  List<Map<String, Object?>> _toAndroidEodHabitPayloads(
    List<Habit> habits, {
    required Set<String> resolvedTodayHabitIds,
    required String todayIso,
  }) {
    return <Map<String, Object?>>[
      for (final Habit habit in habits)
        if (!habit.isArchived)
          <String, Object?>{
            'id': habit.id,
            'weekdays': habit.schedule.frequency == HabitFrequency.daily
                ? const <int>[]
                : habit.schedule.sortedWeekdays,
            'resolvedDateIso': resolvedTodayHabitIds.contains(habit.id)
                ? todayIso
                : null,
          },
    ];
  }

  Map<String, Object?> _toAndroidEndOfDayPayload(HabitReminder reminder) {
    return <String, Object?>{
      'hour': reminder.hour,
      'minute': reminder.minute,
      'title': kEndOfDayReminderTitle,
      'body': kEndOfDayReminderBody,
    };
  }

  LocalWallClockEpochMsBuilder _tzWallClockBuilder(tz.Location location) {
    return ({
      required LocalDate date,
      required int hour,
      required int minute,
    }) => tz.TZDateTime(
      location,
      date.year,
      date.month,
      date.day,
      hour,
      minute,
    ).millisecondsSinceEpoch;
  }

  LocalDate _tzLocalDateOf(tz.Location location, int epochMs) {
    final tz.TZDateTime dt = tz.TZDateTime.fromMillisecondsSinceEpoch(
      location,
      epochMs,
    );
    return LocalDate(year: dt.year, month: dt.month, day: dt.day);
  }

  void _ensureTimeZonesInitialized() {
    if (_timeZonesInitialized) {
      return;
    }
    tz_data.initializeTimeZones();
    _timeZonesInitialized = true;
  }

  Future<void> _refreshLocalTimezone() async {
    _ensureTimeZonesInitialized();
    final String? identifier = await currentTimezoneIdentifier();
    if (identifier == null) {
      tz.setLocalLocation(tz.UTC);
      return;
    }
    try {
      tz.setLocalLocation(tz.getLocation(identifier));
    } on Object {
      // Fall back to UTC if the OS returns an unrecognized timezone alias.
      tz.setLocalLocation(tz.UTC);
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    final String? payload = response.payload;
    if (payload == null) {
      return;
    }
    if (payload == kEndOfDayReminderPayload) {
      if (response.notificationResponseType ==
          NotificationResponseType.selectedNotification) {
        _dispatchEndOfDayReminderTap();
      }
      return;
    }
    if (!HabitValidator.isValidHabitId(payload)) {
      return;
    }
    if (response.notificationResponseType ==
        NotificationResponseType.selectedNotificationAction) {
      if (response.actionId == kNotificationActionMarkDone) {
        _dispatchMarkHabitDone(payload);
      } else if (response.actionId == kNotificationActionSkipToday) {
        _dispatchSkipHabitToday(payload);
      } else if (response.actionId == kNotificationActionSnooze) {
        _dispatchSnoozeHabit(payload);
      }
      return;
    }
    if (response.notificationResponseType ==
        NotificationResponseType.selectedNotification) {
      _dispatchNotificationTap(payload);
    }
  }

  void _dispatchNotificationTap(String payload) {
    if (!HabitValidator.isValidHabitId(payload)) {
      return;
    }
    try {
      _onNotificationTap?.call(payload);
    } on Object {
      // Isolate notification tap handler failures from platform callback frames.
    }
  }

  void _dispatchEndOfDayReminderTap() {
    try {
      _onEndOfDayReminderTap?.call();
    } on Object {
      // Isolate end-of-day tap handler failures from platform callback frames.
    }
  }

  void _dispatchMarkHabitDone(String payload) {
    if (!HabitValidator.isValidHabitId(payload)) {
      return;
    }
    try {
      _onMarkHabitDone?.call(payload);
    } on Object {
      // Isolate action callback failures from platform callback frames.
    }
  }

  void _dispatchSkipHabitToday(String payload) {
    if (!HabitValidator.isValidHabitId(payload)) {
      return;
    }
    try {
      _onSkipHabitToday?.call(payload);
    } on Object {
      // Isolate action callback failures from platform callback frames.
    }
  }

  void _dispatchSnoozeHabit(String payload) {
    if (!HabitValidator.isValidHabitId(payload)) {
      return;
    }
    try {
      _onSnoozeHabit?.call(payload);
    } on Object {
      // Isolate snooze callback failures from platform callback frames.
    }
  }

  void _dispatchPendingNativeActions() {
    try {
      _onPendingNativeActions?.call();
    } on Object {
      // Isolate native pending-action callback failures from channel frames.
    }
  }
}
