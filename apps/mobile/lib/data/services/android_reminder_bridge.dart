import 'package:flutter/services.dart';

import '../../domain/logic/habit_validator.dart';
import '../../domain/models/local_date.dart';
import 'reminder_notification_service.dart';

/// Platform `MethodChannel` name connecting Dart to Android's native
/// self-chaining `AlarmManager` reminder engine.
const String kAndroidReminderChannelName =
    'dev.redbrogdon.dailyhabits/reminders';

/// Initialization response returned by [AndroidReminderBridge.initialize].
typedef AndroidReminderInitResult = ({
  String? initialTapHabitId,
  bool initialTapEndOfDay,
  bool exactAlarmGranted,
});

/// Sync / reconciliation response returned by [AndroidReminderBridge].
typedef AndroidReminderSyncResult = ({
  int scheduledCount,
  bool exactAlarmGranted,
});

/// Injectable bridge encapsulating all Android `MethodChannel` calls for the
/// native self-chaining reminder engine (ZERO `dart:io` imports).
abstract interface class AndroidReminderBridge {
  /// Initializes native channel v2 (deleting v1), attaches live callbacks, and
  /// returns any cold-start notification tap metadata plus exact-alarm status.
  Future<AndroidReminderInitResult> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function()? onPendingNativeActions,
  });

  /// Returns whether Android exact alarms are currently permitted.
  Future<bool> getExactAlarmPermissionStatus();

  /// Opens Android's `"Alarms & reminders"` settings screen on API 31+ when
  /// denied and returns the current observed exact-alarm permission state.
  Future<bool> requestExactAlarmPermission();

  /// Upserts a single active reminder habit in native storage and arms its
  /// single self-chaining alarm.
  Future<AndroidReminderSyncResult> syncHabit({
    required Map<String, Object?> habitPayload,
    required bool notificationsAllowed,
    required bool rearmIfPastToday,
    int? nowEpochMs,
  });

  /// Cancels any active notification and pending alarm for [habitId] and
  /// removes it from native storage.
  Future<void> cancelHabit(String habitId);

  /// Upserts or cancels the optional single daily end-of-day reminder in native
  /// storage (`null` cancels and removes it), storing [eodHabitPayloads] for
  /// native conditional evaluation.
  Future<AndroidReminderSyncResult> syncEndOfDayReminder({
    required Map<String, Object?>? endOfDayPayload,
    List<Map<String, Object?>> eodHabitPayloads =
        const <Map<String, Object?>>[],
    required bool notificationsAllowed,
    int? nowEpochMs,
  });

  /// Reconciles all active reminder habits and optional end-of-day reminder in
  /// native storage, pruning orphans and arming a single alarm per item.
  Future<AndroidReminderSyncResult> reconcileAll({
    required List<Map<String, Object?>> habitPayloads,
    Map<String, Object?>? endOfDayPayload,
    List<Map<String, Object?>> eodHabitPayloads =
        const <Map<String, Object?>>[],
    required bool notificationsAllowed,
    int? nowEpochMs,
  });

  /// Peeks durable native notification actions awaiting replay into
  /// `HabitRepository`.
  Future<List<PendingNativeReminderAction>> getPendingActions();

  /// Deletes acknowledged native notification actions by [actionIds].
  Future<void> acknowledgePendingActions(List<String> actionIds);
}

