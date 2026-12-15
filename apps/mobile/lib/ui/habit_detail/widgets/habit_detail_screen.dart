import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_streak_summary.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/result.dart';
import '../../core/themes/design_tokens.dart';
import '../../core/ui/app_buttons.dart';
import '../../core/ui/app_feedback_states.dart';
import '../../core/ui/app_habit_appearance.dart';
import '../../core/ui/app_surfaces.dart';
import '../../shared/habit_calendar_widgets.dart';
import '../../shared/habit_formatters.dart';
import '../../shared/storage_recovery_view.dart';
import '../view_models/habit_detail_view_model.dart';

enum _DetailSheetAction { archive, restore, delete }

/// Habit Detail (`/habits/:habitId`) screen presenting metadata, streak
/// metrics, 7-day strip, and interactive (or archived read-only) monthly
/// calendar.
final class const HabitDetailScreen({
  /// ViewModel bound to the target habit ID.
  required final HabitDetailViewModel viewModel,

  /// Callback returning to the caller screen (or `/` fallback).
  required final VoidCallback onBack,

  /// Callback navigating directly back to Today (`/`).
  required final VoidCallback onBackToToday,

  /// Callback opening `/habits/:habitId/edit`.
  required final VoidCallback onEdit,
  super.key,
}) extends StatefulWidget {
  /// Creates a [HabitDetailScreen].
  this;

  @override
  State<HabitDetailScreen> createState() => _HabitDetailScreenState();
}

