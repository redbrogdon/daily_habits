import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/services/reminder_notification_service.dart';
import '../../../domain/errors/domain_error.dart';
import '../../../domain/logic/habit_validator.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_appearance.dart';
import '../../../utils/result.dart';
import '../../core/themes/design_tokens.dart';
import '../../core/themes/habit_appearance_tokens.dart';
import '../../core/ui/app_buttons.dart';
import '../../core/ui/app_feedback_states.dart';
import '../../core/ui/app_habit_appearance.dart';
import '../../core/ui/app_inputs.dart';
import '../../core/ui/app_surfaces.dart';
import '../../shared/habit_formatters.dart';
import '../view_models/habit_form_view_model.dart';

/// Full-screen Create (`/habits/new`) and Edit (`/habits/:habitId/edit`) habit
/// form route.
///
/// Opens blank in create mode (no starter suggestion chips), validates all
/// fields inline, preserves draft reminder time across off/on toggle, and
/// guards dirty dismissal via [showAppConfirmDialog].
final class const HabitFormScreen({
  /// ViewModel owning draft state, validation, persistence, and reminder sync.
  required final HabitFormViewModel viewModel,

  /// Callback returning to the caller screen when cancelled or saved.
  required final VoidCallback onClose,

  /// Callback navigating back to Today (`/`) when an edit ID is not found.
  required final VoidCallback onBackToToday,
  super.key,
}) extends StatefulWidget {
  /// Creates a [HabitFormScreen].
  this;

  @override
  State<HabitFormScreen> createState() => _HabitFormScreenState();
}