/// Production [AndroidReminderBridge] backed by Flutter's [MethodChannel].
final class MethodChannelAndroidReminderBridge
    implements AndroidReminderBridge {
  /// Creates a [MethodChannelAndroidReminderBridge].
  MethodChannelAndroidReminderBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kAndroidReminderChannelName);

  final MethodChannel _channel;
  void Function(String habitId)? _onNotificationTap;
  void Function()? _onEndOfDayReminderTap;
  void Function()? _onPendingNativeActions;

  @override
  Future<AndroidReminderInitResult> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function()? onPendingNativeActions,
  }) async {
    _onNotificationTap = onNotificationTap;
    _onEndOfDayReminderTap = onEndOfDayReminderTap;
    _onPendingNativeActions = onPendingNativeActions;
    _channel.setMethodCallHandler(_handleNativeCallback);

    final Object? raw = await _channel.invokeMethod<Object?>('initialize');
    if (raw is! Map<Object?, Object?>) {
      return (
        initialTapHabitId: null,
        initialTapEndOfDay: false,
        exactAlarmGranted: false,
      );
    }
    final Object? rawTapId = raw['initialTapHabitId'];
    final String? validatedTapId =
        rawTapId is String && HabitValidator.isValidHabitId(rawTapId)
        ? rawTapId
        : null;
    final bool initialTapEndOfDay = raw['initialTapEndOfDay'] == true;
    final bool exactGranted = raw['exactAlarmGranted'] == true;
    return (
      initialTapHabitId: validatedTapId,
      initialTapEndOfDay: initialTapEndOfDay,
      exactAlarmGranted: exactGranted,
    );
  }

  @override
  Future<bool> getExactAlarmPermissionStatus() async {
    final bool? granted = await _channel.invokeMethod<bool>(
      'getExactAlarmPermissionStatus',
    );
    return granted ?? false;
  }

  @override
  Future<bool> requestExactAlarmPermission() async {
    final bool? granted = await _channel.invokeMethod<bool>(
      'requestExactAlarmPermission',
    );
    return granted ?? false;
  }

  @override
  Future<AndroidReminderSyncResult> syncHabit({
    required Map<String, Object?> habitPayload,
    required bool notificationsAllowed,
    required bool rearmIfPastToday,
    int? nowEpochMs,
  }) async {
    final Object? raw = await _channel.invokeMethod<Object?>(
      'syncHabit',
      <String, Object?>{
        'habit': habitPayload,
        'notificationsAllowed': notificationsAllowed,
        'rearmIfPastToday': rearmIfPastToday,
        'nowEpochMs': ?nowEpochMs,
      },
    );
    return _parseSyncResult(raw);
  }

  @override
  Future<void> cancelHabit(String habitId) async {
    await _channel.invokeMethod<void>('cancelHabit', <String, Object?>{
      'habitId': habitId,
    });
  }

  @override
  Future<AndroidReminderSyncResult> syncEndOfDayReminder({
    required Map<String, Object?>? endOfDayPayload,
    List<Map<String, Object?>> eodHabitPayloads =
        const <Map<String, Object?>>[],
    required bool notificationsAllowed,
    int? nowEpochMs,
  }) async {
    final Object? raw = await _channel.invokeMethod<Object?>(
      'syncEndOfDayReminder',
      <String, Object?>{
        'endOfDayReminder': endOfDayPayload,
        'eodHabits': eodHabitPayloads,
        'notificationsAllowed': notificationsAllowed,
        'nowEpochMs': ?nowEpochMs,
      },
    );
    return _parseSyncResult(raw);
  }

  @override
  Future<AndroidReminderSyncResult> reconcileAll({
    required List<Map<String, Object?>> habitPayloads,
    Map<String, Object?>? endOfDayPayload,
    List<Map<String, Object?>> eodHabitPayloads =
        const <Map<String, Object?>>[],
    required bool notificationsAllowed,
    int? nowEpochMs,
  }) async {
    final Object? raw = await _channel.invokeMethod<Object?>(
      'reconcileAll',
      <String, Object?>{
        'habits': habitPayloads,
        'endOfDayReminder': endOfDayPayload,
        'eodHabits': eodHabitPayloads,
        'notificationsAllowed': notificationsAllowed,
        'nowEpochMs': ?nowEpochMs,
      },
    );
    return _parseSyncResult(raw);
  }

  @override
  Future<List<PendingNativeReminderAction>> getPendingActions() async {
    final Object? raw = await _channel.invokeMethod<Object?>(
      'getPendingActions',
    );
    if (raw is! List<Object?>) {
      return const <PendingNativeReminderAction>[];
    }
    final List<PendingNativeReminderAction> parsed =
        <PendingNativeReminderAction>[];
    for (final Object? entry in raw) {
      final PendingNativeReminderAction? action = _parsePendingAction(entry);
      if (action != null) {
        parsed.add(action);
      }
    }
    return List<PendingNativeReminderAction>.unmodifiable(parsed);
  }

  @override
  Future<void> acknowledgePendingActions(List<String> actionIds) async {
    if (actionIds.isEmpty) {
      return;
    }
    await _channel.invokeMethod<void>(
      'acknowledgePendingActions',
      <String, Object?>{'actionIds': actionIds},
    );
  }

  Future<void> _handleNativeCallback(MethodCall call) async {
    switch (call.method) {
      case 'onNotificationTap':
        final Object? args = call.arguments;
        if (args is Map<Object?, Object?>) {
          final Object? rawHabitId = args['habitId'];
          if (rawHabitId is String &&
              HabitValidator.isValidHabitId(rawHabitId)) {
            try {
              _onNotificationTap?.call(rawHabitId);
            } on Object {
              // Isolate tap handler failures from platform channel frames.
            }
          }
        }
      case 'onEndOfDayReminderTap':
        try {
          _onEndOfDayReminderTap?.call();
        } on Object {
          // Isolate end-of-day tap handler failures from channel frames.
        }
      case 'onPendingNativeActions':
        try {
          _onPendingNativeActions?.call();
        } on Object {
          // Isolate pending-action callback failures from channel frames.
        }
    }
  }

  AndroidReminderSyncResult _parseSyncResult(Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      return (scheduledCount: 0, exactAlarmGranted: false);
    }
    final Object? rawCount = raw['scheduledCount'];
    final int count = rawCount is int && rawCount >= 0 ? rawCount : 0;
    final bool exactGranted = raw['exactAlarmGranted'] == true;
    return (scheduledCount: count, exactAlarmGranted: exactGranted);
  }

  PendingNativeReminderAction? _parsePendingAction(Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      return null;
    }
    final Object? rawId = raw['id'];
    final Object? rawHabitId = raw['habitId'];
    final Object? rawAction = raw['action'];
    final Object? rawDateIso = raw['dateIso'];
    final Object? rawRecordedAt = raw['recordedAtEpochMs'];

    if (rawId is! String || rawId.isEmpty || rawId.length > 64) {
      return null;
    }
    if (rawHabitId is! String || !HabitValidator.isValidHabitId(rawHabitId)) {
      return null;
    }
    if (rawAction is! String ||
        (rawAction != kNotificationActionMarkDone &&
            rawAction != kNotificationActionSkipToday)) {
      return null;
    }
    if (rawDateIso is! String) {
      return null;
    }
    final LocalDate? date = LocalDate.tryParse(rawDateIso);
    if (date == null || date.year < kMinCompletionYear) {
      return null;
    }
    if (rawRecordedAt is! int || rawRecordedAt <= 0) {
      return null;
    }

    return PendingNativeReminderAction(
      id: rawId,
      habitId: rawHabitId,
      actionId: rawAction,
      date: date,
      recordedAtEpochMs: rawRecordedAt,
    );
  }
}