final class _HabitDetailScreenState extends State<HabitDetailScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.viewModel.loadPermissionStatus());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.viewModel.recheckPermissionsOnResume());
    }
  }

  @override
  void didUpdateWidget(HabitDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      unawaited(widget.viewModel.loadPermissionStatus());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _handleDayTap(LocalDate date) async {
    final Habit? habit = widget.viewModel.habit;
    if (habit == null) {
      return;
    }
    final HabitTodayStatus previousStatus = widget.viewModel.snapshot.statusOn(
      habit.id,
      date,
    );
    final Result<bool> result = await widget.viewModel.toggleDate(date);
    if (!mounted) {
      return;
    }

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case Ok<bool>(value: final bool nowCompleted):
        final String dayLabel = date == widget.viewModel.today
            ? 'today'
            : formatShortMonthDay(date);
        final String message = nowCompleted
            ? "Marked '${habit.title}' done for $dayLabel"
            : "Unchecked '${habit.title}' for $dayLabel";
        showAppSnackBar(
          messenger: messenger,
          message: message,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              unawaited(
                _handleUndoDayTap(
                  messenger: messenger,
                  date: date,
                  previousStatus: previousStatus,
                ),
              );
            },
          ),
        );
      case Error<bool>(:final Exception error):
        showAppSnackBar(
          messenger: messenger,
          message: domainErrorToUiMessage(error),
        );
    }
  }

  Future<void> _handleUndoDayTap({
    required ScaffoldMessengerState messenger,
    required LocalDate date,
    required HabitTodayStatus previousStatus,
  }) async {
    final Result<HabitTodayStatus> undoResult = await widget.viewModel
        .restoreDateStatus(date: date, previousStatus: previousStatus);
    if (!messenger.mounted) {
      return;
    }
    if (undoResult case Error<HabitTodayStatus>(:final Exception error)) {
      showAppSnackBar(
        messenger: messenger,
        message: domainErrorToUiMessage(error),
      );
    }
  }

  Future<void> _openMoreActionsSheet(Habit habit) async {
    final _DetailSheetAction? action =
        await showAppModalSheet<_DetailSheetAction>(
          context: context,
          title: 'Habit actions',
          bodyBuilder: (BuildContext sheetContext) {
            return _HabitActionsSheetBody(
              isArchived: habit.isArchived,
              onArchiveOrRestore: () => popOwnModalRoute<_DetailSheetAction>(
                sheetContext,
                habit.isArchived
                    ? _DetailSheetAction.restore
                    : _DetailSheetAction.archive,
              ),
              onDelete: () => popOwnModalRoute<_DetailSheetAction>(
                sheetContext,
                _DetailSheetAction.delete,
              ),
            );
          },
        );
    if (action == null || !mounted) {
      return;
    }

    switch (action) {
      case _DetailSheetAction.archive:
        await _archiveHabit(habit);
      case _DetailSheetAction.restore:
        await _restoreHabit(habit);
      case _DetailSheetAction.delete:
        await _confirmAndDeleteHabit(habit);
    }
  }

  Future<void> _archiveHabit(Habit habit) async {
    final Result<Habit> result = await widget.viewModel.archiveHabit();
    if (!mounted) {
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case Ok<Habit>():
        showAppSnackBar(
          messenger: messenger,
          message: "Archived '${habit.title}'",
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              unawaited(_handleUndoArchive(messenger));
            },
          ),
        );
      case Error<Habit>(:final Exception error):
        _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _handleUndoArchive(ScaffoldMessengerState messenger) async {
    final Result<Habit> undoResult = await widget.viewModel.restoreHabit();
    if (!messenger.mounted) {
      return;
    }
    if (undoResult case Error<Habit>(:final Exception error)) {
      showAppSnackBar(
        messenger: messenger,
        message: domainErrorToUiMessage(error),
      );
    }
  }

  Future<void> _restoreHabit(Habit habit) async {
    final Result<Habit> result = await widget.viewModel.restoreHabit();
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok<Habit>():
        _showMessage("Restored '${habit.title}'");
      case Error<Habit>(:final Exception error):
        _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _confirmAndDeleteHabit(Habit habit) async {
    final bool? confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Delete habit permanently?',
      message:
          "Delete '${habit.title}' permanently? This removes the habit and "
          'all of its completion history from this device. This cannot be '
          'undone.',
      confirmLabel: 'Delete permanently',
      cancelLabel: 'Cancel',
      isDestructive: true,
    );
    if (confirmed != true || !mounted) {
      return;
    }

    final Result<void> result = await widget.viewModel.deleteHabit();
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok<void>():
        widget.onBack();
      case Error<void>(:final Exception error):
        _showMessage(domainErrorToUiMessage(error));
    }
  }

  void _showMessage(String message) {
    showAppSnackBar(messenger: ScaffoldMessenger.of(context), message: message);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (BuildContext context, Widget? _) {
        final Habit? habit = widget.viewModel.habit;

        return Scaffold(
          appBar: AppBar(
            leading: AppIconButton(
              icon: Icons.arrow_back,
              tooltip: 'Back',
              onPressed: widget.onBack,
            ),
            title: Text(
              habit?.title ?? 'Habit details',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: <Widget>[
              if (habit != null && !habit.isArchived)
                AppIconButton(
                  icon: Icons.edit_outlined,
                  tooltip: 'Edit habit',
                  onPressed: widget.onEdit,
                ),
              if (habit != null)
                AppIconButton(
                  icon: Icons.more_vert,
                  tooltip: 'More habit actions',
                  onPressed: () => _openMoreActionsSheet(habit),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return _HabitDetailBody(
                  viewModel: widget.viewModel,
                  viewportWidth: constraints.maxWidth,
                  onBackToToday: widget.onBackToToday,
                  onDayTap: _handleDayTap,
                  onRestoreHabit: () {
                    if (habit != null) {
                      _restoreHabit(habit);
                    }
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }
}

final class const _HabitActionsSheetBody({
  required final bool isArchived,
  required final VoidCallback onArchiveOrRestore,
  required final VoidCallback onDelete,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppButton(
          label: isArchived ? 'Restore habit' : 'Archive habit',
          leadingIcon: isArchived
              ? Icons.unarchive_outlined
              : Icons.archive_outlined,
          variant: AppButtonVariant.secondary,
          expand: true,
          onPressed: onArchiveOrRestore,
        ),
        SizedBox(height: tokens.spacingUnit * 1.25),
        AppButton(
          label: 'Delete permanently',
          leadingIcon: Icons.delete_outline,
          variant: AppButtonVariant.destructive,
          expand: true,
          onPressed: onDelete,
        ),
      ],
    );
  }
}

final class const _HabitDetailBody({
  required final HabitDetailViewModel viewModel,
  required final double viewportWidth,
  required final VoidCallback onBackToToday,
  required final ValueChanged<LocalDate> onDayTap,
  required final VoidCallback onRestoreHabit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double horizontalPadding = compactCalendarHorizontalPadding(
      viewportWidth,
      tokens.spacingUnit,
    );

    if (viewModel.health is StorageHealthCorrupted) {
      return StorageCorruptedRecoveryView(
        isBusy: viewModel.isRecovering,
        onRetryLoad: () {
          unawaited(viewModel.retryLoad());
        },
        onConfirmedReset: () async {
          await viewModel.resetCorruptedStorage();
        },
      );
    }

    if (viewModel.loadError != null && viewModel.snapshot.habits.isEmpty) {
      return StorageReadFailedView(
        message: viewModel.loadError!.userMessage,
        onRetry: () {
          unawaited(viewModel.retryLoad());
        },
      );
    }

    if (viewModel.health is StorageHealthLoading) {
      return _HabitDetailLoadingSkeletons(horizontalPadding: horizontalPadding);
    }

    final Habit? habit = viewModel.habit;
    final HabitStreakSummary? summary = viewModel.streakSummary;
    if (habit == null || summary == null) {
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

    final String? calendarHint;
    if (habit.isArchived) {
      calendarHint = 'Archived habit — restore to edit check-ins';
    } else if (summary.totalCompletions == 0) {
      calendarHint = 'Tap today to log your first check-in';
    } else {
      calendarHint = null;
    }

    final Widget overviewColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (habit.isArchived) ...<Widget>[
          _ArchivedReadOnlyBanner(onRestoreHabit: onRestoreHabit),
          SizedBox(height: tokens.spacingUnit * 2),
        ],
        _HabitOverviewCard(
          habit: habit,
          permissionStatus: viewModel.permissionStatus,
          exactAlarmStatus: viewModel.exactAlarmStatus,
          onAllowExactAlarms: () {
            unawaited(viewModel.requestExactAlarmPermission());
          },
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        _HabitMetricsGrid(
          summary: summary,
          completionRate30d: viewModel.completionRate30d,
        ),
      ],
    );

    final Widget calendarColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HabitSevenDayStripCard(
          today: viewModel.today,
          habit: habit,
          completionsByDate: viewModel.snapshot.completionsByDate,
          skippedTodayHabitIds: viewModel.snapshot.skippedHabitIdsOn(
            viewModel.today,
          ),
          onDayTap: habit.isArchived ? null : onDayTap,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        HabitMonthCalendarCard(
          displayedYear: viewModel.displayedYear,
          displayedMonth: viewModel.displayedMonth,
          today: viewModel.today,
          habit: habit,
          completionsByDate: viewModel.snapshot.completionsByDate,
          skippedTodayHabitIds: viewModel.snapshot.skippedHabitIdsOn(
            viewModel.today,
          ),
          onPreviousMonth: viewModel.previousMonth,
          onNextMonth: viewModel.nextMonth,
          onDayTap: habit.isArchived ? null : onDayTap,
          footerHint: calendarHint,
        ),
      ],
    );

    if (viewportWidth >= 840) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              flex: 5,
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(vertical: tokens.spacingUnit * 2),
                child: overviewColumn,
              ),
            ),
            SizedBox(width: tokens.spacingUnit * 2.5),
            Expanded(
              flex: 6,
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(vertical: tokens.spacingUnit * 2),
                child: calendarColumn,
              ),
            ),
          ],
        ),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: viewportWidth >= 600 ? 720 : double.infinity,
        ),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            tokens.spacingUnit * 1.5,
            horizontalPadding,
            tokens.spacingUnit * 4,
          ),
          children: <Widget>[
            overviewColumn,
            SizedBox(height: tokens.spacingUnit * 2),
            calendarColumn,
          ],
        ),
      ),
    );
  }
}

