import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../domain/errors/domain_error.dart';
import '../../domain/logic/habit_validator.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/habit_settings.dart';
import '../../domain/models/habit_today_status.dart';
import '../../domain/models/local_date.dart';
import '../../utils/json_validation.dart';
import '../../utils/result.dart';
import '../services/local_storage_service.dart';
import 'habit_repository.dart';

/// Current schema version for all `dh_v1_*` local storage envelopes.
const int kHabitSchemaVersion = 1;

/// Storage key for the active & archived habit catalog.
const String kHabitsStorageKey = 'dh_v1_habits';

/// Storage key for lightweight device-local settings metadata.
const String kSettingsStorageKey = 'dh_v1_settings';

/// Storage key for today's explicitly skipped habit IDs (`{date, habitIds}`).
const String kSkipsStorageKey = 'dh_v1_skips';

/// Storage key prefix for monthly completion shards (`dh_v1_completions_YYYY_MM`).
const String kCompletionsShardPrefix = 'dh_v1_completions_';

/// Storage key prefix for forensic quarantine copies created on user-confirmed
/// corruption resets.
const String kCorruptBackupPrefix = 'dh_corrupt_backup_';

/// Maximum number of retained forensic quarantine backups.
const int kMaxCorruptBackups = 3;

const Set<String> _habitsPayloadAllowedKeys = <String>{'habits'};
const Set<String> _completionShardAllowedKeys = <String>{'month', 'days'};
const Set<String> _skipsPayloadAllowedKeys = <String>{'date', 'habitIds'};

/// Production [HabitRepository] backed by [LocalStorageService].
///
/// Serializes all loads and mutations through an internal non-poisoning FIFO
/// queue, isolates corrupted storage without overwriting raw bytes, and keeps
/// [snapshot] atomically synchronized with persisted monthly completion shards.
final class LocalHabitRepository implements HabitRepository {
  /// Creates a [LocalHabitRepository].
  LocalHabitRepository({
    required this._storage,
    DateTime Function()? clock,
    this._idGenerator,
  }) : _clock = clock ?? DateTime.now;

  final LocalStorageService _storage;
  final DateTime Function() _clock;
  final String Function()? _idGenerator;
  final Random _random = Random.secure();

  static final RegExp _shardKeyPattern = RegExp(
    r'^dh_v1_completions_(\d{4})_(0[1-9]|1[0-2])$',
  );
  static final RegExp _unsafeKeyCharsPattern = RegExp(r'[^a-zA-Z0-9_-]');

  final ValueNotifier<HabitStoreSnapshot> _snapshot =
      ValueNotifier<HabitStoreSnapshot>(HabitStoreSnapshot.loading());

  Future<void> _opQueueTail = Future<void>.value();
  bool _hasLoaded = false;
  bool _isDisposed = false;

  @override
  ValueListenable<HabitStoreSnapshot> get snapshot => _snapshot;

  @override
  Future<Result<HabitStoreSnapshot>> load() {
    return _enqueue<HabitStoreSnapshot>(() async {
      if (_hasLoaded && _snapshot.value.health is StorageHealthReady) {
        return Result<HabitStoreSnapshot>.ok(_snapshot.value);
      }
      return _performLoad();
    });
  }

  @override
  Future<Result<HabitStoreSnapshot>> reload() {
    return _enqueue<HabitStoreSnapshot>(_performReload);
  }

  @override
  Future<Result<HabitStoreSnapshot>> retryLoad() {
    return _enqueue<HabitStoreSnapshot>(_performLoad);
  }

  @override
  Future<Result<HabitStoreSnapshot>> resetCorruptedStorage() {
    return _enqueue<HabitStoreSnapshot>(() async {
      final StorageHealthState currentHealth = _snapshot.value.health;
      final List<String> corruptedKeys = switch (currentHealth) {
        StorageHealthCorrupted(:final List<String> corruptedKeys) =>
          corruptedKeys,
        StorageHealthLoading() || StorageHealthReady() => const <String>[],
      };

      final int epochMs = _clock().toUtc().millisecondsSinceEpoch;
      final String paddedEpoch = epochMs.toString().padLeft(16, '0');
      try {
        for (int i = 0; i < corruptedKeys.length; i++) {
          final String sourceKey = corruptedKeys[i];
          if (i >= kMaxCorruptBackups) {
            // Avoid unbounded disk writes when many malformed keys exist:
            // keep at most kMaxCorruptBackups forensic copies and delete
            // excess corrupted keys directly.
            final Result<void> deleteResult = await _storage.delete(
              key: sourceKey,
            );
            if (deleteResult case Error<void>(:final Exception error)) {
              return Result<HabitStoreSnapshot>.error(_mapWriteError(error));
            }
            continue;
          }

          final String sanitized = _sanitizeBackupKeySegment(sourceKey);
          final String backupKey =
              '$kCorruptBackupPrefix${paddedEpoch}_'
              '${i.toString().padLeft(4, '0')}_$sanitized';
          final Result<bool> quarantineResult = await _storage
              .quarantineRawEntry(sourceKey: sourceKey, backupKey: backupKey);
          if (quarantineResult case Error<bool>(:final Exception error)) {
            return Result<HabitStoreSnapshot>.error(_mapWriteError(error));
          }
          await _pruneExcessCorruptBackups();
        }
      } finally {
        await _pruneExcessCorruptBackups();
      }

      return _performLoad();
    });
  }

  @override
  Future<Result<Habit>> createHabit(HabitDraft draft) {
    return _enqueue<Habit>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<Habit>.error(guardError);
      }

      final Result<void> validation = HabitValidator.validateDraft(draft);
      if (validation case Error<void>(:final Exception error)) {
        return Result<Habit>.error(error);
      }

      final HabitStoreSnapshot current = _snapshot.value;
      if (current.habits.length >= kMaxHabitsTotal) {
        return Result<Habit>.error(
          AppException.fromCode(DomainErrorCode.storageCapacityExceeded),
        );
      }

      final DateTime nowUtc = _clock().toUtc();
      final int nextSortOrder = _nextActiveSortOrder(current.habits);
      final String id = _generateUniqueHabitId(current.habits);

      final Habit created = Habit(
        id: id,
        title: HabitValidator.normalizeTitle(draft.title),
        note: HabitValidator.normalizeNote(draft.note),
        icon: draft.icon,
        color: draft.color,
        schedule: draft.schedule.frequency == HabitFrequency.daily
            ? const HabitSchedule.daily()
            : HabitSchedule.specificWeekdays(draft.schedule.sortedWeekdays),
        reminder: draft.reminder,
        sortOrder: nextSortOrder,
        isArchived: false,
        createdAt: nowUtc,
        updatedAt: nowUtc,
        archivedAt: null,
      );