/// Stateful in-memory [AndroidReminderBridge] test double for unit testing
/// Android reminder routing without requiring a physical Android device.
final class FakeAndroidReminderBridge implements AndroidReminderBridge {
  /// Creates a [FakeAndroidReminderBridge].
  FakeAndroidReminderBridge({
    this.initialTapHabitId,
    this.initialTapEndOfDay = false,
    this.exactAlarmGranted = true,
    this.exactAlarmAfterRequest,
    List<PendingNativeReminderAction>? initialPendingActions,
  }) : _pendingActions = List<PendingNativeReminderAction>.of(
         initialPendingActions ?? const <PendingNativeReminderAction>[],
       );

  /// Optional cold-start habit ID returned by [initialize].
  String? initialTapHabitId;

  /// Whether cold-start [initialize] reports an end-of-day reminder tap.
  bool initialTapEndOfDay;

  /// Current simulated exact-alarm permission state.
  bool exactAlarmGranted;

  /// Optional status transitioned to when [requestExactAlarmPermission] runs.
  bool? exactAlarmAfterRequest;

  /// Forces bridge calls to throw [PlatformException] when `true`.
  bool shouldThrow = false;

  /// Number of times [initialize] was invoked.
  int initializeCallCount = 0;

  /// Number of times [requestExactAlarmPermission] was invoked.
  int requestExactAlarmCallCount = 0;

