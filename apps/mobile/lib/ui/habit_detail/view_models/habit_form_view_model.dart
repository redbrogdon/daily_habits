import 'package:flutter/foundation.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../data/services/unsupported_reminder_notification_service.dart';
import '../../../domain/errors/domain_error.dart';
import '../../../domain/logic/habit_validator.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_appearance.dart';
import '../../../domain/models/habit_settings.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';

const int _kDefaultReminderHour = 8;
const int _kDefaultReminderMinute = 0;

/// Successful outcome of saving a habit in [HabitFormViewModel].
final class const HabitFormSaveOutcome({
  /// Persisted created or updated [Habit].
  required final Habit habit,

  /// Optional non-blocking reminder warning (e.g., permission denied or
  /// schedule failure). Never blocks persistence.
  final AppException? reminderWarning,
}) {
  /// Creates a [HabitFormSaveOutcome].
  this;
}

/// ViewModel powering both Create Habit (`/habits/new`) and Edit Habit
/// (`/habits/:habitId/edit`) screens.
final class HabitFormViewModel extends ChangeNotifier {
  /// Creates a [HabitFormViewModel]. When [habitId] is `null`, opens in blank
  /// create mode (Every day, reminder Off, defaulting picker to `8:00 AM`).
  HabitFormViewModel({
    required this._habitRepository,
    required this._reminderService,
    this.habitId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _permissionStatus =
           _reminderService is UnsupportedReminderNotificationService
           ? NotificationPermissionStatus.unsupported
           : NotificationPermissionStatus.notDetermined {
    submitCommand = Command0<HabitFormSaveOutcome>(_performSubmit);
    submitCommand.addListener(_onCommandChanged);
    _hydrateFromSnapshot();
    _habitRepository.snapshot.addListener(_onSnapshotChanged);
  }

  /// Target habit ID when editing; `null` when creating a new habit.
  final String? habitId;

  final HabitRepository _habitRepository;
  final ReminderNotificationService _reminderService;
  final DateTime Function() _clock;

  /// Single-flight command validating, persisting, and reconciling reminders.
  late final Command0<HabitFormSaveOutcome> submitCommand;

  bool _isHydrated = false;
  bool _habitNotFound = false;
  bool _isDirty = false;
  bool _disposed = false;

  String _title = '';
  String _note = '';
  HabitIcon _icon = HabitIcon.defaultValue;
  HabitColor _color = HabitColor.defaultValue;
  HabitFrequency _frequency = HabitFrequency.daily;
  Set<int> _selectedWeekdays = <int>{1, 2, 3, 4, 5};
  bool _reminderEnabled = false;
  int _reminderHour = _kDefaultReminderHour;
  int _reminderMinute = _kDefaultReminderMinute;

  String? _titleError;
  String? _noteError;
  String? _weekdaysError;
  String? _reminderError;
  String? _generalError;

  NotificationPermissionStatus _permissionStatus;
  bool _permissionBannerDismissed = false;
  ExactAlarmPermissionStatus _exactAlarmStatus =
      ExactAlarmPermissionStatus.notApplicable;
  bool _exactAlarmBannerDismissed = false;

  /// Whether this form is editing an existing habit.
  bool get isEditMode => habitId != null;

  /// Whether edit hydration is still awaiting initial repository load.
  bool get isHydrating => isEditMode && !_isHydrated;

  /// Whether [habitId] could not be found in the repository.
  bool get habitNotFound => _habitNotFound;

  /// Whether any field has been edited since opening.
  bool get isDirty => _isDirty;

  /// Whether a save submission is currently in progress.
  bool get isSubmitting => submitCommand.running;

  /// Current draft habit title.
  String get title => _title;

  /// Current draft optional note.
  String get note => _note;

  /// Current draft curated habit icon.
  HabitIcon get icon => _icon;

  /// Current draft curated habit color.
  HabitColor get color => _color;

  /// Current draft schedule frequency.
  HabitFrequency get frequency => _frequency;

  /// Current draft ISO weekdays (`1` = Mon .. `7` = Sun) for specific-day mode.
  Set<int> get selectedWeekdays => Set<int>.unmodifiable(_selectedWeekdays);

  /// Whether the `"Daily reminder"` toggle is currently on.
  bool get reminderEnabled => _reminderEnabled;

  /// Draft reminder hour (`0..23`), preserved across off/on toggle.
  int get reminderHour => _reminderHour;

  /// Draft reminder minute (`0..59`), preserved across off/on toggle.
  int get reminderMinute => _reminderMinute;

  /// Inline error for the habit name field.
  String? get titleError => _titleError;

  /// Inline error for the note field.
  String? get noteError => _noteError;

  /// Inline error for the weekday chip picker.
  String? get weekdaysError => _weekdaysError;

  /// Inline error for the reminder time control.
  String? get reminderError => _reminderError;

  /// Non-field storage or capacity error banner message.
  String? get generalError => _generalError;

  /// Latest observed OS notification permission status.
  NotificationPermissionStatus get permissionStatus => _permissionStatus;

  /// Whether local reminders are supported on this platform (`false` hides
  /// `_ReminderSectionCard` on Web and macOS).
  bool get remindersSupported =>
      _permissionStatus != NotificationPermissionStatus.unsupported;

  /// Whether the user dismissed the inline permission-denied warning box.
  bool get permissionBannerDismissed => _permissionBannerDismissed;

  /// Latest observed Android exact-alarm capability (`notApplicable` on iOS,
  /// Web, and macOS).
  ExactAlarmPermissionStatus get exactAlarmStatus => _exactAlarmStatus;

  /// Whether the user dismissed the inline Android exact-alarm warning card.
  bool get exactAlarmBannerDismissed => _exactAlarmBannerDismissed;

  /// Loads current OS notification and exact-alarm permission statuses without
  /// prompting.
  Future<void> loadPermissionStatus() async {
    final NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    if (_disposed) {
      return;
    }
    _permissionStatus = status;
    _exactAlarmStatus = exactStatus;
    if (exactStatus == ExactAlarmPermissionStatus.granted) {
      _exactAlarmBannerDismissed = false;
    }
    notifyListeners();
  }

  /// Updates draft [title] and clears any prior title validation error.
  void setTitle(String value) {
    if (_disposed || _title == value) {
      return;
    }
    _title = value;
    _isDirty = true;
    _titleError = null;
    _generalError = null;
    notifyListeners();
  }

  /// Updates draft [note] and clears any prior note validation error.
  void setNote(String value) {
    if (_disposed || _note == value) {
      return;
    }
    _note = value;
    _isDirty = true;
    _noteError = null;
    _generalError = null;
    notifyListeners();
  }

  /// Updates draft [icon] and marks the form dirty.
  void setIcon(HabitIcon next) {
    if (_disposed || _icon == next) {
      return;
    }
    _icon = next;
    _isDirty = true;
    _generalError = null;
    notifyListeners();
  }

  /// Updates draft [color] and marks the form dirty.
  void setColor(HabitColor next) {
    if (_disposed || _color == next) {
      return;
    }
    _color = next;
    _isDirty = true;
    _generalError = null;
    notifyListeners();
  }

  /// Switches between `Every day` and `Specific days` schedules.
  void setFrequency(HabitFrequency next) {
    if (_disposed || _frequency == next) {
      return;
    }
    _frequency = next;
    _isDirty = true;
    _weekdaysError = null;
    notifyListeners();
  }

  /// Toggles an ISO weekday (`1` = Mon .. `7` = Sun) in specific-day mode.
  void toggleWeekday(int isoWeekday) {
    if (_disposed || isoWeekday < 1 || isoWeekday > 7) {
      return;
    }
    final Set<int> next = Set<int>.of(_selectedWeekdays);
    if (!next.remove(isoWeekday)) {
      next.add(isoWeekday);
    }
    _selectedWeekdays = next;
    _isDirty = true;
    _weekdaysError = null;
    notifyListeners();
  }

  /// Toggles the `"Daily reminder"` switch on or off while preserving the
  /// draft hour/minute within the session.
  ///
  /// When enabling on iOS/Android while permission is not yet granted,
  /// requests OS notification permission and records the prompt flag.
  Future<void> setReminderEnabled({required bool enabled}) async {
    if (_disposed || _reminderEnabled == enabled) {
      return;
    }
    _reminderEnabled = enabled;
    _isDirty = true;
    _reminderError = null;
    if (enabled) {
      _permissionBannerDismissed = false;
      _exactAlarmBannerDismissed = false;
    }
    notifyListeners();

    if (!enabled) {
      return;
    }
    await _refreshAndRequestReminderPermission(promptIfDeniedUnprompted: true);
    if (_disposed) {
      return;
    }
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    if (!_disposed) {
      _exactAlarmStatus = exactStatus;
      notifyListeners();
    }
  }

  /// Sets a custom draft reminder time chosen via Material's `showTimePicker`.
  void setReminderTime({required int hour, required int minute}) {
    if (_disposed) {
      return;
    }
    _reminderHour = hour;
    _reminderMinute = minute;
    _isDirty = true;
    _reminderError = null;
    notifyListeners();
  }

  /// Dismisses the inline denied-permission warning banner for this session.
  void dismissPermissionBanner() {
    if (_disposed || _permissionBannerDismissed) {
      return;
    }
    _permissionBannerDismissed = true;
    notifyListeners();
  }

  /// Dismisses the inline Android exact-alarm warning card for this session.
  void dismissExactAlarmBanner() {
    if (_disposed || _exactAlarmBannerDismissed) {
      return;
    }
    _exactAlarmBannerDismissed = true;
    notifyListeners();
  }

  /// Opens Android's `"Alarms & reminders"` settings screen when exact alarms
  /// are denied and updates [exactAlarmStatus].
  Future<ExactAlarmPermissionStatus> requestExactAlarmPermission() async {
    final ExactAlarmPermissionStatus nextStatus = await _reminderService
        .requestExactAlarmPermission();
    if (_disposed) {
      return nextStatus;
    }
    _exactAlarmStatus = nextStatus;
    if (nextStatus == ExactAlarmPermissionStatus.granted) {
      _exactAlarmBannerDismissed = false;
    }
    notifyListeners();
    return nextStatus;
  }

  /// Re-checks notification and exact-alarm statuses on `AppLifecycleState.resumed`,
  /// upgrading schedules immediately if exact alarms or notifications became granted.
  Future<void> recheckExactAlarmPermissionAndReconcile() async {
    final NotificationPermissionStatus previousPermission = _permissionStatus;
    final ExactAlarmPermissionStatus previousExactAlarm = _exactAlarmStatus;
    final NotificationPermissionStatus nextPermission = await _reminderService
        .getPermissionStatus();
    final ExactAlarmPermissionStatus nextExactAlarm = await _reminderService
        .getExactAlarmPermissionStatus();
    if (_disposed) {
      return;
    }

    _permissionStatus = nextPermission;
    _exactAlarmStatus = nextExactAlarm;

    final bool permissionBecameGranted =
        previousPermission != NotificationPermissionStatus.granted &&
        nextPermission == NotificationPermissionStatus.granted;
    final bool exactBecameGranted =
        previousExactAlarm != ExactAlarmPermissionStatus.granted &&
        nextExactAlarm == ExactAlarmPermissionStatus.granted;

    if (nextPermission == NotificationPermissionStatus.granted) {
      _permissionBannerDismissed = false;
    }
    if (nextExactAlarm == ExactAlarmPermissionStatus.granted) {
      _exactAlarmBannerDismissed = false;
    }

    if (_habitRepository.snapshot.value.health is StorageHealthReady &&
        nextPermission == NotificationPermissionStatus.granted &&
        (permissionBecameGranted || exactBecameGranted)) {
      final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
      await _reminderService.reconcileAll(
        snap.activeHabits,
        resolvedTodayHabitIds: _resolvedTodayHabitIds(),
        endOfDayReminder: snap.settings.endOfDayReminder,
      );
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Re-checks OS notification permission and reconciles reminders if enabled.
  Future<NotificationPermissionStatus> recheckPermission() async {
    NotificationPermissionStatus status = await _reminderService
        .getPermissionStatus();
    if (_disposed) {
      return status;
    }
    if (status == NotificationPermissionStatus.notDetermined) {
      status = await _reminderService.requestPermission();
    }
    final ExactAlarmPermissionStatus exactStatus = await _reminderService
        .getExactAlarmPermissionStatus();
    if (_disposed) {
      return status;
    }
    _permissionStatus = status;
    _exactAlarmStatus = exactStatus;
    if (status == NotificationPermissionStatus.granted) {
      _permissionBannerDismissed = false;
      if (_habitRepository.snapshot.value.health is StorageHealthReady) {
        final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
        await _reminderService.reconcileAll(
          snap.activeHabits,
          resolvedTodayHabitIds: _resolvedTodayHabitIds(),
          endOfDayReminder: snap.settings.endOfDayReminder,
        );
      }
    }
    if (!_disposed) {
      notifyListeners();
    }
    return status;
  }

  /// Validates and persists the draft habit first, then reconciles its local
  /// reminder notification second so notification errors never block saving.
  Future<Result<HabitFormSaveOutcome>> submit() async {
    if (submitCommand.running || _disposed) {
      return Result<HabitFormSaveOutcome>.error(
        AppException.fromCode(DomainErrorCode.storageWriteFailed),
      );
    }
    await submitCommand.execute();
    return submitCommand.result ??
        Result<HabitFormSaveOutcome>.error(
          AppException.fromCode(DomainErrorCode.storageWriteFailed),
        );
  }

  Future<Result<HabitFormSaveOutcome>> _performSubmit() async {
    _clearErrors();

    final HabitDraft draft = _buildDraft();
    final Result<void> validation = _validateDraftFields(draft);
    if (validation case Error<void>(:final Exception error)) {
      _applyErrorToField(error);
      if (!_disposed) {
        notifyListeners();
      }
      return Result<HabitFormSaveOutcome>.error(error);
    }

    final Result<Habit> persistResult = isEditMode
        ? await _habitRepository.updateHabit(habitId: habitId!, draft: draft)
        : await _habitRepository.createHabit(draft);

    switch (persistResult) {
      case Error<Habit>(:final Exception error):
        if (!_disposed) {
          _applyErrorToField(error);
          notifyListeners();
        }
        return Result<HabitFormSaveOutcome>.error(error);

      case Ok<Habit>(value: final Habit savedHabit):
        final AppException? reminderWarning =
            await _reconcileSavedHabitReminder(savedHabit);
        if (!_disposed) {
          _isDirty = false;
          notifyListeners();
        }
        return Result<HabitFormSaveOutcome>.ok(
          HabitFormSaveOutcome(
            habit: savedHabit,
            reminderWarning: reminderWarning,
          ),
        );
    }
  }

  HabitDraft _buildDraft() => HabitDraft(
    title: _title,
    note: _note,
    icon: _icon,
    color: _color,
    schedule: _frequency == HabitFrequency.daily
        ? const HabitSchedule.daily()
        : HabitSchedule.specificWeekdays(_selectedWeekdays),
    reminder: _reminderEnabled
        ? HabitReminder(hour: _reminderHour, minute: _reminderMinute)
        : null,
  );

  Result<void> _validateDraftFields(HabitDraft draft) {
    final String normalizedTitle = HabitValidator.normalizeTitle(draft.title);
    if (normalizedTitle.isEmpty) {
      _titleError = defaultMessageForDomainError(
        DomainErrorCode.validationTitleEmpty,
      );
    } else if (normalizedTitle.length > kMaxHabitTitleLength) {
      _titleError = defaultMessageForDomainError(
        DomainErrorCode.validationTitleTooLong,
      );
    }

    final String normalizedNote = HabitValidator.normalizeNote(draft.note);
    if (normalizedNote.length > kMaxHabitNoteLength) {
      _noteError = defaultMessageForDomainError(
        DomainErrorCode.validationNoteTooLong,
      );
    }

    if (draft.schedule.frequency == HabitFrequency.specificWeekdays) {
      if (draft.schedule.weekdays.isEmpty) {
        _weekdaysError = defaultMessageForDomainError(
          DomainErrorCode.validationWeekdaysEmpty,
        );
      } else if (draft.schedule.weekdays.any((int d) => d < 1 || d > 7)) {
        _weekdaysError = defaultMessageForDomainError(
          DomainErrorCode.validationWeekdaysInvalid,
        );
      }
    }

    final HabitReminder? reminder = draft.reminder;
    if (reminder != null &&
        (reminder.hour < 0 ||
            reminder.hour > 23 ||
            reminder.minute < 0 ||
            reminder.minute > 59)) {
      _reminderError = defaultMessageForDomainError(
        DomainErrorCode.validationReminderTimeInvalid,
      );
    }

    return HabitValidator.validateDraft(draft);
  }

  Future<void> _refreshAndRequestReminderPermission({
    required bool promptIfDeniedUnprompted,
  }) async {
    final NotificationPermissionStatus current = await _reminderService
        .getPermissionStatus();
    if (_disposed) {
      return;
    }
    _permissionStatus = current;

    final HabitSettings currentSettings =
        _habitRepository.snapshot.value.settings;
    final bool shouldRequest =
        current == NotificationPermissionStatus.notDetermined ||
        (promptIfDeniedUnprompted &&
            current == NotificationPermissionStatus.denied &&
            !currentSettings.notificationsPermissionPrompted);

    if (!shouldRequest) {
      notifyListeners();
      return;
    }

    final NotificationPermissionStatus afterRequest = await _reminderService
        .requestPermission();
    if (_disposed) {
      return;
    }
    _permissionStatus = afterRequest;

    // Re-read settings fresh after the async OS permission prompt so concurrent
    // timezone updates (e.g., on app resume) are never clobbered.
    final HabitSettings latestSettings =
        _habitRepository.snapshot.value.settings;
    if (!latestSettings.notificationsPermissionPrompted &&
        afterRequest != NotificationPermissionStatus.unsupported) {
      await _habitRepository.updateSettings(
        latestSettings.copyWith(notificationsPermissionPrompted: true),
      );
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<AppException?> _reconcileSavedHabitReminder(Habit savedHabit) async {
    if (savedHabit.reminder == null || savedHabit.isArchived) {
      await _reminderService.cancelHabit(savedHabit.id);
      await _syncEndOfDayReminderIfEnabled();
      return null;
    }

    await _refreshAndRequestReminderPermission(promptIfDeniedUnprompted: false);
    final LocalDate today = LocalDate.today(_clock);
    final bool isResolvedToday =
        _habitRepository.snapshot.value.statusOn(savedHabit.id, today) !=
        HabitTodayStatus.pending;
    final NotificationSyncOutcome syncOutcome = await _reminderService
        .syncHabit(
          savedHabit,
          isResolvedToday: isResolvedToday,
          rearmIfPastToday: false,
        );
    if (!_disposed) {
      _permissionStatus = syncOutcome.permissionStatus;
      _exactAlarmStatus = syncOutcome.exactAlarmStatus;
    }
    await _syncEndOfDayReminderIfEnabled();
    // Only surface SnackBar warning for mobile permission-denied or schedule
    // failures; exact-alarm denied and unsupported platforms never show a
    // noisy save SnackBar.
    final AppException? warning = syncOutcome.warning;
    if (warning != null &&
        warning.code != DomainErrorCode.notificationUnsupportedPlatform) {
      return warning;
    }
    return null;
  }

  Future<void> _syncEndOfDayReminderIfEnabled() async {
    if (_disposed) {
      return;
    }
    final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
    final HabitReminder? endOfDayReminder = snap.settings.endOfDayReminder;
    if (endOfDayReminder == null) {
      return;
    }
    await _reminderService.syncEndOfDayReminder(
      endOfDayReminder,
      activeHabits: snap.activeHabits,
      resolvedTodayHabitIds: _resolvedTodayHabitIds(),
    );
  }

  Set<String> _resolvedTodayHabitIds() {
    final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
    final LocalDate today = LocalDate.today(_clock);
    return <String>{
      for (final Habit habit in snap.activeHabits)
        if (snap.statusOn(habit.id, today) != HabitTodayStatus.pending)
          habit.id,
    };
  }

  void _hydrateFromSnapshot() {
    if (!isEditMode) {
      _isHydrated = true;
      return;
    }

    final HabitStoreSnapshot snap = _habitRepository.snapshot.value;
    if (snap.health is StorageHealthLoading) {
      return;
    }

    final Habit? existing = snap.habitById(habitId!);
    _isHydrated = true;
    if (existing == null) {
      _habitNotFound = true;
      return;
    }

    _habitNotFound = false;
    _title = existing.title;
    _note = existing.note;
    _icon = existing.icon;
    _color = existing.color;
    _frequency = existing.schedule.frequency;
    if (existing.schedule.frequency == HabitFrequency.specificWeekdays) {
      _selectedWeekdays = Set<int>.of(existing.schedule.weekdays);
    }
    if (existing.reminder != null) {
      _reminderEnabled = true;
      _reminderHour = existing.reminder!.hour;
      _reminderMinute = existing.reminder!.minute;
    } else {
      _reminderEnabled = false;
      _reminderHour = _kDefaultReminderHour;
      _reminderMinute = _kDefaultReminderMinute;
    }
  }

  void _onSnapshotChanged() {
    if (_disposed) {
      return;
    }
    if (!_isHydrated) {
      _hydrateFromSnapshot();
      notifyListeners();
    }
  }

  void _onCommandChanged() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _clearErrors() {
    _titleError = null;
    _noteError = null;
    _weekdaysError = null;
    _reminderError = null;
    _generalError = null;
  }

  void _applyErrorToField(Exception error) {
    if (error is! AppException) {
      _generalError = defaultMessageForDomainError(
        DomainErrorCode.storageWriteFailed,
      );
      return;
    }
    switch (error.code) {
      case DomainErrorCode.validationTitleEmpty:
      case DomainErrorCode.validationTitleTooLong:
        _titleError = error.userMessage;
      case DomainErrorCode.validationNoteTooLong:
        _noteError = error.userMessage;
      case DomainErrorCode.validationWeekdaysEmpty:
      case DomainErrorCode.validationWeekdaysInvalid:
        _weekdaysError = error.userMessage;
      case DomainErrorCode.validationReminderTimeInvalid:
        _reminderError = error.userMessage;
      case DomainErrorCode.habitNotFound:
        _habitNotFound = true;
      default:
        _generalError = error.userMessage;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _habitRepository.snapshot.removeListener(_onSnapshotChanged);
    submitCommand
      ..removeListener(_onCommandChanged)
      ..dispose();
    super.dispose();
  }
}