final class _HabitFormScreenState extends State<HabitFormScreen>
    with WidgetsBindingObserver {
  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  late final FocusNode _titleFocusNode;
  bool _controllersSynced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _titleController = TextEditingController(text: widget.viewModel.title);
    _noteController = TextEditingController(text: widget.viewModel.note);
    _titleFocusNode = FocusNode();
    _controllersSynced = !widget.viewModel.isHydrating;
    widget.viewModel.addListener(_syncControllersIfHydrated);
    unawaited(widget.viewModel.loadPermissionStatus());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.viewModel.recheckExactAlarmPermissionAndReconcile());
    }
  }

  @override
  void didUpdateWidget(HabitFormScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.removeListener(_syncControllersIfHydrated);
      _titleController.text = widget.viewModel.title;
      _noteController.text = widget.viewModel.note;
      _controllersSynced = !widget.viewModel.isHydrating;
      widget.viewModel.addListener(_syncControllersIfHydrated);
      unawaited(widget.viewModel.loadPermissionStatus());
    }
  }

  void _syncControllersIfHydrated() {
    if (!_controllersSynced && !widget.viewModel.isHydrating) {
      _controllersSynced = true;
      _titleController.text = widget.viewModel.title;
      _noteController.text = widget.viewModel.note;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.viewModel.removeListener(_syncControllersIfHydrated);
    _titleController.dispose();
    _noteController.dispose();
    _titleFocusNode.dispose();
    super.dispose();
  }

  Future<void> _handleAttemptClose() async {
    if (!widget.viewModel.isDirty) {
      widget.onClose();
      return;
    }
    final bool? discard = await showAppConfirmDialog(
      context: context,
      title: 'Discard changes?',
      message: 'Your unsaved changes to this habit will be lost.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      isDestructive: true,
    );
    if (discard == true && mounted) {
      widget.onClose();
    }
  }

  Future<void> _handlePickTime() async {
    final ModalRoute<Object?>? callerRoute = ModalRoute.of(context);
    if (callerRoute != null && !callerRoute.isCurrent) {
      return;
    }
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: widget.viewModel.reminderHour,
        minute: widget.viewModel.reminderMinute,
      ),
    );
    if (picked != null && mounted) {
      widget.viewModel.setReminderTime(
        hour: picked.hour,
        minute: picked.minute,
      );
    }
  }

  Future<void> _handleSubmit() async {
    final Result<HabitFormSaveOutcome> result = await widget.viewModel.submit();
    if (!mounted) {
      return;
    }

    switch (result) {
      case Ok<HabitFormSaveOutcome>(value: final HabitFormSaveOutcome outcome):
        final AppException? warning = outcome.reminderWarning;
        if (warning != null) {
          showAppSnackBar(
            messenger: ScaffoldMessenger.of(context),
            message: warning.userMessage,
          );
        }
        widget.onClose();
      case Error<HabitFormSaveOutcome>(:final Exception error):
        if (error is AppException &&
            (error.code == DomainErrorCode.validationTitleEmpty ||
                error.code == DomainErrorCode.validationTitleTooLong)) {
          _titleFocusNode.requestFocus();
        }
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            domainErrorToUiMessage(error),
            Directionality.of(context),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (BuildContext context, Widget? _) {
        final HabitFormViewModel vm = widget.viewModel;

        return PopScope<Object?>(
          canPop: !vm.isDirty,
          onPopInvokedWithResult: (bool didPop, Object? _) {
            if (!didPop) {
              _handleAttemptClose();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              leading: AppIconButton(
                icon: Icons.close,
                tooltip: 'Cancel',
                onPressed: _handleAttemptClose,
              ),
              title: Text(vm.isEditMode ? 'Edit habit' : 'New habit'),
            ),
            body: SafeArea(
              top: false,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  return _HabitFormBody(
                    viewModel: vm,
                    viewportWidth: constraints.maxWidth,
                    titleController: _titleController,
                    noteController: _noteController,
                    titleFocusNode: _titleFocusNode,
                    onPickTime: _handlePickTime,
                    onSubmit: _handleSubmit,
                    onCancel: _handleAttemptClose,
                    onBackToToday: widget.onBackToToday,
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

final class const _HabitFormBody({
  required final HabitFormViewModel viewModel,
  required final double viewportWidth,
  required final TextEditingController titleController,
  required final TextEditingController noteController,
  required final FocusNode titleFocusNode,
  required final VoidCallback onPickTime,
  required final VoidCallback onSubmit,
  required final VoidCallback onCancel,
  required final VoidCallback onBackToToday,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double horizontalPadding = responsiveHorizontalPadding(
      viewportWidth,
      tokens.spacingUnit,
    );

    if (viewModel.isHydrating) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: EdgeInsets.all(horizontalPadding),
            child: const AppSkeletonCard(
              lineCount: 4,
              showAvatar: true,
              semanticLabel: 'Loading habit form',
            ),
          ),
        ),
      );
    }

    if (viewModel.habitNotFound) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(horizontalPadding),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: AppEmptyStateCard(
              icon: Icons.search_off_outlined,
              title: 'Habit not found',
              description: 'This habit could not be found.',
              actionLabel: 'Back to Today',
              onAction: onBackToToday,
            ),
          ),
        ),
      );
    }

    final Widget formFields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (viewModel.generalError != null) ...<Widget>[
          AppErrorBanner(message: viewModel.generalError!),
          SizedBox(height: tokens.spacingUnit * 2),
        ],
        _HabitAppearancePreviewCard(
          title: viewModel.title,
          icon: viewModel.icon,
          color: viewModel.color,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        AppTextField(
          label: 'Habit name',
          hintText: 'e.g., Eat a healthy breakfast',
          controller: titleController,
          focusNode: titleFocusNode,
          errorText: viewModel.titleError,
          maxLength: kMaxHabitTitleLength,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          autofocus: !viewModel.isEditMode,
          enabled: !viewModel.isSubmitting,
          onChanged: viewModel.setTitle,
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppTextField(
          label: 'Note (optional)',
          hintText: 'Add a short cue, dosage, or goal',
          controller: noteController,
          errorText: viewModel.noteError,
          maxLines: 3,
          maxLength: kMaxHabitNoteLength,
          textCapitalization: TextCapitalization.sentences,
          enabled: !viewModel.isSubmitting,
          onChanged: viewModel.setNote,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        HabitIconPicker(
          selectedIcon: viewModel.icon,
          activeColor: viewModel.color,
          onSelected: viewModel.isSubmitting ? null : viewModel.setIcon,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        HabitColorPicker(
          selectedColor: viewModel.color,
          onSelected: viewModel.isSubmitting ? null : viewModel.setColor,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        Semantics(
          header: true,
          child: Text('Schedule', style: theme.textTheme.titleSmall),
        ),
        SizedBox(height: tokens.spacingUnit),
        AppChoiceChips<HabitFrequency>(
          semanticGroupLabel: 'Schedule frequency',
          selectedValue: viewModel.frequency,
          onSelected: viewModel.isSubmitting ? null : viewModel.setFrequency,
          options: const <AppChoiceOption<HabitFrequency>>[
            AppChoiceOption<HabitFrequency>(
              value: HabitFrequency.daily,
              label: 'Every day',
            ),
            AppChoiceOption<HabitFrequency>(
              value: HabitFrequency.specificWeekdays,
              label: 'Specific days',
            ),
          ],
        ),
        if (viewModel.frequency == HabitFrequency.specificWeekdays) ...<Widget>[
          SizedBox(height: tokens.spacingUnit * 1.25),
          _WeekdayPickerRow(
            selectedWeekdays: viewModel.selectedWeekdays,
            enabled: !viewModel.isSubmitting,
            onToggleWeekday: viewModel.toggleWeekday,
          ),
          if (viewModel.weekdaysError != null) ...<Widget>[
            SizedBox(height: tokens.spacingUnit * 0.75),
            _InlineValidationError(message: viewModel.weekdaysError!),
          ],
        ],
        if (viewModel.remindersSupported) ...<Widget>[
          SizedBox(height: tokens.spacingUnit * 2.5),
          _ReminderSectionCard(viewModel: viewModel, onPickTime: onPickTime),
        ],
        SizedBox(height: tokens.spacingUnit * 3),
        _FormActionsFooter(
          isEditMode: viewModel.isEditMode,
          isSubmitting: viewModel.isSubmitting,
          onSubmit: onSubmit,
          onCancel: onCancel,
        ),
      ],
    );

    final bool wrapInCard = viewportWidth >= 840;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        tokens.spacingUnit * 2,
        horizontalPadding,
        tokens.spacingUnit * 4,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: viewportWidth >= 840 ? 640 : 600,
          ),
          child: wrapInCard
              ? AppCard(
                  padding: EdgeInsets.all(tokens.spacingUnit * 3),
                  child: formFields,
                )
              : formFields,
        ),
      ),
    );
  }
}