  /// Last synced habit payloads keyed by habit ID.
  final Map<String, Map<String, Object?>> syncedHabits =
      <String, Map<String, Object?>>{};

  /// Last synced or reconciled end-of-day reminder payload (`null` when disabled).
  Map<String, Object?>? endOfDayPayload;

  /// Last synced or reconciled active habit state list used by native EoD
  /// conditional evaluation.
  List<Map<String, Object?>> eodHabits = <Map<String, Object?>>[];

  /// History of `rearmIfPastToday` flags recorded per habit ID.
  final List<({String habitId, bool rearmIfPastToday, String? resolvedDateIso})>
  syncHistory =
      <({String habitId, bool rearmIfPastToday, String? resolvedDateIso})>[];

  /// Ordered history of cancelled habit IDs.
  final List<String> cancelledHabitIds = <String>[];

  /// Ordered history of acknowledged pending action IDs.
  final List<String> acknowledgedActionIds = <String>[];

  final List<PendingNativeReminderAction> _pendingActions;
  void Function(String habitId)? _onNotificationTap;
  void Function()? _onEndOfDayReminderTap;
  void Function()? _onPendingNativeActions;

  /// Current unacknowledged pending native actions.
  List<PendingNativeReminderAction> get pendingActions =>
      List<PendingNativeReminderAction>.unmodifiable(_pendingActions);

  /// Simulates a live Kotlin -> Dart notification tap callback.
  void simulateNotificationTap(String habitId) {
    _onNotificationTap?.call(habitId);
  }

  /// Simulates a live Kotlin -> Dart end-of-day reminder tap callback.
  void simulateEndOfDayReminderTap() {
    _onEndOfDayReminderTap?.call();
  }

  /// Simulates a native Android background notification action arriving live.
  void enqueuePendingAction(
    PendingNativeReminderAction action, {
    bool notifyLive = true,
  }) {
    _pendingActions.removeWhere(
      (PendingNativeReminderAction existing) =>
          existing.habitId == action.habitId && existing.date == action.date,
    );
    _pendingActions.add(action);
    if (notifyLive) {
      _onPendingNativeActions?.call();
    }
  }

  void _throwIfConfigured() {
    if (shouldThrow) {
      throw PlatformException(
        code: 'SIMULATED_BRIDGE_ERROR',
        message: 'Simulated bridge failure',
      );
    }
  }

  @override
  Future<AndroidReminderInitResult> initialize({
    void Function(String habitId)? onNotificationTap,
    void Function()? onEndOfDayReminderTap,
    void Function()? onPendingNativeActions,
  }) async {
    _throwIfConfigured();
    initializeCallCount += 1;
    _onNotificationTap = onNotificationTap;
    _onEndOfDayReminderTap = onEndOfDayReminderTap;
    _onPendingNativeActions = onPendingNativeActions;
    final String? tap = initialTapHabitId;
    initialTapHabitId = null;
    final bool endOfDayTap = initialTapEndOfDay;
    initialTapEndOfDay = false;
    return (
      initialTapHabitId: tap,
      initialTapEndOfDay: endOfDayTap,
      exactAlarmGranted: exactAlarmGranted,
    );
  }

  @override
  Future<bool> getExactAlarmPermissionStatus() async {
    _throwIfConfigured();
    return exactAlarmGranted;
  }