      final List<Habit> updatedHabits = _sortHabits(<Habit>[
        ...current.habits,
        created,
      ]);

      final Result<void> writeResult = await _writeHabitsCatalog(updatedHabits);
      if (writeResult case Error<void>(:final Exception error)) {
        return Result<Habit>.error(_mapWriteError(error));
      }

      _emitSnapshot(
        health: const StorageHealthReady(),
        habits: updatedHabits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
      );
      return Result<Habit>.ok(created);
    });
  }

  @override
  Future<Result<Habit>> updateHabit({
    required String habitId,
    required HabitDraft draft,
  }) {
    return _enqueue<Habit>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<Habit>.error(guardError);
      }

      final Result<void> validation = HabitValidator.validateDraft(draft);
      if (validation case Error<void>(:final Exception error)) {
        return Result<Habit>.error(error);
      }

      final HabitStoreSnapshot current = _snapshot.value;
      final Habit? existing = current.habitById(habitId);
      if (existing == null) {
        return Result<Habit>.error(
          AppException.fromCode(DomainErrorCode.habitNotFound),
        );
      }

      final Habit updated = existing.copyWith(
        title: HabitValidator.normalizeTitle(draft.title),
        note: HabitValidator.normalizeNote(draft.note),
        icon: draft.icon,
        color: draft.color,
        schedule: draft.schedule.frequency == HabitFrequency.daily
            ? const HabitSchedule.daily()
            : HabitSchedule.specificWeekdays(draft.schedule.sortedWeekdays),
        reminder: draft.reminder,
        updatedAt: _clock().toUtc(),
      );

      final List<Habit> updatedHabits = _sortHabits(<Habit>[
        for (final Habit h in current.habits) h.id == habitId ? updated : h,
      ]);

      final Result<void> writeResult = await _writeHabitsCatalog(updatedHabits);
      if (writeResult case Error<void>(:final Exception error)) {
        return Result<Habit>.error(_mapWriteError(error));
      }

      LocalDate? nextSkippedDate = current.skippedDate;
      Set<String> nextSkippedIds = current.skippedHabitIds;
      final LocalDate today = LocalDate.today(_clock);
      if (current.skippedDate == today &&
          current.skippedHabitIds.contains(habitId) &&
          !updated.schedule.isScheduledOn(today)) {
        final (
          LocalDate? scrubbedDate,
          Set<String> scrubbedIds,
        ) = _removeHabitFromSkips(
          skippedDate: current.skippedDate,
          skippedHabitIds: current.skippedHabitIds,
          habitId: habitId,
        );
        final Result<void> skipsWrite = await _writeSkips(
          date: scrubbedDate,
          habitIds: scrubbedIds,
        );
        if (skipsWrite case Error<void>(:final Exception error)) {
          return Result<Habit>.error(_mapWriteError(error));
        }
        nextSkippedDate = scrubbedDate;
        nextSkippedIds = scrubbedIds;
      }

      _emitSnapshot(
        health: const StorageHealthReady(),
        habits: updatedHabits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: nextSkippedDate,
        skippedHabitIds: nextSkippedIds,
      );
      return Result<Habit>.ok(updated);
    });
  }

  @override
  Future<Result<Habit>> archiveHabit(String habitId) {
    return _enqueue<Habit>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<Habit>.error(guardError);
      }

      final HabitStoreSnapshot current = _snapshot.value;
      final Habit? existing = current.habitById(habitId);
      if (existing == null) {
        return Result<Habit>.error(
          AppException.fromCode(DomainErrorCode.habitNotFound),
        );
      }

      if (existing.isArchived) {
        return Result<Habit>.ok(existing);
      }

      final DateTime nowUtc = _clock().toUtc();
      final Habit archived = existing.copyWith(
        isArchived: true,
        archivedAt: nowUtc,
        updatedAt: nowUtc,
      );

      final List<Habit> updatedHabits = _sortHabits(<Habit>[
        for (final Habit h in current.habits) h.id == habitId ? archived : h,
      ]);

      final Result<void> writeResult = await _writeHabitsCatalog(updatedHabits);
      if (writeResult case Error<void>(:final Exception error)) {
        return Result<Habit>.error(_mapWriteError(error));
      }

      LocalDate? nextSkippedDate = current.skippedDate;
      Set<String> nextSkippedIds = current.skippedHabitIds;
      if (current.skippedDate != null &&
          current.skippedHabitIds.contains(habitId)) {
        final (
          LocalDate? scrubbedDate,
          Set<String> scrubbedIds,
        ) = _removeHabitFromSkips(
          skippedDate: current.skippedDate,
          skippedHabitIds: current.skippedHabitIds,
          habitId: habitId,
        );
        final Result<void> skipsWrite = await _writeSkips(
          date: scrubbedDate,
          habitIds: scrubbedIds,
        );
        if (skipsWrite case Error<void>(:final Exception error)) {
          return Result<Habit>.error(_mapWriteError(error));
        }
        nextSkippedDate = scrubbedDate;
        nextSkippedIds = scrubbedIds;
      }

      _emitSnapshot(
        health: const StorageHealthReady(),
        habits: updatedHabits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: nextSkippedDate,
        skippedHabitIds: nextSkippedIds,
      );
      return Result<Habit>.ok(archived);
    });
  }

  @override
  Future<Result<Habit>> unarchiveHabit(String habitId) {
    return _enqueue<Habit>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<Habit>.error(guardError);
      }

      final HabitStoreSnapshot current = _snapshot.value;
      final Habit? existing = current.habitById(habitId);
      if (existing == null) {
        return Result<Habit>.error(
          AppException.fromCode(DomainErrorCode.habitNotFound),
        );
      }

      if (!existing.isArchived) {
        return Result<Habit>.ok(existing);
      }

      final DateTime nowUtc = _clock().toUtc();
      final int nextSortOrder = _nextActiveSortOrder(current.habits);
      final Habit restored = existing.copyWith(
        isArchived: false,
        archivedAt: null,
        sortOrder: nextSortOrder,
        updatedAt: nowUtc,
      );

      final List<Habit> updatedHabits = _sortHabits(<Habit>[
        for (final Habit h in current.habits) h.id == habitId ? restored : h,
      ]);

      final Result<void> writeResult = await _writeHabitsCatalog(updatedHabits);
      if (writeResult case Error<void>(:final Exception error)) {
        return Result<Habit>.error(_mapWriteError(error));
      }

      _emitSnapshot(
        health: const StorageHealthReady(),
        habits: updatedHabits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
      );
      return Result<Habit>.ok(restored);
    });
  }

  @override
  Future<Result<void>> deleteHabit(String habitId) {
    return _enqueue<void>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<void>.error(guardError);
      }

      final HabitStoreSnapshot current = _snapshot.value;
      final Habit? existing = current.habitById(habitId);
      if (existing == null) {
        return Result<void>.error(
          AppException.fromCode(DomainErrorCode.habitNotFound),
        );
      }

      final List<Habit> updatedHabits = _sortHabits(<Habit>[
        for (final Habit h in current.habits)
          if (h.id != habitId) h,
      ]);

      final Map<LocalDate, Set<String>> updatedCompletions =
          <LocalDate, Set<String>>{};
      final Set<String> affectedYearMonths = <String>{};

      for (final MapEntry<LocalDate, Set<String>> entry
          in current.completionsByDate.entries) {
        if (entry.value.contains(habitId)) {
          affectedYearMonths.add(entry.key.toYearMonth());
          final Set<String> remaining = <String>{
            for (final String id in entry.value)
              if (id != habitId) id,
          };
          if (remaining.isNotEmpty) {
            updatedCompletions[entry.key] = Set<String>.unmodifiable(remaining);
          }
        } else {
          updatedCompletions[entry.key] = entry.value;
        }
      }

      final Result<void> catalogResult = await _writeHabitsCatalog(
        updatedHabits,
      );
      if (catalogResult case Error<void>(:final Exception error)) {
        return Result<void>.error(_mapWriteError(error));
      }

      for (final String yearMonth in affectedYearMonths) {
        final Result<void> shardResult = await _writeMonthShard(
          yearMonth: yearMonth,
          completionsByDate: updatedCompletions,
        );
        if (shardResult case Error<void>(:final Exception error)) {
          return Result<void>.error(_mapWriteError(error));
        }
      }

      LocalDate? nextSkippedDate = current.skippedDate;
      Set<String> nextSkippedIds = current.skippedHabitIds;
      if (current.skippedDate != null &&
          current.skippedHabitIds.contains(habitId)) {
        final (
          LocalDate? scrubbedDate,
          Set<String> scrubbedIds,
        ) = _removeHabitFromSkips(
          skippedDate: current.skippedDate,
          skippedHabitIds: current.skippedHabitIds,
          habitId: habitId,
        );
        final Result<void> skipsWrite = await _writeSkips(
          date: scrubbedDate,
          habitIds: scrubbedIds,
        );
        if (skipsWrite case Error<void>(:final Exception error)) {
          return Result<void>.error(_mapWriteError(error));
        }
        nextSkippedDate = scrubbedDate;
        nextSkippedIds = scrubbedIds;
      }

      _emitSnapshot(
        health: const StorageHealthReady(),
        habits: updatedHabits,
        completionsByDate: updatedCompletions,
        settings: current.settings,
        skippedDate: nextSkippedDate,
        skippedHabitIds: nextSkippedIds,
      );
      return const Result<void>.ok(null);
    });
  }

  @override
  Future<Result<List<Habit>>> reorderActiveHabits(
    List<String> orderedActiveHabitIds,
  ) {
    return _enqueue<List<Habit>>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<List<Habit>>.error(guardError);
      }

      final HabitStoreSnapshot current = _snapshot.value;
      final List<Habit> activeHabits = current.activeHabits;
      final Result<void> validation = HabitValidator.validateReorderIds(
        orderedActiveHabitIds: orderedActiveHabitIds,
        activeHabits: activeHabits,
      );
      if (validation case Error<void>(:final Exception error)) {
        return Result<List<Habit>>.error(error);
      }

      final Map<String, int> newIndexById = <String, int>{
        for (int i = 0; i < orderedActiveHabitIds.length; i++)
          orderedActiveHabitIds[i]: i,
      };
      final DateTime nowUtc = _clock().toUtc();
      final List<Habit> updatedHabits = _sortHabits(<Habit>[
        for (final Habit h in current.habits)
          if (newIndexById.containsKey(h.id))
            h.copyWith(sortOrder: newIndexById[h.id], updatedAt: nowUtc)
          else
            h,
      ]);

      final Result<void> writeResult = await _writeHabitsCatalog(updatedHabits);
      if (writeResult case Error<void>(:final Exception error)) {
        return Result<List<Habit>>.error(_mapWriteError(error));
      }

      final HabitStoreSnapshot next = _emitSnapshot(
        health: const StorageHealthReady(),
        habits: updatedHabits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
      );
      return Result<List<Habit>>.ok(next.activeHabits);
    });
  }

  @override
  Future<Result<bool>> toggleCompletion({
    required String habitId,
    required LocalDate date,
  }) {
    return _enqueue<bool>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<bool>.error(guardError);
      }
      final HabitStoreSnapshot current = _snapshot.value;
      final bool currentlyCompleted = current.isCompleted(habitId, date);
      return _performSetCompletion(
        habitId: habitId,
        date: date,
        isCompleted: !currentlyCompleted,
      );
    });
  }

  @override
  Future<Result<bool>> setCompletion({
    required String habitId,
    required LocalDate date,
    required bool isCompleted,
  }) {
    return _enqueue<bool>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<bool>.error(guardError);
      }
      return _performSetCompletion(
        habitId: habitId,
        date: date,
        isCompleted: isCompleted,
      );
    });
  }

  @override
  Future<Result<HabitTodayStatus>> setHabitDayStatus({
    required String habitId,
    required LocalDate date,
    required HabitTodayStatus status,
  }) {
    return _enqueue<HabitTodayStatus>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<HabitTodayStatus>.error(guardError);
      }
      return _performSetHabitDayStatus(
        habitId: habitId,
        date: date,
        status: status,
      );
    });
  }

  @override
  Future<Result<HabitSettings>> updateSettings(HabitSettings settings) {
    return _enqueue<HabitSettings>(() async {
      final AppException? guardError = await _ensureReadyForWrite();
      if (guardError != null) {
        return Result<HabitSettings>.error(guardError);
      }

      final String? rawTimezone = settings.lastKnownTimezone;
      final HabitReminder? endOfDayReminder = settings.endOfDayReminder;
      if ((rawTimezone != null && !isValidTimezoneIdentifier(rawTimezone)) ||
          !isValidThemePresetId(settings.themePresetId) ||
          (endOfDayReminder != null &&
              (endOfDayReminder.hour < 0 ||
                  endOfDayReminder.hour > 23 ||
                  endOfDayReminder.minute < 0 ||
                  endOfDayReminder.minute > 59))) {
        return Result<HabitSettings>.error(
          AppException.fromCode(DomainErrorCode.storageWriteFailed),
        );
      }

      final Result<void> writeResult = await _storage.writeJson(
        key: kSettingsStorageKey,
        schemaVersion: kHabitSchemaVersion,
        payload: settings.toJson(),
      );
      if (writeResult case Error<void>(:final Exception error)) {
        return Result<HabitSettings>.error(_mapWriteError(error));
      }

      final HabitStoreSnapshot current = _snapshot.value;
      _emitSnapshot(
        health: const StorageHealthReady(),
        habits: current.habits,
        completionsByDate: current.completionsByDate,
        settings: settings,
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
      );
      return Result<HabitSettings>.ok(settings);
    });
  }

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    _snapshot.dispose();
  }

  Future<Result<HabitStoreSnapshot>> _performReload() {
    return _performLoad(preserveReadyOnReadFailure: true);
  }

  Future<Result<HabitStoreSnapshot>> _performLoad({
    bool preserveReadyOnReadFailure = false,
  }) async {
    final List<String> corruptedKeys = <String>[];

    final Result<List<Habit>> habitsResult = await _loadHabitsKey(
      corruptedKeys,
    );
    final List<Habit> loadedHabits;
    switch (habitsResult) {
      case Error<List<Habit>>(:final Exception error):
        return _handleLoadReadFailure(
          error,
          preserveReadyOnReadFailure: preserveReadyOnReadFailure,
        );
      case Ok<List<Habit>>(value: final List<Habit> habits):
        loadedHabits = habits;
    }

    final Result<HabitSettings> settingsResult = await _loadSettingsKey(
      corruptedKeys,
    );
    final HabitSettings loadedSettings;
    switch (settingsResult) {
      case Error<HabitSettings>(:final Exception error):
        return _handleLoadReadFailure(
          error,
          preserveReadyOnReadFailure: preserveReadyOnReadFailure,
        );
      case Ok<HabitSettings>(value: final HabitSettings settings):
        loadedSettings = settings;
    }

    final Result<(LocalDate?, Set<String>)> skipsResult = await _loadSkipsKey(
      corruptedKeys,
    );
    final LocalDate? loadedSkippedDate;
    final Set<String> loadedSkippedIds;
    switch (skipsResult) {
      case Error<(LocalDate?, Set<String>)>(:final Exception error):
        return _handleLoadReadFailure(
          error,
          preserveReadyOnReadFailure: preserveReadyOnReadFailure,
        );
      case Ok<(LocalDate?, Set<String>)>(
        value: (final LocalDate? skippedDate, final Set<String> skippedIds),
      ):
        loadedSkippedDate = skippedDate;
        loadedSkippedIds = skippedIds;
    }

    final Result<Map<LocalDate, Set<String>>> shardsResult =
        await _loadCompletionShards(corruptedKeys);
    final Map<LocalDate, Set<String>> loadedCompletions;
    switch (shardsResult) {
      case Error<Map<LocalDate, Set<String>>>(:final Exception error):
        return _handleLoadReadFailure(
          error,
          preserveReadyOnReadFailure: preserveReadyOnReadFailure,
        );
      case Ok<Map<LocalDate, Set<String>>>(
        value: final Map<LocalDate, Set<String>> completions,
      ):
        loadedCompletions = completions;
    }

    _hasLoaded = true;

    if (corruptedKeys.isNotEmpty) {
      final List<String> immutableCorrupted = List<String>.unmodifiable(
        corruptedKeys,
      );
      _emitSnapshot(
        health: StorageHealthCorrupted(corruptedKeys: immutableCorrupted),
        habits: loadedHabits,
        completionsByDate: loadedCompletions,
        settings: loadedSettings,
        skippedDate: loadedSkippedDate,
        skippedHabitIds: loadedSkippedIds,
      );
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(
          DomainErrorCode.storageCorrupted,
          details: <String, Object?>{'corruptedKeyCount': corruptedKeys.length},
        ),
      );
    }

    final HabitStoreSnapshot next = _emitSnapshot(
      health: const StorageHealthReady(),
      habits: loadedHabits,
      completionsByDate: loadedCompletions,
      settings: loadedSettings,
      skippedDate: loadedSkippedDate,
      skippedHabitIds: loadedSkippedIds,
    );
    return Result<HabitStoreSnapshot>.ok(next);
  }

  Result<HabitStoreSnapshot> _handleLoadReadFailure(
    Exception error, {
    required bool preserveReadyOnReadFailure,
  }) {
    final AppException appError = error is AppException
        ? error
        : AppException.fromCode(DomainErrorCode.storageReadFailed);
    if (_isDisposed ||
        (preserveReadyOnReadFailure &&
            _snapshot.value.health is StorageHealthReady)) {
      return Result<HabitStoreSnapshot>.error(appError);
    }
    return _emitReadFailure(appError);
  }

  Future<Result<List<Habit>>> _loadHabitsKey(List<String> corruptedKeys) async {
    final Result<StorageEnvelope?> habitsRead = await _storage.readJson(
      key: kHabitsStorageKey,
    );
    switch (habitsRead) {
      case Error<StorageEnvelope?>(:final Exception error):
        if (_isCorruptedError(error)) {
          corruptedKeys.add(kHabitsStorageKey);
          return const Result<List<Habit>>.ok(<Habit>[]);
        }
        return Result<List<Habit>>.error(
          AppException.fromCode(DomainErrorCode.storageReadFailed),
        );
      case Ok<StorageEnvelope?>(value: final StorageEnvelope? envelope):
        if (envelope == null) {
          return const Result<List<Habit>>.ok(<Habit>[]);
        }
        final List<Habit>? decoded = _decodeHabitsEnvelope(envelope);
        if (decoded == null) {
          corruptedKeys.add(kHabitsStorageKey);
          return const Result<List<Habit>>.ok(<Habit>[]);
        }
        return Result<List<Habit>>.ok(_sortHabits(decoded));
    }
  }

  Future<Result<HabitSettings>> _loadSettingsKey(
    List<String> corruptedKeys,
  ) async {
    final Result<StorageEnvelope?> settingsRead = await _storage.readJson(
      key: kSettingsStorageKey,
    );
    switch (settingsRead) {
      case Error<StorageEnvelope?>(:final Exception error):
        if (_isCorruptedError(error)) {
          corruptedKeys.add(kSettingsStorageKey);
          return const Result<HabitSettings>.ok(HabitSettings.defaults());
        }
        return Result<HabitSettings>.error(
          AppException.fromCode(DomainErrorCode.storageReadFailed),
        );
      case Ok<StorageEnvelope?>(value: final StorageEnvelope? envelope):
        if (envelope == null) {
          return const Result<HabitSettings>.ok(HabitSettings.defaults());
        }
        final HabitSettings? decoded = _decodeSettingsEnvelope(envelope);
        if (decoded == null) {
          corruptedKeys.add(kSettingsStorageKey);
          return const Result<HabitSettings>.ok(HabitSettings.defaults());
        }
        return Result<HabitSettings>.ok(decoded);
    }
  }

  Future<Result<(LocalDate?, Set<String>)>> _loadSkipsKey(
    List<String> corruptedKeys,
  ) async {
    final Result<StorageEnvelope?> skipsRead = await _storage.readJson(
      key: kSkipsStorageKey,
    );
    switch (skipsRead) {
      case Error<StorageEnvelope?>(:final Exception error):
        if (_isCorruptedError(error)) {
          corruptedKeys.add(kSkipsStorageKey);
          return const Result<(LocalDate?, Set<String>)>.ok((null, <String>{}));
        }
        return Result<(LocalDate?, Set<String>)>.error(
          AppException.fromCode(DomainErrorCode.storageReadFailed),
        );
      case Ok<StorageEnvelope?>(value: final StorageEnvelope? envelope):
        if (envelope == null) {
          return const Result<(LocalDate?, Set<String>)>.ok((null, <String>{}));
        }
        final (LocalDate, Set<String>)? decoded = _decodeSkipsEnvelope(
          envelope,
        );
        if (decoded == null) {
          corruptedKeys.add(kSkipsStorageKey);
          return const Result<(LocalDate?, Set<String>)>.ok((null, <String>{}));
        }
        return Result<(LocalDate?, Set<String>)>.ok(decoded);
    }
  }

  Future<Result<Map<LocalDate, Set<String>>>> _loadCompletionShards(
    List<String> corruptedKeys,
  ) async {
    final Result<Set<String>> shardKeysResult = await _storage.listKeys(
      prefix: kCompletionsShardPrefix,
    );
    final Set<String> shardKeys;
    switch (shardKeysResult) {
      case Error<Set<String>>():
        return Result<Map<LocalDate, Set<String>>>.error(
          AppException.fromCode(DomainErrorCode.storageReadFailed),
        );
      case Ok<Set<String>>(value: final Set<String> keys):
        shardKeys = keys;
    }

    final Map<LocalDate, Set<String>> loadedCompletions =
        <LocalDate, Set<String>>{};
    final List<String> sortedKeys = shardKeys.toList()..sort();
    for (final String shardKey in sortedKeys) {
      final RegExpMatch? keyMatch = _shardKeyPattern.firstMatch(shardKey);
      if (keyMatch == null) {
        corruptedKeys.add(shardKey);
        continue;
      }
      final String expectedMonth =
          '${keyMatch.group(1)!}-${keyMatch.group(2)!}';
      final Result<StorageEnvelope?> shardRead = await _storage.readJson(
        key: shardKey,
      );
      switch (shardRead) {
        case Error<StorageEnvelope?>(:final Exception error):
          if (_isCorruptedError(error)) {
            corruptedKeys.add(shardKey);
          } else {
            return Result<Map<LocalDate, Set<String>>>.error(
              AppException.fromCode(DomainErrorCode.storageReadFailed),
            );
          }
        case Ok<StorageEnvelope?>(value: final StorageEnvelope? envelope):
          if (envelope == null) {
            continue;
          }
          final Map<LocalDate, Set<String>>? parsedDays =
              _decodeCompletionShard(
                envelope: envelope,
                expectedMonth: expectedMonth,
              );
          if (parsedDays == null) {
            corruptedKeys.add(shardKey);
          } else {
            loadedCompletions.addAll(parsedDays);
          }
      }
    }
    return Result<Map<LocalDate, Set<String>>>.ok(loadedCompletions);
  }

  Result<HabitStoreSnapshot> _emitReadFailure(Exception error) {
    final AppException appError = error is AppException
        ? error
        : AppException.fromCode(DomainErrorCode.storageReadFailed);
    if (_isDisposed) {
      return Result<HabitStoreSnapshot>.error(appError);
    }
    final HabitStoreSnapshot current = _snapshot.value;
    _emitSnapshot(
      health: current.health,
      habits: current.habits,
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
      loadError: appError,
    );
    return Result<HabitStoreSnapshot>.error(appError);
  }

  Future<void> _pruneExcessCorruptBackups() async {
    final Result<Set<String>> backupsResult = await _storage.listKeys(
      prefix: kCorruptBackupPrefix,
    );
    if (backupsResult case Ok<Set<String>>(value: final Set<String> keys)) {
      if (keys.length <= kMaxCorruptBackups) {
        return;
      }
      final List<String> sortedBackups = keys.toList()..sort();
      final int toDeleteCount = sortedBackups.length - kMaxCorruptBackups;
      for (int i = 0; i < toDeleteCount; i++) {
        await _storage.delete(key: sortedBackups[i]);
      }
    }
  }

  String _sanitizeBackupKeySegment(String sourceKey) {
    final String cleaned = sourceKey.replaceAll(_unsafeKeyCharsPattern, '_');
    if (cleaned.isEmpty) {
      return 'unknown';
    }
    if (cleaned.length <= 64) {
      return cleaned;
    }
    return cleaned.substring(0, 64);
  }

  Future<Result<bool>> _performSetCompletion({
    required String habitId,
    required LocalDate date,
    required bool isCompleted,
  }) async {
    final HabitStoreSnapshot current = _snapshot.value;
    final Habit? habit = current.habitById(habitId);
    if (habit == null) {
      return Result<bool>.error(
        AppException.fromCode(DomainErrorCode.habitNotFound),
      );
    }
    if (habit.isArchived) {
      return Result<bool>.error(
        AppException.fromCode(
          DomainErrorCode.habitArchivedCompletionDisallowed,
        ),
      );
    }

    final LocalDate today = LocalDate.today(_clock);
    final Result<void> dateCheck = HabitValidator.validateCompletionDate(
      date: date,
      today: today,
    );
    if (dateCheck case Error<void>(:final Exception error)) {
      return Result<bool>.error(error);
    }

    final bool existingState = current.isCompleted(habitId, date);
    final bool hasSkipOnDate =
        current.skippedDate == date &&
        current.skippedHabitIds.contains(habitId);
    if (existingState == isCompleted && (!isCompleted || !hasSkipOnDate)) {
      return Result<bool>.ok(isCompleted);
    }

    Map<LocalDate, Set<String>> updatedCompletions = current.completionsByDate;
    if (existingState != isCompleted) {
      final Map<LocalDate, Set<String>> mutableCompletions =
          Map<LocalDate, Set<String>>.of(current.completionsByDate);
      final Set<String> daySet = Set<String>.of(
        mutableCompletions[date] ?? const <String>{},
      );
      if (isCompleted) {
        daySet.add(habitId);
        mutableCompletions[date] = Set<String>.unmodifiable(daySet);
      } else {
        daySet.remove(habitId);
        if (daySet.isEmpty) {
          mutableCompletions.remove(date);
        } else {
          mutableCompletions[date] = Set<String>.unmodifiable(daySet);
        }
      }

      // Persist completion shard first so a write failure never clears skips
      // or mutates the emitted snapshot.
      final Result<void> shardWrite = await _writeMonthShard(
        yearMonth: date.toYearMonth(),
        completionsByDate: mutableCompletions,
      );
      if (shardWrite case Error<void>(:final Exception error)) {
        return Result<bool>.error(_mapWriteError(error));
      }
      updatedCompletions = mutableCompletions;
    }

    LocalDate? nextSkippedDate = current.skippedDate;
    Set<String> nextSkippedIds = current.skippedHabitIds;
    if (isCompleted && hasSkipOnDate) {
      final (
        LocalDate? scrubbedDate,
        Set<String> scrubbedIds,
      ) = _removeHabitFromSkips(
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
        habitId: habitId,
      );
      final Result<void> skipsWrite = await _writeSkips(
        date: scrubbedDate,
        habitIds: scrubbedIds,
      );
      if (skipsWrite case Error<void>(:final Exception error)) {
        return Result<bool>.error(_mapWriteError(error));
      }
      nextSkippedDate = scrubbedDate;
      nextSkippedIds = scrubbedIds;
    }

    _emitSnapshot(
      health: const StorageHealthReady(),
      habits: current.habits,
      completionsByDate: updatedCompletions,
      settings: current.settings,
      skippedDate: nextSkippedDate,
      skippedHabitIds: nextSkippedIds,
    );
    return Result<bool>.ok(isCompleted);
  }

  Future<Result<HabitTodayStatus>> _performSetHabitDayStatus({
    required String habitId,
    required LocalDate date,
    required HabitTodayStatus status,
  }) async {
    final HabitStoreSnapshot current = _snapshot.value;
    final Habit? habit = current.habitById(habitId);
    if (habit == null) {
      return Result<HabitTodayStatus>.error(
        AppException.fromCode(DomainErrorCode.habitNotFound),
      );
    }
    if (habit.isArchived) {
      return Result<HabitTodayStatus>.error(
        AppException.fromCode(
          DomainErrorCode.habitArchivedCompletionDisallowed,
        ),
      );
    }

    final LocalDate today = LocalDate.today(_clock);
    switch (status) {
      case HabitTodayStatus.completed:
        final Result<bool> result = await _performSetCompletion(
          habitId: habitId,
          date: date,
          isCompleted: true,
        );
        return switch (result) {
          Ok<bool>() => const Result<HabitTodayStatus>.ok(
            HabitTodayStatus.completed,
          ),
          Error<bool>(:final Exception error) => Result<HabitTodayStatus>.error(
            error,
          ),
        };
      case HabitTodayStatus.pending:
        final Result<void> dateCheck = HabitValidator.validateCompletionDate(
          date: date,
          today: today,
        );
        if (dateCheck case Error<void>(:final Exception error)) {
          return Result<HabitTodayStatus>.error(error);
        }
        final bool wasCompleted = current.isCompleted(habitId, date);
        final bool wasSkippedOnDate =
            current.skippedDate == date &&
            current.skippedHabitIds.contains(habitId);
        if (!wasCompleted && !wasSkippedOnDate) {
          return const Result<HabitTodayStatus>.ok(HabitTodayStatus.pending);
        }

        Map<LocalDate, Set<String>> updatedCompletions =
            current.completionsByDate;
        if (wasCompleted) {
          final Map<LocalDate, Set<String>> mutableCompletions =
              Map<LocalDate, Set<String>>.of(current.completionsByDate);
          final Set<String> daySet = Set<String>.of(
            mutableCompletions[date] ?? const <String>{},
          )..remove(habitId);
          if (daySet.isEmpty) {
            mutableCompletions.remove(date);
          } else {
            mutableCompletions[date] = Set<String>.unmodifiable(daySet);
          }
          final Result<void> shardWrite = await _writeMonthShard(
            yearMonth: date.toYearMonth(),
            completionsByDate: mutableCompletions,
          );
          if (shardWrite case Error<void>(:final Exception error)) {
            return Result<HabitTodayStatus>.error(_mapWriteError(error));
          }
          updatedCompletions = mutableCompletions;
        }

        LocalDate? nextSkippedDate = current.skippedDate;
        Set<String> nextSkippedIds = current.skippedHabitIds;
        if (wasSkippedOnDate) {
          final (
            LocalDate? scrubbedDate,
            Set<String> scrubbedIds,
          ) = _removeHabitFromSkips(
            skippedDate: current.skippedDate,
            skippedHabitIds: current.skippedHabitIds,
            habitId: habitId,
          );
          final Result<void> skipsWrite = await _writeSkips(
            date: scrubbedDate,
            habitIds: scrubbedIds,
          );
          if (skipsWrite case Error<void>(:final Exception error)) {
            return Result<HabitTodayStatus>.error(_mapWriteError(error));
          }
          nextSkippedDate = scrubbedDate;
          nextSkippedIds = scrubbedIds;
        }

        _emitSnapshot(
          health: const StorageHealthReady(),
          habits: current.habits,
          completionsByDate: updatedCompletions,
          settings: current.settings,
          skippedDate: nextSkippedDate,
          skippedHabitIds: nextSkippedIds,
        );
        return const Result<HabitTodayStatus>.ok(HabitTodayStatus.pending);
      case HabitTodayStatus.skipped:
        if (date != today) {
          return Result<HabitTodayStatus>.error(
            AppException.fromCode(DomainErrorCode.validationSkipDateNotToday),
          );
        }
        if (!habit.schedule.isScheduledOn(date)) {
          return Result<HabitTodayStatus>.error(
            AppException.fromCode(
              DomainErrorCode.habitUnscheduledSkipDisallowed,
            ),
          );
        }
        final bool wasCompleted = current.isCompleted(habitId, date);
        final bool alreadySkippedToday =
            current.skippedDate == today &&
            current.skippedHabitIds.contains(habitId);
        if (alreadySkippedToday && !wasCompleted) {
          return const Result<HabitTodayStatus>.ok(HabitTodayStatus.skipped);
        }

        // Drop stale prior-day IDs automatically whenever skippedDate != today.
        final Set<String> nextSkippedIds = current.skippedDate == today
            ? Set<String>.unmodifiable(<String>{
                ...current.skippedHabitIds,
                habitId,
              })
            : Set<String>.unmodifiable(<String>{habitId});

        // Write dh_v1_skips first so a write failure never deletes an existing
        // completion on today or emits a partial snapshot.
        final Result<void> skipsWrite = await _writeSkips(
          date: today,
          habitIds: nextSkippedIds,
        );
        if (skipsWrite case Error<void>(:final Exception error)) {
          return Result<HabitTodayStatus>.error(_mapWriteError(error));
        }

        Map<LocalDate, Set<String>> updatedCompletions =
            current.completionsByDate;
        if (wasCompleted) {
          final Map<LocalDate, Set<String>> mutableCompletions =
              Map<LocalDate, Set<String>>.of(current.completionsByDate);
          final Set<String> daySet = Set<String>.of(
            mutableCompletions[date] ?? const <String>{},
          )..remove(habitId);
          if (daySet.isEmpty) {
            mutableCompletions.remove(date);
          } else {
            mutableCompletions[date] = Set<String>.unmodifiable(daySet);
          }
          final Result<void> shardWrite = await _writeMonthShard(
            yearMonth: date.toYearMonth(),
            completionsByDate: mutableCompletions,
          );
          if (shardWrite case Error<void>(:final Exception error)) {
            return Result<HabitTodayStatus>.error(_mapWriteError(error));
          }
          updatedCompletions = mutableCompletions;
        }

        _emitSnapshot(
          health: const StorageHealthReady(),
          habits: current.habits,
          completionsByDate: updatedCompletions,
          settings: current.settings,
          skippedDate: today,
          skippedHabitIds: nextSkippedIds,
        );
        return const Result<HabitTodayStatus>.ok(HabitTodayStatus.skipped);
    }
  }

  Future<AppException?> _ensureReadyForWrite() async {
    if (_isDisposed) {
      return AppException.fromCode(DomainErrorCode.storageWriteFailed);
    }
    if (!_hasLoaded) {
      final Result<HabitStoreSnapshot> loadResult = await _performLoad();
      if (loadResult case Error<HabitStoreSnapshot>(:final Exception error)) {
        if (error is AppException) {
          return error;
        }
        return AppException.fromCode(DomainErrorCode.storageReadFailed);
      }
    }
    if (_isDisposed) {
      return AppException.fromCode(DomainErrorCode.storageWriteFailed);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return AppException.fromCode(DomainErrorCode.storageCorrupted);
    }
    return null;
  }

  Future<Result<void>> _writeHabitsCatalog(List<Habit> habits) {
    return _storage.writeJson(
      key: kHabitsStorageKey,
      schemaVersion: kHabitSchemaVersion,
      payload: <String, Object?>{
        'habits': <Map<String, Object?>>[
          for (final Habit habit in habits) habit.toJson(),
        ],
      },
    );
  }

  Future<Result<void>> _writeMonthShard({
    required String yearMonth,
    required Map<LocalDate, Set<String>> completionsByDate,
  }) {
    final String shardKey = completionShardKeyForYearMonth(yearMonth);
    final List<LocalDate> monthDates = <LocalDate>[
      for (final LocalDate d in completionsByDate.keys)
        if (d.toYearMonth() == yearMonth &&
            (completionsByDate[d]?.isNotEmpty ?? false))
          d,
    ]..sort();

    if (monthDates.isEmpty) {
      return _storage.delete(key: shardKey);
    }

    final Map<String, Object?> daysPayload = <String, Object?>{};
    for (final LocalDate date in monthDates) {
      final List<String> sortedIds = completionsByDate[date]!.toList()..sort();
      daysPayload[date.toIsoDate()] = sortedIds;
    }

    return _storage.writeJson(
      key: shardKey,
      schemaVersion: kHabitSchemaVersion,
      payload: <String, Object?>{'month': yearMonth, 'days': daysPayload},
    );
  }

  Future<Result<void>> _writeSkips({
    required LocalDate? date,
    required Set<String> habitIds,
  }) {
    if (date == null || habitIds.isEmpty) {
      return _storage.delete(key: kSkipsStorageKey);
    }
    final List<String> sortedIds = habitIds.toList()..sort();
    return _storage.writeJson(
      key: kSkipsStorageKey,
      schemaVersion: kHabitSchemaVersion,
      payload: <String, Object?>{
        'date': date.toIsoDate(),
        'habitIds': sortedIds,
      },
    );
  }

  (LocalDate?, Set<String>) _removeHabitFromSkips({
    required LocalDate? skippedDate,
    required Set<String> skippedHabitIds,
    required String habitId,
  }) {
    if (skippedDate == null || !skippedHabitIds.contains(habitId)) {
      return (skippedDate, skippedHabitIds);
    }
    final Set<String> remaining = <String>{
      for (final String id in skippedHabitIds)
        if (id != habitId) id,
    };
    if (remaining.isEmpty) {
      return (null, const <String>{});
    }
    return (skippedDate, Set<String>.unmodifiable(remaining));
  }

  /// Returns the canonical monthly storage key for a `YYYY-MM` [yearMonth].
  static String completionShardKeyForYearMonth(String yearMonth) {
    return '$kCompletionsShardPrefix${yearMonth.replaceAll('-', '_')}';
  }

  List<Habit>? _decodeHabitsEnvelope(StorageEnvelope envelope) {
    if (envelope.schemaVersion != kHabitSchemaVersion) {
      return null;
    }
    try {
      assertAllowedJsonKeys(
        envelope.payload,
        _habitsPayloadAllowedKeys,
        objectName: 'habits catalog',
      );
    } on FormatException {
      return null;
    }
    final Object? rawHabits = envelope.payload['habits'];
    if (rawHabits is! List<Object?> || rawHabits.length > kMaxHabitsTotal) {
      return null;
    }

    final List<Habit> decoded = <Habit>[];
    final Set<String> seenIds = <String>{};
    for (final Object? rawItem in rawHabits) {
      if (rawItem is! Map<Object?, Object?>) {
        return null;
      }
      final Map<String, Object?> itemMap = <String, Object?>{};
      for (final MapEntry<Object?, Object?> entry in rawItem.entries) {
        final Object? key = entry.key;
        if (key is! String) {
          return null;
        }
        itemMap[key] = entry.value;
      }
      try {
        final Habit habit = Habit.fromJson(itemMap);
        if (!seenIds.add(habit.id)) {
          return null;
        }
        decoded.add(habit);
      } on FormatException {
        return null;
      }
    }
    return decoded;
  }

  HabitSettings? _decodeSettingsEnvelope(StorageEnvelope envelope) {
    if (envelope.schemaVersion != kHabitSchemaVersion) {
      return null;
    }
    try {
      return HabitSettings.fromJson(envelope.payload);
    } on FormatException {
      return null;
    }
  }

  (LocalDate, Set<String>)? _decodeSkipsEnvelope(StorageEnvelope envelope) {
    if (envelope.schemaVersion != kHabitSchemaVersion) {
      return null;
    }
    try {
      assertAllowedJsonKeys(
        envelope.payload,
        _skipsPayloadAllowedKeys,
        objectName: 'daily skips',
      );
    } on FormatException {
      return null;
    }
    if (envelope.payload case {
      'date': final String rawDate,
      'habitIds': final List<Object?> rawIds,
    }) {
      final LocalDate? date = LocalDate.tryParse(rawDate);
      if (date == null || date.year < kMinCompletionYear) {
        return null;
      }
      if (rawIds.isEmpty || rawIds.length > kMaxHabitsTotal) {
        return null;
      }
      final Set<String> ids = <String>{};
      for (final Object? rawId in rawIds) {
        if (rawId is! String || !HabitValidator.isValidHabitId(rawId)) {
          return null;
        }
        if (!ids.add(rawId)) {
          return null;
        }
      }
      return (date, Set<String>.unmodifiable(ids));
    }
    return null;
  }

  Map<LocalDate, Set<String>>? _decodeCompletionShard({
    required StorageEnvelope envelope,
    required String expectedMonth,
  }) {
    if (envelope.schemaVersion != kHabitSchemaVersion) {
      return null;
    }
    try {
      assertAllowedJsonKeys(
        envelope.payload,
        _completionShardAllowedKeys,
        objectName: 'completion shard',
      );
    } on FormatException {
      return null;
    }
    if (envelope.payload
        case {
          'month': final String month,
          'days': final Map<Object?, Object?> rawDays,
        }
        when month == expectedMonth && rawDays.length <= 31) {
      final Map<LocalDate, Set<String>> parsedDays = <LocalDate, Set<String>>{};
      final String requiredPrefix = '$expectedMonth-';

      for (final MapEntry<Object?, Object?> entry in rawDays.entries) {
        final Object? rawDateKey = entry.key;
        final Object? rawIds = entry.value;
        if (rawDateKey is! String || !rawDateKey.startsWith(requiredPrefix)) {
          return null;
        }
        final LocalDate? date = LocalDate.tryParse(rawDateKey);
        if (date == null || date.toYearMonth() != expectedMonth) {
          return null;
        }
        if (rawIds is! List<Object?> ||
            rawIds.isEmpty ||
            rawIds.length > kMaxHabitsTotal) {
          return null;
        }
        final Set<String> ids = <String>{};
        for (final Object? rawId in rawIds) {
          if (rawId is! String || !HabitValidator.isValidHabitId(rawId)) {
            return null;
          }
          if (!ids.add(rawId)) {
            return null;
          }
        }
        parsedDays[date] = Set<String>.unmodifiable(ids);
      }
      return parsedDays;
    }
    return null;
  }

  int _nextActiveSortOrder(List<Habit> habits) {
    int maxOrder = -1;
    for (final Habit h in habits) {
      if (!h.isArchived && h.sortOrder > maxOrder) {
        maxOrder = h.sortOrder;
      }
    }
    return maxOrder + 1;
  }

  String _generateUniqueHabitId(List<Habit> existing) {
    final Set<String> existingIds = <String>{
      for (final Habit h in existing) h.id,
    };
    for (int attempt = 0; attempt < 16; attempt++) {
      final String candidate = _idGenerator != null
          ? _idGenerator()
          : _defaultGenerateId();
      if (HabitValidator.isValidHabitId(candidate) &&
          !existingIds.contains(candidate)) {
        return candidate;
      }
    }
    return _defaultGenerateId();
  }

  String _defaultGenerateId() {
    final String millisBase36 = _clock()
        .toUtc()
        .millisecondsSinceEpoch
        .toRadixString(36);
    final int randBits = _random.nextInt(0x100000000);
    final String hexSuffix = randBits.toRadixString(16).padLeft(8, '0');
    return 'hab_${millisBase36}_$hexSuffix';
  }

  List<Habit> _sortHabits(List<Habit> habits) {
    final List<Habit> sorted = List<Habit>.of(habits);
    sorted.sort((Habit a, Habit b) {
      final int orderDiff = a.sortOrder.compareTo(b.sortOrder);
      if (orderDiff != 0) {
        return orderDiff;
      }
      final int createdDiff = a.createdAt.compareTo(b.createdAt);
      if (createdDiff != 0) {
        return createdDiff;
      }
      return a.id.compareTo(b.id);
    });
    return List<Habit>.unmodifiable(sorted);
  }

  HabitStoreSnapshot _emitSnapshot({
    required StorageHealthState health,
    required List<Habit> habits,
    required Map<LocalDate, Set<String>> completionsByDate,
    required HabitSettings settings,
    LocalDate? skippedDate,
    Set<String> skippedHabitIds = const <String>{},
    AppException? loadError,
  }) {
    final Set<String> immutableSkips = skippedHabitIds.isEmpty
        ? const <String>{}
        : Set<String>.unmodifiable(skippedHabitIds);
    final HabitStoreSnapshot next = HabitStoreSnapshot(
      health: health,
      habits: List<Habit>.unmodifiable(habits),
      completionsByDate: Map<LocalDate, Set<String>>.unmodifiable(
        completionsByDate,
      ),
      settings: settings,
      skippedDate: immutableSkips.isEmpty ? null : skippedDate,
      skippedHabitIds: immutableSkips,
      loadError: loadError,
    );
    if (!_isDisposed) {
      _snapshot.value = next;
    }
    return next;
  }

  bool _isCorruptedError(Exception error) =>
      error is StorageException && error.kind == StorageFailureKind.corrupted;

  AppException _mapWriteError(Object error) {
    if (error is AppException) {
      return error;
    }
    if (error is StorageException &&
        error.kind == StorageFailureKind.capacityExceeded) {
      return AppException.fromCode(DomainErrorCode.storageCapacityExceeded);
    }
    return AppException.fromCode(DomainErrorCode.storageWriteFailed);
  }

  Future<Result<T>> _enqueue<T>(Future<Result<T>> Function() operation) {
    if (_isDisposed) {
      return Future<Result<T>>.value(
        Result<T>.error(
          AppException.fromCode(DomainErrorCode.storageReadFailed),
        ),
      );
    }
    final Completer<Result<T>> completer = Completer<Result<T>>();
    // Catch all throwables (including non-Exception Error) so the FIFO queue
    // can never become permanently poisoned.
    _opQueueTail = _opQueueTail.then((_) async {
      if (_isDisposed) {
        completer.complete(
          Result<T>.error(
            AppException.fromCode(DomainErrorCode.storageReadFailed),
          ),
        );
        return;
      }
      try {
        final Result<T> result = await operation();
        completer.complete(result);
      } on Object catch (error) {
        completer.complete(Result<T>.error(_mapWriteError(error)));
      }
    });
    return completer.future;
  }
}