final class const _HabitAppearancePreviewCard({
  required final String title,
  required final HabitIcon icon,
  required final HabitColor color,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final String trimmedTitle = title.trim();
    final bool hasTitle = trimmedTitle.isNotEmpty;
    final String displayTitle = hasTitle ? trimmedTitle : 'Your habit';

    return Semantics(
      container: true,
      liveRegion: false,
      label: 'Preview: $displayTitle, ${icon.label} icon, ${color.label} color',
      child: ExcludeSemantics(
        child: AppCard(
          elevated: true,
          padding: EdgeInsets.all(tokens.spacingUnit * 1.5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              HabitIconBadge(
                icon: icon,
                color: color,
                size: HabitIconBadgeSize.large,
              ),
              SizedBox(width: tokens.spacingUnit * 1.5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: hasTitle
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    SizedBox(height: tokens.spacingUnit * 0.25),
                    Text(
                      '${icon.label} · ${color.label}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _InlineValidationError({required final String message})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Semantics(
      liveRegion: true,
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.error_outline, size: 16, color: scheme.error),
          SizedBox(width: tokens.spacingUnit * 0.75),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ),
        ],
      ),
    );
  }
}

final class const _WeekdayPickerRow({
  required final Set<int> selectedWeekdays,
  required final bool enabled,
  required final ValueChanged<int> onToggleWeekday,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    // Monday-first ISO weekdays 1..7.
    return Semantics(
      container: true,
      label: 'Days of the week',
      child: Wrap(
        spacing: tokens.spacingUnit * 0.75,
        runSpacing: tokens.spacingUnit * 0.75,
        children: <Widget>[
          for (int isoWeekday = 1; isoWeekday <= 7; isoWeekday++)
            _WeekdayChip(
              isoWeekday: isoWeekday,
              selected: selectedWeekdays.contains(isoWeekday),
              enabled: enabled,
              scheme: scheme,
              onToggle: () => onToggleWeekday(isoWeekday),
            ),
        ],
      ),
    );
  }
}

final class const _WeekdayChip({
  required final int isoWeekday,
  required final bool selected,
  required final bool enabled,
  required final ColorScheme scheme,
  required final VoidCallback onToggle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final String fullDay = formatWeekdayFull(isoWeekday);
    final String shortDay = formatWeekdayShort(isoWeekday);

    return FilterChip(
      materialTapTargetSize: MaterialTapTargetSize.padded,
      selected: selected,
      label: Semantics(
        label: fullDay,
        excludeSemantics: true,
        child: Text(shortDay),
      ),
      side: BorderSide(
        color: selected ? scheme.primary : scheme.outline,
        width: 1,
      ),
      onSelected: enabled ? (bool _) => onToggle() : null,
    );
  }
}

final class const _ReminderSectionCard({
  required final HabitFormViewModel viewModel,
  required final VoidCallback onPickTime,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    final HabitReminder previewReminder = HabitReminder(
      hour: viewModel.reminderHour,
      minute: viewModel.reminderMinute,
    );
    final String formattedClock = formatReminderClock(context, previewReminder);
    final String cadenceLabel = viewModel.frequency == HabitFrequency.daily
        ? 'Every day'
        : 'On selected days';
    final String switchSubtitle = viewModel.reminderEnabled
        ? '$formattedClock · $cadenceLabel'
        : 'Off';

    return AppCard(
      padding: EdgeInsets.all(tokens.spacingUnit * 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Daily reminder', style: theme.textTheme.titleSmall),
            subtitle: Text(
              switchSubtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            value: viewModel.reminderEnabled,
            onChanged: viewModel.isSubmitting
                ? null
                : (bool value) {
                    unawaited(viewModel.setReminderEnabled(enabled: value));
                  },
          ),
          if (viewModel.reminderEnabled) ...<Widget>[
            SizedBox(height: tokens.spacingUnit),
            AppButton(
              label: '$formattedClock — Change time',
              leadingIcon: Icons.access_time,
              variant: AppButtonVariant.outline,
              expand: true,
              onPressed: viewModel.isSubmitting ? null : onPickTime,
            ),
            if (viewModel.reminderError != null) ...<Widget>[
              SizedBox(height: tokens.spacingUnit * 0.75),
              _InlineValidationError(message: viewModel.reminderError!),
            ],
            SizedBox(height: tokens.spacingUnit * 1.25),
            _ReminderPermissionGuidance(
              permissionStatus: viewModel.permissionStatus,
              exactAlarmStatus: viewModel.exactAlarmStatus,
              permissionBannerDismissed: viewModel.permissionBannerDismissed,
              exactAlarmBannerDismissed: viewModel.exactAlarmBannerDismissed,
              onRecheckPermission: () {
                unawaited(viewModel.recheckPermission());
              },
              onDismissPermissionBanner: viewModel.dismissPermissionBanner,
              onAllowExactAlarms: () {
                unawaited(viewModel.requestExactAlarmPermission());
              },
              onDismissExactAlarmBanner: viewModel.dismissExactAlarmBanner,
            ),
          ],
        ],
      ),
    );
  }
}