final class const _HabitDetailLoadingSkeletons({
  required final double horizontalPadding,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: tokens.spacingUnit * 1.5,
          ),
          children: <Widget>[
            const AppSkeletonCard(
              lineCount: 3,
              showAvatar: true,
              semanticLabel: 'Loading habit overview',
            ),
            SizedBox(height: tokens.spacingUnit * 2),
            const AppSkeletonCard(
              lineCount: 2,
              showAvatar: false,
              semanticLabel: 'Loading streak stats',
            ),
            SizedBox(height: tokens.spacingUnit * 2),
            const AppSkeletonCard(
              lineCount: 5,
              showAvatar: false,
              semanticLabel: 'Loading habit calendar',
            ),
          ],
        ),
      ),
    );
  }
}

final class const _ArchivedReadOnlyBanner({
  required final VoidCallback onRestoreHabit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppSemanticColors semantics = AppSemanticColors.of(context);

    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: semantics.warningContainer,
          borderRadius: BorderRadius.circular(tokens.radiusMd),
          border: Border.all(color: scheme.outline, width: 1),
        ),
        child: Padding(
          padding: EdgeInsets.all(tokens.spacingUnit * 1.75),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.archive_outlined,
                    color: semantics.onWarningContainer,
                  ),
                  SizedBox(width: tokens.spacingUnit * 1.25),
                  Expanded(
                    child: Text(
                      'This habit is archived. History is read-only until you '
                      'restore it.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: semantics.onWarningContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              AppButton(
                label: 'Restore habit',
                variant: AppButtonVariant.outline,
                leadingIcon: Icons.unarchive_outlined,
                onPressed: onRestoreHabit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _HabitOverviewCard({
  required final Habit habit,
  required final NotificationPermissionStatus permissionStatus,
  required final ExactAlarmPermissionStatus exactAlarmStatus,
  required final VoidCallback onAllowExactAlarms,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double viewportWidth = MediaQuery.sizeOf(context).width;
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
    final HabitIconBadgeSize badgeSize = viewportWidth < 360 && scaledFont >= 24
        ? HabitIconBadgeSize.medium
        : HabitIconBadgeSize.large;

    final bool showReminderRow =
        permissionStatus != NotificationPermissionStatus.unsupported;
    final bool showExactAlarmCard =
        !habit.isArchived &&
        habit.reminder != null &&
        permissionStatus == NotificationPermissionStatus.granted &&
        exactAlarmStatus == ExactAlarmPermissionStatus.denied;

    final String reminderValue;
    Widget? reminderTrailing;
    if (habit.reminder == null) {
      reminderValue = 'Off';
    } else {
      final String clock = formatReminderClock(context, habit.reminder!);
      final String baseScheduleText =
          habit.schedule.frequency == HabitFrequency.daily
          ? '$clock daily'
          : '$clock on scheduled days';
      if (permissionStatus == NotificationPermissionStatus.denied) {
        reminderValue = '$clock (Notifications off in Settings)';
        reminderTrailing = const AppStatusBadge(
          label: 'Off in Settings',
          tone: AppStatusTone.warning,
        );
      } else if (showExactAlarmCard) {
        reminderValue = '$baseScheduleText · Flexible timing';
        reminderTrailing = const AppStatusBadge(
          label: 'Flexible timing',
          tone: AppStatusTone.warning,
        );
      } else {
        reminderValue = baseScheduleText;
      }
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              HabitIconBadge(
                icon: habit.icon,
                color: habit.color,
                size: badgeSize,
                muted: habit.isArchived,
              ),
              SizedBox(width: tokens.spacingUnit * 1.5),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    habit.title,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
              ),
            ],
          ),
          if (habit.note.isNotEmpty) ...<Widget>[
            SizedBox(height: tokens.spacingUnit),
            Text(
              habit.note,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          SizedBox(height: tokens.spacingUnit * 1.5),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          SizedBox(height: tokens.spacingUnit * 0.5),
          AppKeyValueRow(
            leadingIcon: Icons.repeat,
            label: 'Schedule',
            value: formatScheduleSummary(habit.schedule),
          ),
          if (showReminderRow)
            AppKeyValueRow(
              leadingIcon: Icons.notifications_none,
              label: 'Reminder',
              value: reminderValue,
              trailing: reminderTrailing,
            ),
          AppKeyValueRow(
            leadingIcon: Icons.event_outlined,
            label: 'Started',
            value: formatFullMonthDayYear(habit.createdLocalDate),
          ),
          if (showExactAlarmCard) ...<Widget>[
            SizedBox(height: tokens.spacingUnit),
            _HabitDetailExactAlarmCard(onAllowExactAlarms: onAllowExactAlarms),
          ],
        ],
      ),
    );
  }
}

