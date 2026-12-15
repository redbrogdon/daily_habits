import 'package:flutter/foundation.dart';

import '../../domain/errors/domain_error.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/habit_settings.dart';
import '../../domain/models/habit_today_status.dart';
import '../../domain/models/local_date.dart';
import '../../utils/result.dart';

/// Persistence health status for non-destructive corruption handling.
sealed class StorageHealthState {
  /// Creates a [StorageHealthState].
  const StorageHealthState();
}

/// Initial loading state before on-device shards have been hydrated.
final class const StorageHealthLoading() extends StorageHealthState {
  /// Creates a [StorageHealthLoading] state.
  this;
}

/// Healthy ready state permitting normal reads and writes.
final class const StorageHealthReady() extends StorageHealthState {
  /// Creates a [StorageHealthReady] state.
  this;
}

/// Non-destructive corruption isolation state blocking normal writes until the
/// user retries loading or confirms a quarantined reset.
final class const StorageHealthCorrupted({
  /// Internal list of storage keys that failed validation (never shown raw).
  required final List<String> corruptedKeys,
}) extends StorageHealthState {
  /// Creates a [StorageHealthCorrupted] state.
  this;
}

/// Immutable atomic snapshot exposed reactively by [HabitRepository].
final class const HabitStoreSnapshot({
  /// Current storage health status.
  required final StorageHealthState health,

  /// All habits ordered by `sortOrder` ascending, then `createdAt` ascending.
  required final List<Habit> habits,

  /// Map from local calendar date to unmodifiable set of completed habit IDs.
  required final Map<LocalDate, Set<String>> completionsByDate,

  /// Persisted device-local settings metadata.
  required final HabitSettings settings,

  /// Local calendar date for which [skippedHabitIds] applies, or `null` when
  /// no daily skips are stored.
  final LocalDate? skippedDate,

  /// Unmodifiable set of habit IDs explicitly skipped on [skippedDate].
  final Set<String> skippedHabitIds = const <String>{},

  /// Latest retryable read-load error (`STORAGE_READ_FAILED`), or `null`.
  final AppException? loadError,
}) {
  /// Creates a [HabitStoreSnapshot].
  this;

  /// Initial empty loading snapshot before `load()` finishes.
  factory HabitStoreSnapshot.loading() => const HabitStoreSnapshot(
    health: StorageHealthLoading(),
    habits: <Habit>[],
    completionsByDate: <LocalDate, Set<String>>{},
    settings: HabitSettings.defaults(),
  );

  /// Active (non-archived) habits ordered by `sortOrder` ascending.
  List<Habit> get activeHabits =>
      List<Habit>.unmodifiable(habits.where((Habit h) => !h.isArchived));

  /// Archived habits ordered by `archivedAt` descending (most recent first).
  List<Habit> get archivedHabits {
    final List<Habit> archived = habits
        .where((Habit h) => h.isArchived)
        .toList();
    archived.sort((Habit a, Habit b) {
      final DateTime aTime = a.archivedAt ?? a.updatedAt;
      final DateTime bTime = b.archivedAt ?? b.updatedAt;
      return bTime.compareTo(aTime);
    });
    return List<Habit>.unmodifiable(archived);
  }

  /// Looks up a habit by [habitId], returning `null` if not present.
  Habit? habitById(String habitId) {
    for (final Habit habit in habits) {
      if (habit.id == habitId) {
        return habit;
      }
    }
    return null;
  }

  /// Whether [habitId] has a recorded completion on [date].
  bool isCompleted(String habitId, LocalDate date) =>
      completionsByDate[date]?.contains(habitId) ?? false;

  /// Whether [habitId] is explicitly skipped on [date] (and not completed).
  ///
  /// Automatically returns `false` when `skippedDate != date` (midnight
  /// rollover / timezone skew) or when [habitId] is completed on [date].
  bool isSkippedOn(String habitId, LocalDate date) =>
      skippedDate == date &&
      skippedHabitIds.contains(habitId) &&
      !isCompleted(habitId, date);

  /// Unmodifiable set of habit IDs effectively skipped on [date].
  ///
  /// Returns an empty set whenever `skippedDate != date` and excludes any ID
  /// that also has a recorded completion on [date].
  Set<String> skippedHabitIdsOn(LocalDate date) {
    if (skippedDate != date || skippedHabitIds.isEmpty) {
      return const <String>{};
    }
    final Set<String>? completed = completionsByDate[date];
    if (completed == null || completed.isEmpty) {
      return skippedHabitIds;
    }
    return Set<String>.unmodifiable(<String>{
      for (final String id in skippedHabitIds)
        if (!completed.contains(id)) id,
    });
  }

  /// Mutually exclusive status for [habitId] on [date]
  /// (`completed` > `skipped` > `pending`).
  HabitTodayStatus statusOn(String habitId, LocalDate date) {
    if (isCompleted(habitId, date)) {
      return HabitTodayStatus.completed;
    }
    if (isSkippedOn(habitId, date)) {
      return HabitTodayStatus.skipped;
    }
    return HabitTodayStatus.pending;
  }

  /// All recorded completion dates for [habitId] across all loaded shards.
  Set<LocalDate> completedDatesForHabit(String habitId) {
    final Set<LocalDate> result = <LocalDate>{};
    for (final MapEntry<LocalDate, Set<String>> entry
        in completionsByDate.entries) {
      if (entry.value.contains(habitId)) {
        result.add(entry.key);
      }
    }
    return Set<LocalDate>.unmodifiable(result);
  }
}