final class const _ReminderPermissionGuidance({
  required final NotificationPermissionStatus permissionStatus,
  required final ExactAlarmPermissionStatus exactAlarmStatus,
  required final bool permissionBannerDismissed,
  required final bool exactAlarmBannerDismissed,
  required final VoidCallback onRecheckPermission,
  required final VoidCallback onDismissPermissionBanner,
  required final VoidCallback onAllowExactAlarms,
  required final VoidCallback onDismissExactAlarmBanner,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    switch (permissionStatus) {
      case NotificationPermissionStatus.unsupported:
        return const SizedBox.shrink();

      case NotificationPermissionStatus.denied:
        if (!permissionBannerDismissed) {
          return _NotificationDeniedBanner(
            onRecheckPermission: onRecheckPermission,
            onDismiss: onDismissPermissionBanner,
          );
        }
        return Text(
          'Notifications are turned off in Settings. Turn them on to receive '
          '5-minute nudges.',
          style: mutedStyle,
        );

      case NotificationPermissionStatus.notDetermined:
        return Text(
          'Nudges every 5 minutes until done, skipped, snoozed, or midnight.',
          style: mutedStyle,
        );

      case NotificationPermissionStatus.granted:
        switch (exactAlarmStatus) {
          case ExactAlarmPermissionStatus.granted:
            return Text(
              'Vibrates and nudges every 5 minutes until done, skipped, '
              'snoozed, or midnight.',
              style: mutedStyle,
            );
          case ExactAlarmPermissionStatus.denied:
            if (!exactAlarmBannerDismissed) {
              return _ExactAlarmWarningBanner(
                onAllowExactAlarms: onAllowExactAlarms,
                onDismiss: onDismissExactAlarmBanner,
              );
            }
            return Text(
              'Using flexible timing — 5-minute nudges and snoozes may be '
              'delayed by Android.',
              style: mutedStyle,
            );
          case ExactAlarmPermissionStatus.notApplicable:
            return Text(
              'Alerts and nudges every 5 minutes until done, skipped, snoozed, '
              'or midnight. iOS may limit follow-up nudges when many reminders '
              'are active.',
              style: mutedStyle,
            );
        }
    }
  }
}

