import 'package:flutter/foundation.dart';

import '../../domain/errors/domain_error.dart';
import '../../domain/logic/habit_validator.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/habit_settings.dart';
import '../../domain/models/habit_today_status.dart';
import '../../domain/models/local_date.dart';
import '../../utils/json_validation.dart';
import '../../utils/result.dart';
import 'habit_repository.dart';

/// Deterministic in-memory [HabitRepository] test double supporting seeded
/// habits, simulated errors, and corrupted-storage states.
final class FakeHabitRepository implements HabitRepository {
  /// Creates a [FakeHabitRepository] optionally seeded with initial state.
  FakeHabitRepository({
    List<Habit> initialHabits = const <Habit>[],
    Map<LocalDate, Set<String>> initialCompletions =
        const <LocalDate, Set<String>>{},
    HabitSettings initialSettings = const HabitSettings.defaults(),
    LocalDate? initialSkippedDate,
    Set<String> initialSkippedHabitIds = const <String>{},
    StorageHealthState initialHealth = const StorageHealthReady(),
    AppException? initialLoadError,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _snapshot = ValueNotifier<HabitStoreSnapshot>(
         HabitStoreSnapshot(
           health: initialHealth,
           habits: _sort(initialHabits),
           completionsByDate: Map<LocalDate, Set<String>>.unmodifiable(
             <LocalDate, Set<String>>{
               for (final MapEntry<LocalDate, Set<String>> e
                   in initialCompletions.entries)
                 e.key: Set<String>.unmodifiable(e.value),
             },
           ),
           settings: initialSettings,
           skippedDate: initialSkippedHabitIds.isEmpty
               ? null
               : initialSkippedDate,
           skippedHabitIds: initialSkippedHabitIds.isEmpty
               ? const <String>{}
               : Set<String>.unmodifiable(initialSkippedHabitIds),
           loadError: initialLoadError,
         ),
       );

  final DateTime Function() _clock;
  final ValueNotifier<HabitStoreSnapshot> _snapshot;
  int _idCounter = 1;
  bool _isDisposed = false;

  /// Optional one-shot error code injected on the next repository call.
  DomainErrorCode? nextErrorCode;

  /// Number of times [load] or [retryLoad] has been invoked.
  int loadCallCount = 0;

  /// Number of times [reload] has been invoked.
  int reloadCallCount = 0;

  /// Optional test hook invoked during [reload] to simulate out-of-band
  /// persistence updates.
  Future<void> Function()? onReload;

  /// Number of times [resetCorruptedStorage] has been invoked.
  int resetCorruptedCallCount = 0;

  @override
  ValueListenable<HabitStoreSnapshot> get snapshot => _snapshot;

  /// Forces the repository into [StorageHealthCorrupted] for recovery tests.
  void simulateCorrupted({
    List<String> corruptedKeys = const <String>['dh_v1_habits'],
  }) {
    if (_isDisposed) {
      return;
    }
    final HabitStoreSnapshot current = _snapshot.value;
    _snapshot.value = HabitStoreSnapshot(
      health: StorageHealthCorrupted(corruptedKeys: corruptedKeys),
      habits: current.habits,
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
    );
  }

  /// Forces the repository into [StorageHealthLoading] for skeleton tests.
  void simulateLoading() {
    if (_isDisposed) {
      return;
    }
    final HabitStoreSnapshot current = _snapshot.value;
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthLoading(),
      habits: current.habits,
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
    );
  }

  AppException? _consumeInjectedError() {
    final DomainErrorCode? code = nextErrorCode;
    if (code == null) {
      return null;
    }
    nextErrorCode = null;
    return AppException.fromCode(code);
  }

  @override
  Future<Result<HabitStoreSnapshot>> load() async {
    loadCallCount += 1;
    if (_isDisposed) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageReadFailed),
      );
    }
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      final HabitStoreSnapshot current = _snapshot.value;
      _snapshot.value = HabitStoreSnapshot(
        health: current.health,
        habits: current.habits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
        loadError: injected,
      );
      return Result<HabitStoreSnapshot>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
    final HabitStoreSnapshot current = _snapshot.value;
    if (current.health is StorageHealthLoading || current.loadError != null) {
      _snapshot.value = HabitStoreSnapshot(
        health: const StorageHealthReady(),
        habits: current.habits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
      );
    }
    return Result<HabitStoreSnapshot>.ok(_snapshot.value);
  }

  @override
  Future<Result<HabitStoreSnapshot>> reload() async {
    reloadCallCount += 1;
    if (_isDisposed) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageReadFailed),
      );
    }
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      if (_snapshot.value.health is! StorageHealthReady) {
        final HabitStoreSnapshot current = _snapshot.value;
        _snapshot.value = HabitStoreSnapshot(
          health: current.health,
          habits: current.habits,
          completionsByDate: current.completionsByDate,
          settings: current.settings,
          skippedDate: current.skippedDate,
          skippedHabitIds: current.skippedHabitIds,
          loadError: injected,
        );
      }
      return Result<HabitStoreSnapshot>.error(injected);
    }
    if (onReload != null) {
      await onReload!();
    }
    if (_isDisposed) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageReadFailed),
      );
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
    final HabitStoreSnapshot current = _snapshot.value;
    if (current.health is StorageHealthLoading || current.loadError != null) {
      _snapshot.value = HabitStoreSnapshot(
        health: const StorageHealthReady(),
        habits: current.habits,
        completionsByDate: current.completionsByDate,
        settings: current.settings,
        skippedDate: current.skippedDate,
        skippedHabitIds: current.skippedHabitIds,
      );
    }
    return Result<HabitStoreSnapshot>.ok(_snapshot.value);
  }

  @override
  Future<Result<HabitStoreSnapshot>> retryLoad() => load();

  @override
  Future<Result<HabitStoreSnapshot>> resetCorruptedStorage() async {
    resetCorruptedCallCount += 1;
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<HabitStoreSnapshot>.error(injected);
    }
    _snapshot.value = const HabitStoreSnapshot(
      health: StorageHealthReady(),
      habits: <Habit>[],
      completionsByDate: <LocalDate, Set<String>>{},
      settings: HabitSettings.defaults(),
    );
    return Result<HabitStoreSnapshot>.ok(_snapshot.value);
  }

  @override
  Future<Result<Habit>> createHabit(HabitDraft draft) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<Habit>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<Habit>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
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
    int maxOrder = -1;
    for (final Habit h in current.habits) {
      if (!h.isArchived && h.sortOrder > maxOrder) {
        maxOrder = h.sortOrder;
      }
    }
    final Habit created = Habit(
      id: 'hab_fake_${_idCounter++}',
      title: HabitValidator.normalizeTitle(draft.title),
      note: HabitValidator.normalizeNote(draft.note),
      icon: draft.icon,
      color: draft.color,
      schedule: draft.schedule.frequency == HabitFrequency.daily
          ? const HabitSchedule.daily()
          : HabitSchedule.specificWeekdays(draft.schedule.sortedWeekdays),
      reminder: draft.reminder,
      sortOrder: maxOrder + 1,
      isArchived: false,
      createdAt: nowUtc,
      updatedAt: nowUtc,
      archivedAt: null,
    );
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: _sort(<Habit>[...current.habits, created]),
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
    );
    return Result<Habit>.ok(created);
  }

  @override
  Future<Result<Habit>> updateHabit({
    required String habitId,
    required HabitDraft draft,
  }) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<Habit>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<Habit>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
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
    final LocalDate today = LocalDate.today(_clock);
    final (LocalDate? nextSkippedDate, Set<String> nextSkippedIds) =
        current.skippedDate == today &&
            current.skippedHabitIds.contains(habitId) &&
            !updated.schedule.isScheduledOn(today)
        ? _removeHabitFromSkips(
            skippedDate: current.skippedDate,
            skippedHabitIds: current.skippedHabitIds,
            habitId: habitId,
          )
        : (current.skippedDate, current.skippedHabitIds);
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: _sort(<Habit>[
        for (final Habit h in current.habits) h.id == habitId ? updated : h,
      ]),
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: nextSkippedDate,
      skippedHabitIds: nextSkippedIds,
    );
    return Result<Habit>.ok(updated);
  }

  @override
  Future<Result<Habit>> archiveHabit(String habitId) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<Habit>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<Habit>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
    final HabitStoreSnapshot current = _snapshot.value;
    final Habit? existing = current.habitById(habitId);
    if (existing == null) {
      return Result<Habit>.error(
        AppException.fromCode(DomainErrorCode.habitNotFound),
      );
    }
    final DateTime nowUtc = _clock().toUtc();
    final Habit archived = existing.copyWith(
      isArchived: true,
      archivedAt: nowUtc,
      updatedAt: nowUtc,
    );
    final (
      LocalDate? nextSkippedDate,
      Set<String> nextSkippedIds,
    ) = _removeHabitFromSkips(
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
      habitId: habitId,
    );
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: _sort(<Habit>[
        for (final Habit h in current.habits) h.id == habitId ? archived : h,
      ]),
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: nextSkippedDate,
      skippedHabitIds: nextSkippedIds,
    );
    return Result<Habit>.ok(archived);
  }

  @override
  Future<Result<Habit>> unarchiveHabit(String habitId) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<Habit>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<Habit>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
    final HabitStoreSnapshot current = _snapshot.value;
    final Habit? existing = current.habitById(habitId);
    if (existing == null) {
      return Result<Habit>.error(
        AppException.fromCode(DomainErrorCode.habitNotFound),
      );
    }
    final DateTime nowUtc = _clock().toUtc();
    int maxOrder = -1;
    for (final Habit h in current.habits) {
      if (!h.isArchived && h.sortOrder > maxOrder) {
        maxOrder = h.sortOrder;
      }
    }
    final Habit restored = existing.copyWith(
      isArchived: false,
      archivedAt: null,
      sortOrder: maxOrder + 1,
      updatedAt: nowUtc,
    );
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: _sort(<Habit>[
        for (final Habit h in current.habits) h.id == habitId ? restored : h,
      ]),
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
    );
    return Result<Habit>.ok(restored);
  }

  @override
  Future<Result<void>> deleteHabit(String habitId) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<void>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
    final HabitStoreSnapshot current = _snapshot.value;
    if (current.habitById(habitId) == null) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.habitNotFound),
      );
    }
    final Map<LocalDate, Set<String>> updatedCompletions =
        <LocalDate, Set<String>>{};
    for (final MapEntry<LocalDate, Set<String>> entry
        in current.completionsByDate.entries) {
      final Set<String> remaining = <String>{
        for (final String id in entry.value)
          if (id != habitId) id,
      };
      if (remaining.isNotEmpty) {
        updatedCompletions[entry.key] = Set<String>.unmodifiable(remaining);
      }
    }
    final (
      LocalDate? nextSkippedDate,
      Set<String> nextSkippedIds,
    ) = _removeHabitFromSkips(
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
      habitId: habitId,
    );
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: _sort(<Habit>[
        for (final Habit h in current.habits)
          if (h.id != habitId) h,
      ]),
      completionsByDate: Map<LocalDate, Set<String>>.unmodifiable(
        updatedCompletions,
      ),
      settings: current.settings,
      skippedDate: nextSkippedDate,
      skippedHabitIds: nextSkippedIds,
    );
    return const Result<void>.ok(null);
  }

  @override
  Future<Result<List<Habit>>> reorderActiveHabits(
    List<String> orderedActiveHabitIds,
  ) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<List<Habit>>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<List<Habit>>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
    final HabitStoreSnapshot current = _snapshot.value;
    final Result<void> validation = HabitValidator.validateReorderIds(
      orderedActiveHabitIds: orderedActiveHabitIds,
      activeHabits: current.activeHabits,
    );
    if (validation case Error<void>(:final Exception error)) {
      return Result<List<Habit>>.error(error);
    }
    final Map<String, int> indexMap = <String, int>{
      for (int i = 0; i < orderedActiveHabitIds.length; i++)
        orderedActiveHabitIds[i]: i,
    };
    final DateTime nowUtc = _clock().toUtc();
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: _sort(<Habit>[
        for (final Habit h in current.habits)
          if (indexMap.containsKey(h.id))
            h.copyWith(sortOrder: indexMap[h.id], updatedAt: nowUtc)
          else
            h,
      ]),
      completionsByDate: current.completionsByDate,
      settings: current.settings,
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
    );
    return Result<List<Habit>>.ok(_snapshot.value.activeHabits);
  }

  @override
  Future<Result<bool>> toggleCompletion({
    required String habitId,
    required LocalDate date,
  }) {
    final bool isCurrentlyDone = _snapshot.value.isCompleted(habitId, date);
    return setCompletion(
      habitId: habitId,
      date: date,
      isCompleted: !isCurrentlyDone,
    );
  }

  @override
  Future<Result<bool>> setCompletion({
    required String habitId,
    required LocalDate date,
    required bool isCompleted,
  }) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<bool>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<bool>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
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
    final Result<void> dateValidation = HabitValidator.validateCompletionDate(
      date: date,
      today: LocalDate.today(_clock),
    );
    if (dateValidation case Error<void>(:final Exception error)) {
      return Result<bool>.error(error);
    }
    final Map<LocalDate, Set<String>> updated = Map<LocalDate, Set<String>>.of(
      current.completionsByDate,
    );
    final Set<String> daySet = Set<String>.of(
      updated[date] ?? const <String>{},
    );
    if (isCompleted) {
      daySet.add(habitId);
      updated[date] = Set<String>.unmodifiable(daySet);
    } else {
      daySet.remove(habitId);
      if (daySet.isEmpty) {
        updated.remove(date);
      } else {
        updated[date] = Set<String>.unmodifiable(daySet);
      }
    }
    final (
      LocalDate? nextSkippedDate,
      Set<String> nextSkippedIds,
    ) = isCompleted && current.skippedDate == date
        ? _removeHabitFromSkips(
            skippedDate: current.skippedDate,
            skippedHabitIds: current.skippedHabitIds,
            habitId: habitId,
          )
        : (current.skippedDate, current.skippedHabitIds);
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: current.habits,
      completionsByDate: Map<LocalDate, Set<String>>.unmodifiable(updated),
      settings: current.settings,
      skippedDate: nextSkippedDate,
      skippedHabitIds: nextSkippedIds,
    );
    return Result<bool>.ok(isCompleted);
  }

  @override
  Future<Result<HabitTodayStatus>> setHabitDayStatus({
    required String habitId,
    required LocalDate date,
    required HabitTodayStatus status,
  }) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<HabitTodayStatus>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<HabitTodayStatus>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
    }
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
        final Result<bool> result = await setCompletion(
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
        final Result<void> dateValidation =
            HabitValidator.validateCompletionDate(date: date, today: today);
        if (dateValidation case Error<void>(:final Exception error)) {
          return Result<HabitTodayStatus>.error(error);
        }
        final Map<LocalDate, Set<String>> updated =
            Map<LocalDate, Set<String>>.of(current.completionsByDate);
        final Set<String> daySet = Set<String>.of(
          updated[date] ?? const <String>{},
        )..remove(habitId);
        if (daySet.isEmpty) {
          updated.remove(date);
        } else {
          updated[date] = Set<String>.unmodifiable(daySet);
        }
        final (
          LocalDate? nextSkippedDate,
          Set<String> nextSkippedIds,
        ) = current.skippedDate == date
            ? _removeHabitFromSkips(
                skippedDate: current.skippedDate,
                skippedHabitIds: current.skippedHabitIds,
                habitId: habitId,
              )
            : (current.skippedDate, current.skippedHabitIds);
        _snapshot.value = HabitStoreSnapshot(
          health: const StorageHealthReady(),
          habits: current.habits,
          completionsByDate: Map<LocalDate, Set<String>>.unmodifiable(updated),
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
        final Map<LocalDate, Set<String>> updated =
            Map<LocalDate, Set<String>>.of(current.completionsByDate);
        final Set<String> daySet = Set<String>.of(
          updated[date] ?? const <String>{},
        )..remove(habitId);
        if (daySet.isEmpty) {
          updated.remove(date);
        } else {
          updated[date] = Set<String>.unmodifiable(daySet);
        }
        final Set<String> nextSkippedIds = current.skippedDate == today
            ? Set<String>.unmodifiable(<String>{
                ...current.skippedHabitIds,
                habitId,
              })
            : Set<String>.unmodifiable(<String>{habitId});
        _snapshot.value = HabitStoreSnapshot(
          health: const StorageHealthReady(),
          habits: current.habits,
          completionsByDate: Map<LocalDate, Set<String>>.unmodifiable(updated),
          settings: current.settings,
          skippedDate: today,
          skippedHabitIds: nextSkippedIds,
        );
        return const Result<HabitTodayStatus>.ok(HabitTodayStatus.skipped);
    }
  }

  @override
  Future<Result<HabitSettings>> updateSettings(HabitSettings settings) async {
    final AppException? injected = _consumeInjectedError();
    if (injected != null) {
      return Result<HabitSettings>.error(injected);
    }
    if (_snapshot.value.health is StorageHealthCorrupted) {
      return Result<HabitSettings>.error(
        AppException.fromCode(DomainErrorCode.storageCorrupted),
      );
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
    final HabitStoreSnapshot current = _snapshot.value;
    _snapshot.value = HabitStoreSnapshot(
      health: const StorageHealthReady(),
      habits: current.habits,
      completionsByDate: current.completionsByDate,
      settings: settings,
      skippedDate: current.skippedDate,
      skippedHabitIds: current.skippedHabitIds,
    );
    return Result<HabitSettings>.ok(settings);
  }

  static (LocalDate?, Set<String>) _removeHabitFromSkips({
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

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    _snapshot.dispose();
  }

  static List<Habit> _sort(List<Habit> habits) {
    final List<Habit> copy = List<Habit>.of(habits);
    copy.sort((Habit a, Habit b) {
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
    return List<Habit>.unmodifiable(copy);
  }
}
