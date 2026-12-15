import 'package:flutter/foundation.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../domain/errors/domain_error.dart';
import '../../../domain/logic/habit_validator.dart';
import '../../../domain/logic/streak_calculator.dart';
import '../../../domain/models/daily_progress_summary.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';

/// ViewModel powering the History & Streaks (`/history`) screen.
final class HistoryViewModel extends ChangeNotifier {
  /// Creates a [HistoryViewModel] observing [_habitRepository].
  HistoryViewModel({
    required this._habitRepository,
    required this._reminderService,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _today = LocalDate.today(clock) {
    _selectedDate = _today;
    _displayedYear = _today.year;
    _displayedMonth = _today.month;
    retryLoadCommand = Command0<HabitStoreSnapshot>(_performRetryLoad);
    resetCorruptedStorageCommand = Command0<HabitStoreSnapshot>(
      _performResetCorruptedStorage,
    );
    retryLoadCommand.addListener(_onCommandChanged);
    resetCorruptedStorageCommand.addListener(_onCommandChanged);
    _habitRepository.snapshot.addListener(_onSnapshotChanged);
  }

  final HabitRepository _habitRepository;
  final ReminderNotificationService _reminderService;
  final DateTime Function() _clock;

  /// Command retrying initial or failed storage hydration.
  late final Command0<HabitStoreSnapshot> retryLoadCommand;

  /// Command quarantining corrupted storage and reconciling OS reminders.
  late final Command0<HabitStoreSnapshot> resetCorruptedStorageCommand;

  LocalDate _today;
  late LocalDate _selectedDate;
  late int _displayedYear;
  late int _displayedMonth;
  String? _selectedHabitId;
  bool _otherHabitsExpanded = false;
  bool _disposed = false;

  /// Current local calendar date.
  LocalDate get today => _today;

  /// Currently selected date displayed in the Day Summary pane.
  LocalDate get selectedDate => _selectedDate;

  /// Calendar year currently displayed in the monthly grid.
  int get displayedYear => _displayedYear;

  /// Calendar month (`1..12`) currently displayed in the monthly grid.
  int get displayedMonth => _displayedMonth;

  /// Selected active habit ID scope, or `null` for `"All habits"`.
  String? get selectedHabitId => _selectedHabitId;

  /// Whether `"Other active habits"` is expanded in Day Summary.
  bool get otherHabitsExpanded => _otherHabitsExpanded;

  /// Whether a storage recovery action is running.
  bool get isRecovering =>
      retryLoadCommand.running || resetCorruptedStorageCommand.running;

  /// Non-null when an initial or retried read failed with IO error.
  AppException? get loadError => snapshot.loadError;

  /// Latest reactive persistence snapshot.
  HabitStoreSnapshot get snapshot => _habitRepository.snapshot.value;

  /// Current storage health status.
  StorageHealthState get health => snapshot.health;

  /// Active habits ordered by `sortOrder`.
  List<Habit> get activeHabits => snapshot.activeHabits;

  /// Currently scoped [Habit], or `null` when viewing `"All habits"`.
  Habit? get selectedHabit {
    final String? id = _selectedHabitId;
    if (id == null) {
      return null;
    }
    final Habit? habit = snapshot.habitById(id);
    if (habit == null || habit.isArchived) {
      return null;
    }
    return habit;
  }

  /// Habits included in the current scope (`[selectedHabit]` or [activeHabits]).
  List<Habit> get scopedHabits {
    final Habit? single = selectedHabit;
    return single == null ? activeHabits : <Habit>[single];
  }

  /// 7-day completion percentage (`0..100`), or `null` when 0 scheduled.
  int? get sevenDayRatePercent => StreakCalculator.computeWindowCompletionRate(
    habits: scopedHabits,
    completionsByDate: snapshot.completionsByDate,
    today: _today,
    days: 7,
  );

  /// Highest best streak in the current scope (`>= 0`).
  int get bestStreakDays {
    int best = 0;
    for (final Habit habit in scopedHabits) {
      final int habitBest = StreakCalculator.computeBestStreak(
        habit: habit,
        completedDates: snapshot.completedDatesForHabit(habit.id),
        today: _today,
      );
      if (habitBest > best) {
        best = habitBest;
      }
    }
    return best;
  }

  /// Total completions in [displayedYear]/[displayedMonth] for the current scope.
  int get displayedMonthCheckIns => StreakCalculator.countCompletionsInMonth(
    habits: scopedHabits,
    completionsByDate: snapshot.completionsByDate,
    year: _displayedYear,
    month: _displayedMonth,
    today: _today,
  );

  /// Progress summary across [scopedHabits] for [selectedDate].
  DailyProgressSummary get selectedDateSummary => StreakCalculator.summarizeDay(
    habits: scopedHabits,
    completedHabitIds:
        snapshot.completionsByDate[_selectedDate] ?? const <String>{},
    date: _selectedDate,
  );

  /// Active habits shown directly in Selected Day Summary (scheduled on
  /// [selectedDate], plus any unscheduled habit that already has a bonus
  /// completion on [selectedDate]).
  List<Habit> get primarySelectedDayHabits {
    final Set<String> doneOnDay =
        snapshot.completionsByDate[_selectedDate] ?? const <String>{};
    return List<Habit>.unmodifiable(<Habit>[
      for (final Habit habit in scopedHabits)
        if (habit.schedule.isScheduledOn(_selectedDate) ||
            doneOnDay.contains(habit.id))
          habit,
    ]);
  }

  /// Remaining active habits not scheduled and not completed on [selectedDate]
  /// (available under collapsible `"Other active habits"` for retroactive bonus
  /// check-ins).
  List<Habit> get otherSelectedDayHabits {
    final Set<String> doneOnDay =
        snapshot.completionsByDate[_selectedDate] ?? const <String>{};
    return List<Habit>.unmodifiable(<Habit>[
      for (final Habit habit in scopedHabits)
        if (!habit.schedule.isScheduledOn(_selectedDate) &&
            !doneOnDay.contains(habit.id))
          habit,
    ]);
  }

  /// Whether [habitId] is completed on [selectedDate].
  bool isCompletedOnSelectedDate(String habitId) =>
      snapshot.isCompleted(habitId, _selectedDate);

  /// Updates [today] from the injected clock (midnight rollover).
  void refreshDate() {
    if (_disposed) {
      return;
    }
    final LocalDate nextToday = LocalDate.today(_clock);
    if (nextToday == _today) {
      return;
    }
    final bool wasOnOldToday = _selectedDate == _today;
    _today = nextToday;
    if (wasOnOldToday || _selectedDate.isAfter(_today)) {
      _selectedDate = _today;
      _displayedYear = _today.year;
      _displayedMonth = _today.month;
    }
    notifyListeners();
  }

  /// Changes the habit scope filter (`null` = `"All habits"`).
  void selectHabit(String? habitId) {
    if (_disposed || _selectedHabitId == habitId) {
      return;
    }
    _selectedHabitId = habitId;
    notifyListeners();
  }

  /// Selects a non-future [date] and synchronizes the displayed month.
  void selectDate(LocalDate date) {
    if (_disposed || date.isAfter(_today) || date.year < kMinCompletionYear) {
      return;
    }
    _selectedDate = date;
    _displayedYear = date.year;
    _displayedMonth = date.month;
    notifyListeners();
  }

  /// Navigates the calendar backward by one month (clamped at `2000-01`).
  void previousMonth() {
    if (_disposed) {
      return;
    }
    if (_displayedYear == kMinCompletionYear && _displayedMonth == 1) {
      return;
    }
    if (_displayedMonth == 1) {
      _displayedYear -= 1;
      _displayedMonth = 12;
    } else {
      _displayedMonth -= 1;
    }
    notifyListeners();
  }

  /// Navigates the calendar forward by one month (clamped at [today]'s month).
  void nextMonth() {
    if (_disposed) {
      return;
    }
    if (_displayedYear > _today.year ||
        (_displayedYear == _today.year && _displayedMonth >= _today.month)) {
      return;
    }
    if (_displayedMonth == 12) {
      _displayedYear += 1;
      _displayedMonth = 1;
    } else {
      _displayedMonth += 1;
    }
    notifyListeners();
  }

  /// Toggles visibility of `"Other active habits"` in Day Summary.
  void toggleOtherHabitsExpanded() {
    if (_disposed) {
      return;
    }
    _otherHabitsExpanded = !_otherHabitsExpanded;
    notifyListeners();
  }

  /// Toggles completion for [habitId] on [selectedDate], syncing today's
  /// reminder state only when [selectedDate] is today.
  Future<Result<bool>> toggleHabitOnSelectedDate(String habitId) async {
    final LocalDate targetDate = _selectedDate;
    final LocalDate currentToday = LocalDate.today(_clock);
    final bool isToday = targetDate == currentToday;
    final bool wasResolved =
        isToday &&
        snapshot.statusOn(habitId, currentToday) != HabitTodayStatus.pending;
    final Result<bool> result = await _habitRepository.toggleCompletion(
      habitId: habitId,
      date: targetDate,
    );
    if (result is Ok<bool> && isToday) {
      await _syncReminderForTodayIfNeeded(
        habitId: habitId,
        wasResolved: wasResolved,
        today: currentToday,
      );
    }
    return result;
  }

  /// Explicitly sets completion for [habitId] on [date] (idempotent Undo),
  /// syncing today's reminder state only when [date] is today.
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
        today: currentToday,
      );
    }
    return result;
  }

  /// Atomically restores [habitId] on [date] to [previousStatus] for Undo,
  /// syncing today's reminder state only when [date] is today.
  ///
  /// Degrades [HabitTodayStatus.skipped] to [HabitTodayStatus.pending] if local
  /// midnight passed before Undo was invoked (`date != today`).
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
        today: currentToday,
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

  /// Resets corrupted storage after confirmation and reconciles notifications.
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
      );
    }
    return result;
  }

  Future<void> _syncReminderForTodayIfNeeded({
    required String habitId,
    required bool wasResolved,
    required LocalDate today,
  }) async {
    if (_disposed) {
      return;
    }
    final Habit? habit = snapshot.habitById(habitId);
    if (habit == null || habit.isArchived || habit.reminder == null) {
      return;
    }
    final bool isResolved =
        snapshot.statusOn(habitId, today) != HabitTodayStatus.pending;
    final bool rearmIfPast = wasResolved && !isResolved;
    await _reminderService.syncHabit(
      habit,
      isResolvedToday: isResolved,
      rearmIfPastToday: rearmIfPast,
    );
  }

  void _onSnapshotChanged() {
    if (_disposed) {
      return;
    }
    final String? id = _selectedHabitId;
    if (id != null) {
      final Habit? habit = snapshot.habitById(id);
      if (habit == null || habit.isArchived) {
        _selectedHabitId = null;
      }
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
