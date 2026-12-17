import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../data/services/unsupported_reminder_notification_service.dart';
import '../../../domain/errors/domain_error.dart';
import '../../../domain/logic/streak_calculator.dart';
import '../../../domain/models/daily_progress_summary.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_streak_summary.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';

/// Immutable UI presentation model for a single habit row on Today (`/`).
final class const TodayHabitItem({
  /// Underlying habit entity.
  required final Habit habit,

  /// Mutually exclusive status for [habit] on today's local calendar date.
  required final HabitTodayStatus todayStatus,

  /// Whether [habit] is scheduled for today's ISO weekday.
  required final bool isScheduledToday,

  /// Deterministic streak and 7-day status summary ending today.
  required final HabitStreakSummary streakSummary,
}) {
  /// Creates a [TodayHabitItem].
  this;

  /// Whether [habit] is marked completed on today's local calendar date.
  bool get isCompletedToday => todayStatus == HabitTodayStatus.completed;

  /// Whether [habit] is explicitly skipped on today's local calendar date.
  bool get isSkippedToday => todayStatus == HabitTodayStatus.skipped;
}

/// ViewModel powering the Today Checklist (`/`) screen.
final class TodayViewModel extends ChangeNotifier {
  /// Creates a [TodayViewModel] observing [_habitRepository].
  TodayViewModel({
    required this._habitRepository,
    required this._reminderService,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _today = LocalDate.today(clock),
       _remindersSupported =
           _reminderService is! UnsupportedReminderNotificationService {
    retryLoadCommand = Command0<HabitStoreSnapshot>(_performRetryLoad);
    resetCorruptedStorageCommand = Command0<HabitStoreSnapshot>(
      _performResetCorruptedStorage,
    );
    retryLoadCommand.addListener(_onCommandChanged);
    resetCorruptedStorageCommand.addListener(_onCommandChanged);
    _habitRepository.snapshot.addListener(_onSnapshotChanged);
    unawaited(_loadReminderSupport());
  }

  final HabitRepository _habitRepository;
  final ReminderNotificationService _reminderService;
  final DateTime Function() _clock;

  /// Command retrying initial or failed storage hydration.
  late final Command0<HabitStoreSnapshot> retryLoadCommand;

  /// Command quarantining corrupted storage and reconciling OS reminders.
  late final Command0<HabitStoreSnapshot> resetCorruptedStorageCommand;

  LocalDate _today;
  bool _remindersSupported;
  bool _unscheduledExpanded = false;
  bool _isReorderControlsVisible = false;
  String _lastReorderAnnouncement = '';
  bool _disposed = false;

  /// Current local calendar date displayed on Today.
  LocalDate get today => _today;

  /// Whether this platform supports local reminder notifications (hides
  /// reminder badges on Web/macOS when `false`).
  bool get remindersSupported => _remindersSupported;

  /// Whether the `"Not scheduled today"` secondary section is expanded.
  bool get unscheduledExpanded => _unscheduledExpanded;

  /// Whether inline `Move up` / `Move down` reorder controls are visible on
  /// scheduled Today cards.
  bool get isReorderControlsVisible =>
      _isReorderControlsVisible && canReorderScheduledToday;

  /// Accessibility announcement text updated after a successful reorder.
  String get lastReorderAnnouncement => _lastReorderAnnouncement;

  /// Whether a storage retry or corruption reset is currently running.
  bool get isRecovering =>
      retryLoadCommand.running || resetCorruptedStorageCommand.running;

  /// Non-null when an initial or retried storage read failed with IO error.
  AppException? get loadError => snapshot.loadError;

  /// Latest reactive persistence snapshot.
  HabitStoreSnapshot get snapshot => _habitRepository.snapshot.value;

  /// Current storage health status.
  StorageHealthState get health => snapshot.health;

  /// Active habits ordered by `sortOrder`.
  List<Habit> get activeHabits => snapshot.activeHabits;

  /// Archived habits ordered by `archivedAt` descending.
  List<Habit> get archivedHabits => snapshot.archivedHabits;

  /// Aggregated scheduled & bonus completion progress for [today].
  DailyProgressSummary get progressSummary => StreakCalculator.summarizeDay(
    habits: activeHabits,
    completedHabitIds: snapshot.completionsByDate[_today] ?? const <String>{},
    date: _today,
  );

  /// Whether at least one active habit is scheduled for [today].
  bool get hasAnyScheduledToday =>
      activeHabits.any((Habit h) => h.schedule.isScheduledOn(_today));

  /// Whether 2+ active habits are scheduled for [today] and can be reordered.
  bool get canReorderScheduledToday {
    int count = 0;
    for (final Habit habit in activeHabits) {
      if (habit.schedule.isScheduledOn(_today)) {
        count += 1;
        if (count > 1) {
          return true;
        }
      }
    }
    return false;
  }

  /// Active habits scheduled for [today], ordered by `sortOrder`.
  List<TodayHabitItem> get scheduledTodayHabits {
    final List<TodayHabitItem> items = <TodayHabitItem>[
      for (final Habit habit in activeHabits)
        if (habit.schedule.isScheduledOn(_today))
          _toItem(habit, isScheduledToday: true),
    ];
    return List<TodayHabitItem>.unmodifiable(items);
  }

  /// Active habits not scheduled for [today], ordered by `sortOrder`.
  List<TodayHabitItem> get unscheduledTodayHabits {
    final List<TodayHabitItem> items = <TodayHabitItem>[
      for (final Habit habit in activeHabits)
        if (!habit.schedule.isScheduledOn(_today))
          _toItem(habit, isScheduledToday: false),
    ];
    return List<TodayHabitItem>.unmodifiable(items);
  }

  /// Updates [today] from the injected clock (used on midnight app resume).
  void refreshDate() {
    if (_disposed) {
      return;
    }
    final LocalDate nextToday = LocalDate.today(_clock);
    if (nextToday != _today) {
      _today = nextToday;
      if (_isReorderControlsVisible && !canReorderScheduledToday) {
        _isReorderControlsVisible = false;
      }
      notifyListeners();
    }
  }

  /// Toggles inline accessible `Move up` / `Move down` controls on Today cards.
  void toggleReorderControls() {
    if (_disposed || !canReorderScheduledToday) {
      return;
    }
    _isReorderControlsVisible = !_isReorderControlsVisible;
    notifyListeners();
  }

  /// Expands or collapses the `"Not scheduled today"` section.
  void toggleUnscheduledExpanded() {
    if (_disposed) {
      return;
    }
    _unscheduledExpanded = !_unscheduledExpanded;
    notifyListeners();
  }

  /// Reorders scheduled today habits via drag-and-drop indices from
  /// `ReorderableListView.onReorderItem` (where [newIndex] is already adjusted
  /// for the removed item at [oldIndex]).
  ///
  /// Maps the reordered scheduled subset back into the exact indices currently
  /// occupied by scheduled habits inside `activeHabits` so unscheduled habits
  /// retain their relative slots.
  Future<Result<List<Habit>>> reorderScheduledToday(
    int oldIndex,
    int newIndex,
  ) async {
    final List<Habit> active = activeHabits;
    final List<int> scheduledSlots = <int>[];
    final List<Habit> scheduled = <Habit>[];
    for (int i = 0; i < active.length; i++) {
      if (active[i].schedule.isScheduledOn(_today)) {
        scheduledSlots.add(i);
        scheduled.add(active[i]);
      }
    }

    if (scheduled.length < 2 ||
        oldIndex < 0 ||
        oldIndex >= scheduled.length ||
        newIndex < 0 ||
        newIndex >= scheduled.length) {
      return Result<List<Habit>>.error(
        AppException.fromCode(DomainErrorCode.validationReorderInvalid),
      );
    }
    if (oldIndex == newIndex) {
      _lastReorderAnnouncement = '';
      return Result<List<Habit>>.ok(active);
    }

    final List<Habit> reorderedScheduled = List<Habit>.of(scheduled);
    final Habit moved = reorderedScheduled.removeAt(oldIndex);
    reorderedScheduled.insert(newIndex, moved);

    return _persistScheduledReorder(
      active: active,
      scheduledSlots: scheduledSlots,
      reorderedScheduled: reorderedScheduled,
      movedHabit: moved,
      targetIndex: newIndex,
    );
  }

  /// Moves scheduled habit [habitId] up (`delta: -1`) or down (`delta: 1`)
  /// within today's scheduled list while preserving unscheduled habits'
  /// relative positions in `activeHabits`.
  Future<Result<List<Habit>>> moveScheduledHabitBy({
    required String habitId,
    required int delta,
  }) async {
    if (delta == 0) {
      return Result<List<Habit>>.error(
        AppException.fromCode(DomainErrorCode.validationReorderInvalid),
      );
    }
    final int currentIndex = scheduledTodayHabits.indexWhere(
      (TodayHabitItem item) => item.habit.id == habitId,
    );
    if (currentIndex < 0) {
      return Result<List<Habit>>.error(
        AppException.fromCode(DomainErrorCode.validationReorderInvalid),
      );
    }
    return reorderScheduledToday(currentIndex, currentIndex + delta);
  }

  /// Toggles completion for [habitId] on [today] and syncs reminder state.
  Future<Result<bool>> toggleHabitToday(String habitId) async {
    final bool wasResolved =
        snapshot.statusOn(habitId, _today) != HabitTodayStatus.pending;
    final Result<bool> result = await _habitRepository.toggleCompletion(
      habitId: habitId,
      date: _today,
    );
    if (result is Ok<bool>) {
      await _syncReminderForTodayIfNeeded(
        habitId: habitId,
        wasResolved: wasResolved,
      );
    }
    return result;
  }

  /// Toggles the explicit skipped state for [habitId] on [today] and syncs
  /// reminder state.
  ///
  /// If currently skipped, returns to [HabitTodayStatus.pending]; otherwise
  /// atomically transitions to [HabitTodayStatus.skipped] (clearing any
  /// completion on [today]).
  Future<Result<HabitTodayStatus>> toggleSkipToday(String habitId) async {
    final HabitTodayStatus currentStatus = snapshot.statusOn(habitId, _today);
    final bool wasResolved = currentStatus != HabitTodayStatus.pending;
    final HabitTodayStatus nextStatus =
        currentStatus == HabitTodayStatus.skipped
        ? HabitTodayStatus.pending
        : HabitTodayStatus.skipped;
    final Result<HabitTodayStatus> result = await _habitRepository
        .setHabitDayStatus(habitId: habitId, date: _today, status: nextStatus);
    if (result is Ok<HabitTodayStatus>) {
      await _syncReminderForTodayIfNeeded(
        habitId: habitId,
        wasResolved: wasResolved,
      );
    }
    return result;
  }

  /// Atomically restores [habitId] on [date] to [previousStatus] for Undo and
  /// syncs reminder state when [date] is [today].
  ///
  /// If local midnight passed before Undo was tapped (`date != today`) and
  /// [previousStatus] was [HabitTodayStatus.skipped], degrades cleanly to
  /// [HabitTodayStatus.pending] so yesterday is unchecked without failing
  /// skip-date validation.
  Future<Result<HabitTodayStatus>> restoreHabitStatusOnDate({
    required String habitId,
    required LocalDate date,
    required HabitTodayStatus previousStatus,
  }) async {
    final LocalDate currentToday = LocalDate.today(_clock);
    final bool isToday = date == currentToday;
    final bool wasResolved =
        isToday &&
        snapshot.statusOn(habitId, currentToday) != HabitTodayStatus.pending;
    final HabitTodayStatus effectiveStatus =
        previousStatus == HabitTodayStatus.skipped && !isToday
        ? HabitTodayStatus.pending
        : previousStatus;
    final Result<HabitTodayStatus> result = await _habitRepository
        .setHabitDayStatus(
          habitId: habitId,
          date: date,
          status: effectiveStatus,
        );
    if (result is Ok<HabitTodayStatus> && isToday) {
      await _syncReminderForTodayIfNeeded(
        habitId: habitId,
        wasResolved: wasResolved,
        targetDate: currentToday,
      );
    }
    return result;
  }

  /// Explicitly sets completion for [habitId] on [today] (idempotent Undo).
  Future<Result<bool>> setHabitToday({
    required String habitId,
    required bool isCompleted,
  }) {
    return setHabitOnDate(
      habitId: habitId,
      date: _today,
      isCompleted: isCompleted,
    );
  }

  /// Explicitly sets completion for [habitId] on a captured [date] so Undo
  /// remains accurate across midnight boundaries, syncing reminders when
  /// [date] is today.
  Future<Result<bool>> setHabitOnDate({
    required String habitId,
    required LocalDate date,
    required bool isCompleted,
  }) async {
    final LocalDate currentToday = LocalDate.today(_clock);
    final bool isToday = date == currentToday;
    final bool wasResolved =
        isToday &&
        snapshot.statusOn(habitId, currentToday) != HabitTodayStatus.pending;
    final Result<bool> result = await _habitRepository.setCompletion(
      habitId: habitId,
      date: date,
      isCompleted: isCompleted,
    );
    if (result is Ok<bool> && isToday) {
      await _syncReminderForTodayIfNeeded(
        habitId: habitId,
        wasResolved: wasResolved,
        targetDate: currentToday,
      );
    }
    return result;
  }

  /// Retries loading storage after corruption or read failure.
  Future<Result<HabitStoreSnapshot>> retryLoad() async {
    if (retryLoadCommand.running || _disposed) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageReadFailed),
      );
    }
    await retryLoadCommand.execute();
    return retryLoadCommand.result ??
        Result<HabitStoreSnapshot>.error(
          AppException.fromCode(DomainErrorCode.storageReadFailed),
        );
  }

  /// Quarantines corrupted storage keys after user confirmation and reconciles
  /// OS reminders to purge orphaned triggers.
  Future<Result<HabitStoreSnapshot>> resetCorruptedStorage() async {
    if (resetCorruptedStorageCommand.running || _disposed) {
      return Result<HabitStoreSnapshot>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
    await resetCorruptedStorageCommand.execute();
    return resetCorruptedStorageCommand.result ??
        Result<HabitStoreSnapshot>.error(
          AppException.fromCode(DomainErrorCode.storageWriteFailed),
        );
  }

  Future<Result<List<Habit>>> _persistScheduledReorder({
    required List<Habit> active,
    required List<int> scheduledSlots,
    required List<Habit> reorderedScheduled,
    required Habit movedHabit,
    required int targetIndex,
  }) async {
    final List<String> updatedActiveIds = <String>[
      for (final Habit habit in active) habit.id,
    ];
    for (int i = 0; i < scheduledSlots.length; i++) {
      updatedActiveIds[scheduledSlots[i]] = reorderedScheduled[i].id;
    }

    final Result<List<Habit>> result = await _habitRepository
        .reorderActiveHabits(updatedActiveIds);
    if (_disposed) {
      return result;
    }
    if (result is Ok<List<Habit>>) {
      _lastReorderAnnouncement =
          "Moved '${movedHabit.title}' to position ${targetIndex + 1} of "
          '${reorderedScheduled.length}';
      notifyListeners();
    }
    return result;
  }

  Future<Result<HabitStoreSnapshot>> _performRetryLoad() {
    return _habitRepository.retryLoad();
  }

  Future<Result<HabitStoreSnapshot>> _performResetCorruptedStorage() async {
    final Result<HabitStoreSnapshot> result = await _habitRepository
        .resetCorruptedStorage();
    if (_disposed) {
      return result;
    }
    if (result case Ok<HabitStoreSnapshot>(
      value: final HabitStoreSnapshot nextSnapshot,
    )) {
      await _reminderService.reconcileAll(
        nextSnapshot.activeHabits,
        resolvedTodayHabitIds: const <String>{},
        endOfDayReminder: nextSnapshot.settings.endOfDayReminder,
      );
    }
    return result;
  }

  Future<void> _loadReminderSupport() async {
    final NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    if (_disposed) {
      return;
    }
    final bool supported = status != NotificationPermissionStatus.unsupported;
    if (_remindersSupported != supported) {
      _remindersSupported = supported;
      notifyListeners();
    }
  }

  Set<String> _resolvedTodayHabitIds(LocalDate day) => <String>{
    for (final Habit habit in snapshot.activeHabits)
      if (snapshot.statusOn(habit.id, day) != HabitTodayStatus.pending)
        habit.id,
  };

  Future<void> _syncReminderForTodayIfNeeded({
    required String habitId,
    required bool wasResolved,
    LocalDate? targetDate,
  }) async {
    if (_disposed) {
      return;
    }
    final LocalDate day = targetDate ?? _today;
    final Habit? habit = snapshot.habitById(habitId);
    if (habit != null && !habit.isArchived && habit.reminder != null) {
      final bool isResolved =
          snapshot.statusOn(habitId, day) != HabitTodayStatus.pending;
      final bool rearmIfPast = wasResolved && !isResolved;
      await _reminderService.syncHabit(
        habit,
        isResolvedToday: isResolved,
        rearmIfPastToday: rearmIfPast,
      );
    }
    if (_disposed) {
      return;
    }
    final HabitReminder? endOfDayReminder = snapshot.settings.endOfDayReminder;
    if (endOfDayReminder != null) {
      await _reminderService.syncEndOfDayReminder(
        endOfDayReminder,
        activeHabits: snapshot.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(day),
      );
    }
  }

  TodayHabitItem _toItem(Habit habit, {required bool isScheduledToday}) {
    final Set<LocalDate> completedDates = snapshot.completedDatesForHabit(
      habit.id,
    );
    final HabitTodayStatus status = snapshot.statusOn(habit.id, _today);
    return TodayHabitItem(
      habit: habit,
      todayStatus: status,
      isScheduledToday: isScheduledToday,
      streakSummary: StreakCalculator.summarizeHabit(
        habit: habit,
        completedDates: completedDates,
        today: _today,
        isSkippedToday: status == HabitTodayStatus.skipped,
      ),
    );
  }

  void _onSnapshotChanged() {
    if (_disposed) {
      return;
    }
    if (_isReorderControlsVisible && !canReorderScheduledToday) {
      _isReorderControlsVisible = false;
    }
    notifyListeners();
  }

  void _onCommandChanged() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _habitRepository.snapshot.removeListener(_onSnapshotChanged);
    retryLoadCommand
      ..removeListener(_onCommandChanged)
      ..dispose();
    resetCorruptedStorageCommand
      ..removeListener(_onCommandChanged)
      ..dispose();
    super.dispose();
  }
}