final class const _NotificationDeniedBanner({
  required final VoidCallback onRecheckPermission,
  required final VoidCallback onDismiss,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppSemanticColors semantics = AppSemanticColors.of(context);

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: semantics.warningContainer,
          borderRadius: BorderRadius.circular(tokens.radiusSm),
          border: Border.all(color: scheme.outline, width: 1),
        ),
        child: Padding(
          padding: EdgeInsets.all(tokens.spacingUnit * 1.25),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.notifications_off_outlined,
                    size: 18,
                    color: semantics.onWarningContainer,
                  ),
                  SizedBox(width: tokens.spacingUnit),
                  Expanded(
                    child: Text(
                      'Notifications are turned off for Daily Habits in device '
                      'Settings. Your reminder time will still be saved—turn '
                      'notifications on in Settings to receive alerts.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: semantics.onWarningContainer,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit),
              Wrap(
                spacing: tokens.spacingUnit,
                runSpacing: tokens.spacingUnit * 0.75,
                children: <Widget>[
                  AppButton(
                    label: 'Check again',
                    variant: AppButtonVariant.outline,
                    onPressed: onRecheckPermission,
                  ),
                  AppButton(
                    label: 'Dismiss',
                    variant: AppButtonVariant.ghost,
                    onPressed: onDismiss,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _ExactAlarmWarningBanner({
  required final VoidCallback onAllowExactAlarms,
  required final VoidCallback onDismiss,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppSemanticColors semantics = AppSemanticColors.of(context);

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: semantics.warningContainer,
          borderRadius: BorderRadius.circular(tokens.radiusSm),
          border: Border.all(color: scheme.outline, width: 1),
        ),
        child: Padding(
          padding: EdgeInsets.all(tokens.spacingUnit * 1.25),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.schedule_outlined,
                    size: 18,
                    color: semantics.onWarningContainer,
                  ),
                  SizedBox(width: tokens.spacingUnit),
                  Expanded(
                    child: Text(
                      'Reminders will still fire, but Android may delay '
                      '5-minute nudges and 30-minute snoozes unless exact '
                      'alarms are allowed.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: semantics.onWarningContainer,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit),
              Wrap(
                spacing: tokens.spacingUnit,
                runSpacing: tokens.spacingUnit * 0.75,
                children: <Widget>[
                  AppButton(
                    label: 'Allow exact alarms',
                    variant: AppButtonVariant.outline,
                    onPressed: onAllowExactAlarms,
                  ),
                  AppButton(
                    label: 'Dismiss',
                    variant: AppButtonVariant.ghost,
                    onPressed: onDismiss,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _FormActionsFooter({
  required final bool isEditMode,
  required final bool isSubmitting,
  required final VoidCallback onSubmit,
  required final VoidCallback onCancel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool sideBySide = constraints.maxWidth >= 380 && scaledFont < 22;

        if (sideBySide) {
          return Row(
            children: <Widget>[
              AppButton(
                label: 'Cancel',
                variant: AppButtonVariant.ghost,
                onPressed: isSubmitting ? null : onCancel,
              ),
              SizedBox(width: tokens.spacingUnit * 1.5),
              Expanded(
                child: AppButton(
                  label: isEditMode ? 'Save changes' : 'Save habit',
                  variant: AppButtonVariant.primary,
                  isLoading: isSubmitting,
                  expand: true,
                  onPressed: onSubmit,
                ),
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppButton(
              label: isEditMode ? 'Save changes' : 'Save habit',
              variant: AppButtonVariant.primary,
              isLoading: isSubmitting,
              expand: true,
              onPressed: onSubmit,
            ),
            SizedBox(height: tokens.spacingUnit),
            AppButton(
              label: 'Cancel',
              variant: AppButtonVariant.ghost,
              expand: true,
              onPressed: isSubmitting ? null : onCancel,
            ),
          ],
        );
      },
    );
  }
}