  @override
  Future<bool> requestExactAlarmPermission() async {
    _throwIfConfigured();
    requestExactAlarmCallCount += 1;
    if (exactAlarmAfterRequest != null) {
      exactAlarmGranted = exactAlarmAfterRequest!;
    }
    return exactAlarmGranted;
  }

  @override
  Future<AndroidReminderSyncResult> syncHabit({
    required Map<String, Object?> habitPayload,
    required bool notificationsAllowed,
    required bool rearmIfPastToday,
    int? nowEpochMs,
  }) async {
    _throwIfConfigured();
    final String id = habitPayload['id']! as String;
    syncedHabits[id] = Map<String, Object?>.of(habitPayload);
    syncHistory.add((
      habitId: id,
      rearmIfPastToday: rearmIfPastToday,
      resolvedDateIso: habitPayload['resolvedDateIso'] as String?,
    ));
    return (
      scheduledCount: notificationsAllowed ? 1 : 0,
      exactAlarmGranted: exactAlarmGranted,
    );
  }

  @override
  Future<void> cancelHabit(String habitId) async {
    _throwIfConfigured();
    syncedHabits.remove(habitId);
    cancelledHabitIds.add(habitId);
  }

  @override
  Future<AndroidReminderSyncResult> syncEndOfDayReminder({
    required Map<String, Object?>? endOfDayPayload,
    List<Map<String, Object?>> eodHabitPayloads =
        const <Map<String, Object?>>[],
    required bool notificationsAllowed,
    int? nowEpochMs,
  }) async {
    _throwIfConfigured();
    this.endOfDayPayload = endOfDayPayload == null
        ? null
        : Map<String, Object?>.of(endOfDayPayload);
    eodHabits = <Map<String, Object?>>[
      for (final Map<String, Object?> entry in eodHabitPayloads)
        Map<String, Object?>.of(entry),
    ];
    final bool hasScheduledEod =
        notificationsAllowed &&
        endOfDayPayload != null &&
        eodHabitPayloads.isNotEmpty;
    return (
      scheduledCount: hasScheduledEod ? 1 : 0,
      exactAlarmGranted: exactAlarmGranted,
    );
  }

  @override
  Future<AndroidReminderSyncResult> reconcileAll({
    required List<Map<String, Object?>> habitPayloads,
    Map<String, Object?>? endOfDayPayload,
    List<Map<String, Object?>> eodHabitPayloads =
        const <Map<String, Object?>>[],
    required bool notificationsAllowed,
    int? nowEpochMs,
  }) async {
    _throwIfConfigured();
    syncedHabits.clear();
    for (final Map<String, Object?> payload in habitPayloads) {
      final String id = payload['id']! as String;
      syncedHabits[id] = Map<String, Object?>.of(payload);
    }
    this.endOfDayPayload = endOfDayPayload == null
        ? null
        : Map<String, Object?>.of(endOfDayPayload);
    eodHabits = <Map<String, Object?>>[
      for (final Map<String, Object?> entry in eodHabitPayloads)
        Map<String, Object?>.of(entry),
    ];
    final int eodSlot = (endOfDayPayload != null && eodHabitPayloads.isNotEmpty)
        ? 1
        : 0;
    final int total = habitPayloads.length + eodSlot;
    return (
      scheduledCount: notificationsAllowed ? total : 0,
      exactAlarmGranted: exactAlarmGranted,
    );
  }

  @override
  Future<List<PendingNativeReminderAction>> getPendingActions() async {
    _throwIfConfigured();
    return List<PendingNativeReminderAction>.unmodifiable(_pendingActions);
  }

  @override
  Future<void> acknowledgePendingActions(List<String> actionIds) async {
    _throwIfConfigured();
    acknowledgedActionIds.addAll(actionIds);
    final Set<String> idSet = Set<String>.of(actionIds);
    _pendingActions.removeWhere(
      (PendingNativeReminderAction a) => idSet.contains(a.id),
    );
  }
}