/// Single-source-of-truth on-device repository for habits, monthly completion
/// shards, and settings metadata.
abstract interface class HabitRepository {
  /// Observable reactive snapshot updated atomically on every load/mutation.
  ValueListenable<HabitStoreSnapshot> get snapshot;

  /// Loads `dh_v1_habits`, `dh_v1_settings`, and all `dh_v1_completions_*`
  /// shards. Idempotent; never overwrites corrupted keys.
  Future<Result<HabitStoreSnapshot>> load();

  /// Silently re-reads on-device storage to pick up out-of-band mutations
  /// (such as background notification action completions) without emitting
  /// [StorageHealthLoading].
  Future<Result<HabitStoreSnapshot>> reload();

  /// Explicitly retries loading storage after [StorageHealthCorrupted] or a
  /// transient read failure.
  Future<Result<HabitStoreSnapshot>> retryLoad();

  /// Quarantines corrupted raw entries into `dh_corrupt_backup_*` keys
  /// (retaining latest 3 backups), clears corrupted primary keys, and restores
  /// ready state. MUST only be invoked after explicit user confirmation.
  Future<Result<HabitStoreSnapshot>> resetCorruptedStorage();

  /// Validates and persists a new active [Habit] appended at the end of
  /// `sortOrder`.
  Future<Result<Habit>> createHabit(HabitDraft draft);

  /// Validates and persists updates to an existing habit (`title`, `note`,
  /// `icon`, `color`, `schedule`, `reminder`). Preserves `id`, `sortOrder`,
  /// and `createdAt`.
  Future<Result<Habit>> updateHabit({
    required String habitId,
    required HabitDraft draft,
  });

  /// Sets `isArchived = true` and records `archivedAt = clock().toUtc()`.
  Future<Result<Habit>> archiveHabit(String habitId);

  /// Sets `isArchived = false`, clears `archivedAt`, and appends to active
  /// `sortOrder`.
  Future<Result<Habit>> unarchiveHabit(String habitId);

  /// Permanently removes [habitId] from `dh_v1_habits` AND scrubs [habitId]
  /// from every monthly completion shard containing it.
  Future<Result<void>> deleteHabit(String habitId);

  /// Reassigns contiguous `0..n-1` `sortOrder` values for all active habits
  /// matching [orderedActiveHabitIds]. Validates exact set equality with
  /// current active IDs.
  Future<Result<List<Habit>>> reorderActiveHabits(
    List<String> orderedActiveHabitIds,
  );

  /// Toggles completion for [habitId] on [date] and returns the new
  /// `isCompleted` boolean (`true` = now completed, `false` = now unchecked).
  Future<Result<bool>> toggleCompletion({
    required String habitId,
    required LocalDate date,
  });

  /// Explicitly sets completion state for [habitId] on [date] (used for
  /// idempotent Undo actions after check-in/uncheck).
  ///
  /// When [isCompleted] is `true`, atomically clears any skip recorded for
  /// [habitId] on [date].
  Future<Result<bool>> setCompletion({
    required String habitId,
    required LocalDate date,
    required bool isCompleted,
  });

  /// Atomically transitions [habitId] on [date] to mutually exclusive [status].
  ///
  /// - [HabitTodayStatus.completed]: records completion on [date] and clears
  ///   any skip for [habitId] on [date]. Permitted on any non-future date
  ///   (`date <= today`, `year >= 2000`) for active habits (including bonus
  ///   unscheduled check-ins).
  /// - [HabitTodayStatus.pending]: removes both completion and skip for
  ///   [habitId] on [date]. Permitted on any non-future date for active habits.
  /// - [HabitTodayStatus.skipped]: records skip for [habitId] on [date] in
  ///   `dh_v1_skips` and removes any completion for [habitId] on [date].
  ///   Strictly restricted to `date == today` and active habits scheduled on
  ///   [date]; rejects past/future dates with
  ///   [DomainErrorCode.validationSkipDateNotToday] and unscheduled habits with
  ///   [DomainErrorCode.habitUnscheduledSkipDisallowed].
  ///
  /// Idempotent: requesting the current effective status returns `Ok(status)`
  /// without unnecessary disk writes.
  Future<Result<HabitTodayStatus>> setHabitDayStatus({
    required String habitId,
    required LocalDate date,
    required HabitTodayStatus status,
  });

  /// Persists updated device-local settings (`lastKnownTimezone`, permission
  /// prompt flag).
  Future<Result<HabitSettings>> updateSettings(HabitSettings settings);

  /// Releases internal [ValueNotifier] resources.
  void dispose();
}