final class const _HabitDetailExactAlarmCard({
  required final VoidCallback onAllowExactAlarms,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppSemanticColors semantics = AppSemanticColors.of(context);

    return Semantics(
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
                      'Allow exact alarms for on-time 5-minute nudges and '
                      '30-minute snoozes.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: semantics.onWarningContainer,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit),
              AppButton(
                label: 'Allow exact alarms',
                variant: AppButtonVariant.outline,
                onPressed: onAllowExactAlarms,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _HabitMetricsGrid({
  required final HabitStreakSummary summary,
  required final int? completionRate30d,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
    final String rateText = completionRate30d == null
        ? '—'
        : '$completionRate30d%';

    final List<Widget> tiles = <Widget>[
      _DetailMetricTile(
        label: 'Current streak',
        value: formatStreakDays(summary.currentStreak),
      ),
      _DetailMetricTile(
        label: 'Best streak',
        value: formatStreakDays(summary.bestStreak),
      ),
      _DetailMetricTile(label: '30-day rate', value: rateText),
      _DetailMetricTile(
        label: 'Total check-ins',
        value: '${summary.totalCompletions}',
      ),
    ];

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (constraints.maxWidth < 280 || scaledFont >= 26) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (int i = 0; i < tiles.length; i++) ...<Widget>[
                tiles[i],
                if (i < tiles.length - 1) SizedBox(height: tokens.spacingUnit),
              ],
            ],
          );
        }

        return Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: tiles[0]),
                SizedBox(width: tokens.spacingUnit),
                Expanded(child: tiles[1]),
              ],
            ),
            SizedBox(height: tokens.spacingUnit),
            Row(
              children: <Widget>[
                Expanded(child: tiles[2]),
                SizedBox(width: tokens.spacingUnit),
                Expanded(child: tiles[3]),
              ],
            ),
          ],
        );
      },
    );
  }
}

final class const _DetailMetricTile({
  required final String label,
  required final String value,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return AppCard(
      padding: EdgeInsets.all(tokens.spacingUnit * 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          SizedBox(height: tokens.spacingUnit * 0.5),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
