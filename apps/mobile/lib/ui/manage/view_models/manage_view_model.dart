import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../data/services/unsupported_reminder_notification_service.dart';
import '../../../domain/errors/domain_error.dart';
import '../../../domain/logic/streak_calculator.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_streak_summary.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';

/// Filter segments supported by the Manage Habits (`/manage`) screen.
enum ManageFilter {
  /// Active habits displayed on Today.
  active('active'),

  /// Archived habits with read-only history.
  archived('archived');

  const ManageFilter(this.queryValue);

  /// Query string value used in `/manage?filter=active|archived`.
  final String queryValue;

  /// Parses a query parameter into [ManageFilter], defaulting to [active].
  static ManageFilter fromQueryParam(String? raw) =>
      raw == 'archived' ? ManageFilter.archived : ManageFilter.active;
}

/// ViewModel powering the Manage Habits (`/manage`) screen.
final class ManageViewModel extends ChangeNotifier {
  /// Creates a [ManageViewModel] observing [_habitRepository].
  ManageViewModel({
    required this._habitRepository,
    required this._reminderService,
    DateTime Function()? clock,
    ManageFilter initialFilter = ManageFilter.active,
  }) : _clock = clock ?? DateTime.now,
       _filter = initialFilter,
       _remindersSupported =
           _reminderService is! UnsupportedReminderNotificationService {
    retryLoadCommand = Command0<HabitStoreSnapshot>(_performRetryLoad);
    resetCorruptedStorageCommand = Command0<HabitStoreSnapshot>(
      _performResetCorruptedStorage,
    );
    deleteHabitCommand = Command1<void, String>(_performDeleteHabit);
    retryLoadCommand.addListener(_onCommandChanged);
    resetCorruptedStorageCommand.addListener(_onCommandChanged);
    deleteHabitCommand.addListener(_onCommandChanged);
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

  /// Command permanently deleting a habit and cancelling its OS reminders.
  late final Command1<void, String> deleteHabitCommand;

  ManageFilter _filter;
  bool _remindersSupported;
  String _searchQuery = '';
  String _reorderAnnouncement = '';
  bool _disposed = false;

  /// Active segment (`active` or `archived`).
  ManageFilter get filter => _filter;

  /// Whether this platform supports local reminder notifications (hides
  /// reminder time suffixes on Web/macOS when `false`).
  bool get remindersSupported => _remindersSupported;

  /// Current search query filtering by title or note.
  String get searchQuery => _searchQuery;

  /// Accessibility announcement text updated after a successful reorder.
  String get reorderAnnouncement => _reorderAnnouncement;

  /// Whether a recovery operation is currently running.
  bool get isRecovering =>
      retryLoadCommand.running || resetCorruptedStorageCommand.running;

  /// Non-null when an initial or retried read failed with IO error.
  AppException? get loadError => snapshot.loadError;

  /// Latest reactive persistence snapshot.
  HabitStoreSnapshot get snapshot => _habitRepository.snapshot.value;

  /// Current storage health status.
  StorageHealthState get health => snapshot.health;

  /// All active habits ordered by `sortOrder`.
  List<Habit> get activeHabits => snapshot.activeHabits;

  /// All archived habits ordered by `archivedAt` descending.
  List<Habit> get archivedHabits => snapshot.archivedHabits;

  /// Whether reordering is currently enabled (Active tab + empty search + >=2).
  bool get canReorder =>
      _filter == ManageFilter.active &&
      _searchQuery.trim().isEmpty &&
      activeHabits.length > 1;

  /// Habits visible under the current [filter] and [searchQuery].
  List<Habit> get visibleHabits {
    final List<Habit> source = _filter == ManageFilter.active
        ? activeHabits
        : archivedHabits;
    final String normalized = _searchQuery.trim().toLowerCase();
    if (normalized.isEmpty) {
      return source;
    }
    return List<Habit>.unmodifiable(<Habit>[
      for (final Habit habit in source)
        if (habit.title.toLowerCase().contains(normalized) ||
            habit.note.toLowerCase().contains(normalized))
          habit,
    ]);
  }

  /// Computes deterministic streak metrics for [habit].
  HabitStreakSummary streakSummaryFor(Habit habit) {
    final LocalDate today = LocalDate.today(_clock);
    return StreakCalculator.summarizeHabit(
      habit: habit,
      completedDates: snapshot.completedDatesForHabit(habit.id),
      today: today,
      isSkippedToday: snapshot.isSkippedOn(habit.id, today),
    );
  }

  /// Switches the Active/Archived filter segment.
  void setFilter(ManageFilter next) {
    if (_disposed || _filter == next) {
      return;
    }
    _filter = next;
    notifyListeners();
  }

  /// Updates the live keyword search query.
  void setSearchQuery(String query) {
    if (_disposed || _searchQuery == query) {
      return;
    }
    _searchQuery = query;
    notifyListeners();
  }

  /// Clears the active keyword search query.
  void clearSearch() {
    if (_disposed || _searchQuery.isEmpty) {
      return;
    }
    _searchQuery = '';
    notifyListeners();
  }

  /// Reorders active habits via drag-and-drop indices from
  /// `ReorderableListView.onReorderItem` (where [newIndex] is already adjusted
  /// for the removed item at [oldIndex]).
  Future<Result<List<Habit>>> reorderByIndex(int oldIndex, int newIndex) async {
    final List<Habit> active = activeHabits;
    if (!canReorder ||
        oldIndex < 0 ||
        oldIndex >= active.length ||
        newIndex < 0 ||
        newIndex >= active.length) {
      return Result<List<Habit>>.error(
        AppException.fromCode(DomainErrorCode.validationReorderInvalid),
      );
    }
    if (oldIndex == newIndex) {
      _reorderAnnouncement = '';
      return Result<List<Habit>>.ok(active);
    }

    final List<Habit> reordered = List<Habit>.of(active);
    final Habit moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    return _persistReorder(
      reordered: reordered,
      movedHabit: moved,
      newIndex: newIndex,
    );
  }

  /// Moves [habitId] up (`delta: -1`) or down (`delta: 1`) for accessible
  /// button/keyboard reordering.
  Future<Result<List<Habit>>> moveHabit(String habitId, int delta) async {
    final List<Habit> active = activeHabits;
    final int currentIndex = active.indexWhere((Habit h) => h.id == habitId);
    final int targetIndex = currentIndex + delta;
    if (!canReorder ||
        currentIndex < 0 ||
        targetIndex < 0 ||
        targetIndex >= active.length) {
      return Result<List<Habit>>.error(
        AppException.fromCode(DomainErrorCode.validationReorderInvalid),
      );
    }

    final List<Habit> reordered = List<Habit>.of(active);
    final Habit moved = reordered.removeAt(currentIndex);
    reordered.insert(targetIndex, moved);
    return _persistReorder(
      reordered: reordered,
      movedHabit: moved,
      newIndex: targetIndex,
    );
  }

  /// Archives [habitId] and cancels its pending OS reminder notifications.
  Future<Result<Habit>> archiveHabit(String habitId) async {
    final Result<Habit> result = await _habitRepository.archiveHabit(habitId);
    if (result is Ok<Habit>) {
      await _reminderService.cancelHabit(habitId);
    }
    return result;
  }

  /// Restores archived [habitId] and reschedules its reminder if configured.
  Future<Result<Habit>> restoreHabit(String habitId) async {
    final Result<Habit> result = await _habitRepository.unarchiveHabit(habitId);
    if (result case Ok<Habit>(value: final Habit restored)) {
      if (restored.reminder != null) {
        final LocalDate today = LocalDate.today(_clock);
        final bool isResolvedToday =
            snapshot.statusOn(restored.id, today) != HabitTodayStatus.pending;
        await _reminderService.syncHabit(
          restored,
          isResolvedToday: isResolvedToday,
        );
      }
    }
    return result;
  }

  /// Permanently deletes [habitId] and cancels its pending OS reminders.
  Future<Result<void>> deleteHabit(String habitId) async {
    if (deleteHabitCommand.running || _disposed) {
      return Result<void>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
    await deleteHabitCommand.execute(habitId);
    return deleteHabitCommand.result ??
        Result<void>.error(
          AppException.fromCode(DomainErrorCode.storageWriteFailed),
        );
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

  Future<Result<void>> _performDeleteHabit(String habitId) async {
    final Result<void> result = await _habitRepository.deleteHabit(habitId);
    if (result is Ok<void>) {
      await _reminderService.cancelHabit(habitId);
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

  Future<Result<List<Habit>>> _persistReorder({
    required List<Habit> reordered,
    required Habit movedHabit,
    required int newIndex,
  }) async {
    final Result<List<Habit>> result = await _habitRepository
        .reorderActiveHabits(<String>[
          for (final Habit habit in reordered) habit.id,
        ]);
    if (_disposed) {
      return result;
    }
    if (result is Ok<List<Habit>>) {
      _reorderAnnouncement =
          "Moved '${movedHabit.title}' to position ${newIndex + 1} of "
          '${reordered.length}';
      notifyListeners();
    }
    return result;
  }

  void _onSnapshotChanged() {
    if (!_disposed) {
      notifyListeners();
    }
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
    deleteHabitCommand
      ..removeListener(_onCommandChanged)
      ..dispose();
    super.dispose();
  }
}
