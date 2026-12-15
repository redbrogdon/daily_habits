import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../domain/models/daily_progress_summary.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_streak_summary.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/result.dart';
import '../../core/themes/design_tokens.dart';
import '../../core/themes/habit_color_palette.dart';
import '../../core/ui/app_buttons.dart';
import '../../core/ui/app_feedback_states.dart';
import '../../core/ui/app_habit_appearance.dart';
import '../../core/ui/app_surfaces.dart';
import '../../shared/habit_calendar_widgets.dart';
import '../../shared/habit_checkin_toggle.dart';
import '../../shared/habit_formatters.dart';
import '../../shared/habit_skip_toggle.dart';
import '../../shared/storage_recovery_view.dart';
import '../view_models/today_view_model.dart';

/// Primary Today Checklist (`/`) screen.
final class const TodayScreen({
  /// ViewModel supplying Today state, check-in actions, and direct reordering.
  required final TodayViewModel viewModel,

  /// Callback navigating to the blank Create Habit screen (`/habits/new`).
  required final VoidCallback onCreateHabit,

  /// Callback navigating to Habit Detail (`/habits/:habitId`).
  required final ValueChanged<String> onOpenHabitDetail,

  /// Callback navigating to archived habits (`/manage?filter=archived`).
  required final VoidCallback onViewArchivedHabits,

  /// Optional debug-only callback opening `/dev/design-system`.
  final VoidCallback? onOpenDesignSystem,
  super.key,
}) extends StatelessWidget {
  /// Creates a [TodayScreen].
  this;

  void _announceReorder(BuildContext context) {
    final String message = viewModel.lastReorderAnnouncement;
    if (message.isEmpty || !context.mounted) {
      return;
    }
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        Directionality.of(context),
      ),
    );
  }

  Future<void> _handleMoveScheduled({
    required BuildContext context,
    required Habit habit,
    required int delta,
  }) async {
    final Result<List<Habit>> result = await viewModel.moveScheduledHabitBy(
      habitId: habit.id,
      delta: delta,
    );
    if (!context.mounted) {
      return;
    }
    switch (result) {
      case Ok<List<Habit>>():
        _announceReorder(context);
      case Error<List<Habit>>(:final Exception error):
        showAppSnackBar(
          messenger: ScaffoldMessenger.of(context),
          message: domainErrorToUiMessage(error),
        );
    }
  }

  Future<void> _handleToggle(BuildContext context, TodayHabitItem item) async {
    final LocalDate targetDate = viewModel.today;
    final HabitTodayStatus previousStatus = item.todayStatus;
    final Result<bool> result = await viewModel.toggleHabitToday(item.habit.id);
    if (!context.mounted) {
      return;
    }

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case Ok<bool>(value: final bool nowCompleted):
        final String message = nowCompleted
            ? "Marked '${item.habit.title}' done"
            : "Unchecked '${item.habit.title}'";
        showAppSnackBar(
          messenger: messenger,
          message: message,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              unawaited(
                _handleUndoStatus(
                  messenger: messenger,
                  habitId: item.habit.id,
                  targetDate: targetDate,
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

  Future<void> _handleToggleSkip(
    BuildContext context,
    TodayHabitItem item,
  ) async {
    final LocalDate targetDate = viewModel.today;
    final HabitTodayStatus previousStatus = item.todayStatus;
    final Result<HabitTodayStatus> result = await viewModel.toggleSkipToday(
      item.habit.id,
    );
    if (!context.mounted) {
      return;
    }

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case Ok<HabitTodayStatus>(value: final HabitTodayStatus nowStatus):
        final String message = nowStatus == HabitTodayStatus.skipped
            ? "Skipped '${item.habit.title}' for today"
            : "Cleared skip for '${item.habit.title}'";
        showAppSnackBar(
          messenger: messenger,
          message: message,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              unawaited(
                _handleUndoStatus(
                  messenger: messenger,
                  habitId: item.habit.id,
                  targetDate: targetDate,
                  previousStatus: previousStatus,
                ),
              );
            },
          ),
        );
      case Error<HabitTodayStatus>(:final Exception error):
        showAppSnackBar(
          messenger: messenger,
          message: domainErrorToUiMessage(error),
        );
    }
  }

  Future<void> _handleUndoStatus({
    required ScaffoldMessengerState messenger,
    required String habitId,
    required LocalDate targetDate,
    required HabitTodayStatus previousStatus,
  }) async {
    final Result<HabitTodayStatus> undoResult = await viewModel
        .restoreHabitStatusOnDate(
          habitId: habitId,
          date: targetDate,
          previousStatus: previousStatus,
        );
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

  @override
  Widget build(BuildContext context) {
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
    final double toolbarHeight = scaledFont >= 22 ? 84 : 68;

    return ListenableBuilder(
      listenable: viewModel,
      builder: (BuildContext context, Widget? _) {
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double viewportWidth = constraints.maxWidth;
            final bool isStorageReady = viewModel.health is StorageHealthReady;
            final bool showReorderToggle =
                isStorageReady && viewModel.canReorderScheduledToday;
            final bool showAppBarNewButton =
                isStorageReady && viewportWidth >= 600 && scaledFont < 22;

            return Scaffold(
              appBar: AppBar(
                toolbarHeight: toolbarHeight,
                title: _TodayAppBarTitle(
                  formattedDate: formatHeaderDate(viewModel.today),
                ),
                actions: <Widget>[
                  if (showReorderToggle)
                    AppIconButton(
                      icon: viewModel.isReorderControlsVisible
                          ? Icons.check
                          : Icons.swap_vert,
                      tooltip: viewModel.isReorderControlsVisible
                          ? 'Done reordering'
                          : 'Reorder habits',
                      isSelected: viewModel.isReorderControlsVisible,
                      onPressed: viewModel.toggleReorderControls,
                    ),
                  if (kDebugMode && onOpenDesignSystem != null)
                    AppIconButton(
                      icon: Icons.palette_outlined,
                      tooltip: 'Design System Workbench',
                      onPressed: onOpenDesignSystem,
                    ),
                  if (showAppBarNewButton)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: AppButton(
                        label: 'New habit',
                        leadingIcon: Icons.add,
                        variant: AppButtonVariant.primary,
                        onPressed: onCreateHabit,
                      ),
                    ),
                ],
              ),
              body: SafeArea(
                top: false,
                child: _TodayBody(
                  viewModel: viewModel,
                  viewportWidth: viewportWidth,
                  onCreateHabit: onCreateHabit,
                  onOpenHabitDetail: onOpenHabitDetail,
                  onViewArchivedHabits: onViewArchivedHabits,
                  onToggleItem: (TodayHabitItem item) =>
                      _handleToggle(context, item),
                  onToggleSkipItem: (TodayHabitItem item) =>
                      _handleToggleSkip(context, item),
                  onMoveScheduled: (Habit habit, int delta) =>
                      _handleMoveScheduled(
                        context: context,
                        habit: habit,
                        delta: delta,
                      ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

final class const _TodayAppBarTitle({required final String formattedDate})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Semantics(
      header: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Today',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge,
          ),
          Text(
            formattedDate,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

final class const _TodayBody({
  required final TodayViewModel viewModel,
  required final double viewportWidth,
  required final VoidCallback onCreateHabit,
  required final ValueChanged<String> onOpenHabitDetail,
  required final VoidCallback onViewArchivedHabits,
  required final ValueChanged<TodayHabitItem> onToggleItem,
  required final ValueChanged<TodayHabitItem> onToggleSkipItem,
  required final void Function(Habit habit, int delta) onMoveScheduled,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double horizontalPadding = responsiveHorizontalPadding(
      viewportWidth,
      tokens.spacingUnit,
    );
    final double maxContentWidth = viewportWidth >= 840 ? 760 : 680;

    final StorageHealthState health = viewModel.health;
    if (health is StorageHealthCorrupted) {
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

    if (health is StorageHealthLoading) {
      return _TodayLoadingSkeletons(
        horizontalPadding: horizontalPadding,
        maxContentWidth: maxContentWidth,
      );
    }

    // First-run empty state: NO starter suggestion chips; single Create CTA.
    if (viewModel.activeHabits.isEmpty && viewModel.archivedHabits.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: tokens.spacingUnit * 2,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: AppEmptyStateCard(
              icon: Icons.wb_sunny_outlined,
              title: 'Start your daily rhythm',
              description:
                  'Create a simple habit to check off each day and watch your '
                  'consistency grow.',
              actionLabel: 'Create a habit',
              onAction: onCreateHabit,
            ),
          ),
        ),
      );
    }

    // All-archived empty state.
    if (viewModel.activeHabits.isEmpty && viewModel.archivedHabits.isNotEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: tokens.spacingUnit * 2,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppEmptyStateCard(
                  icon: Icons.inventory_2_outlined,
                  title: 'No active habits',
                  description:
                      'Your habits are currently archived. Create a new habit '
                      'or restore one from Manage.',
                  actionLabel: 'Create a habit',
                  onAction: onCreateHabit,
                ),
                SizedBox(height: tokens.spacingUnit * 1.25),
                Center(
                  child: AppButton(
                    label: 'View archived habits',
                    variant: AppButtonVariant.ghost,
                    onPressed: onViewArchivedHabits,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final DailyProgressSummary summary = viewModel.progressSummary;
    final List<TodayHabitItem> scheduledItems = viewModel.scheduledTodayHabits;
    final List<TodayHabitItem> unscheduledItems =
        viewModel.unscheduledTodayHabits;
    final EdgeInsets listPadding = EdgeInsets.fromLTRB(
      horizontalPadding,
      tokens.spacingUnit * 1.5,
      horizontalPadding,
      // Extra bottom inset keeps final cards clear of the compact FAB.
      viewportWidth < 600 ? 96 : tokens.spacingUnit * 4,
    );

    final bool canReorder = scheduledItems.length > 1;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: ListView(
          padding: listPadding,
          children: <Widget>[
            _DailyProgressCard(summary: summary),
            SizedBox(height: tokens.spacingUnit * 2),
            for (
              int index = 0;
              index < scheduledItems.length;
              index++
            ) ...<Widget>[
              _TodayHabitCard(
                key: ValueKey<String>(scheduledItems[index].habit.id),
                item: scheduledItems[index],
                index: index,
                totalCount: scheduledItems.length,
                canReorder: canReorder,
                showMoveButtons: viewModel.isReorderControlsVisible,
                showReminder: viewModel.remindersSupported,
                onToggle: () => onToggleItem(scheduledItems[index]),
                onToggleSkip: () => onToggleSkipItem(scheduledItems[index]),
                onOpenDetail: () =>
                    onOpenHabitDetail(scheduledItems[index].habit.id),
                onMoveUp: canReorder && index > 0
                    ? () => onMoveScheduled(scheduledItems[index].habit, -1)
                    : null,
                onMoveDown: canReorder && index < scheduledItems.length - 1
                    ? () => onMoveScheduled(scheduledItems[index].habit, 1)
                    : null,
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
            ],
            if (unscheduledItems.isNotEmpty) ...<Widget>[
              SizedBox(height: tokens.spacingUnit),
              _UnscheduledTodaySection(
                items: unscheduledItems,
                expanded: viewModel.unscheduledExpanded,
                showReminder: viewModel.remindersSupported,
                onToggleExpanded: viewModel.toggleUnscheduledExpanded,
                onToggleItem: onToggleItem,
                onOpenHabitDetail: onOpenHabitDetail,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

final class const _TodayLoadingSkeletons({
  required final double horizontalPadding,
  required final double maxContentWidth,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: tokens.spacingUnit * 1.5,
          ),
          children: <Widget>[
            const AppSkeletonCard(
              lineCount: 2,
              showAvatar: false,
              semanticLabel: 'Loading daily progress',
            ),
            SizedBox(height: tokens.spacingUnit * 2),
            const AppSkeletonCard(
              lineCount: 2,
              showAvatar: true,
              semanticLabel: 'Loading habit',
            ),
            SizedBox(height: tokens.spacingUnit * 1.25),
            const AppSkeletonCard(
              lineCount: 2,
              showAvatar: true,
              semanticLabel: 'Loading habit',
            ),
            SizedBox(height: tokens.spacingUnit * 1.25),
            const AppSkeletonCard(
              lineCount: 2,
              showAvatar: true,
              semanticLabel: 'Loading habit',
            ),
          ],
        ),
      ),
    );
  }
}

final class const _DailyProgressCard({
  required final DailyProgressSummary summary,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);

    if (summary.isRestDay) {
      return AppCard(
        elevated: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: tokens.spacingUnit,
              runSpacing: tokens.spacingUnit * 0.75,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text('Rest day', style: theme.textTheme.titleMedium),
                if (summary.bonusCompletedCount > 0)
                  AppStatusBadge(
                    label: '+${summary.bonusCompletedCount} bonus',
                    tone: AppStatusTone.success,
                  ),
              ],
            ),
            SizedBox(height: tokens.spacingUnit * 0.5),
            Text(
              'No habits scheduled for today.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final bool allDone = summary.completionPercent == 100;

    return AppCard(
      elevated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: tokens.spacingUnit,
            runSpacing: tokens.spacingUnit * 0.75,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                '${summary.completedScheduledCount} of '
                '${summary.scheduledCount} done',
                style: theme.textTheme.titleMedium,
              ),
              AppStatusBadge(
                label: '${summary.completionPercent}%',
                tone: allDone ? AppStatusTone.success : AppStatusTone.neutral,
              ),
              if (summary.bonusCompletedCount > 0)
                AppStatusBadge(
                  label: '+${summary.bonusCompletedCount} bonus',
                  tone: AppStatusTone.success,
                ),
            ],
          ),
          SizedBox(height: tokens.spacingUnit * 1.5),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: summary.progressValue),
            duration: disableAnimations ? Duration.zero : tokens.motionStandard,
            curve: tokens.motionCurve,
            builder: (BuildContext context, double animatedValue, Widget? _) {
              return LinearProgressIndicator(
                value: animatedValue,
                minHeight: 8,
                borderRadius: BorderRadius.circular(tokens.radiusSm),
                color: scheme.primary,
                backgroundColor: scheme.primaryContainer,
                semanticsLabel: 'Daily habit completion progress',
                // Flutter 3.50 material_ui requires a numeric string ("0"-"100").
                semanticsValue: '${summary.completionPercent}',
              );
            },
          ),
          if (allDone) ...<Widget>[
            SizedBox(height: tokens.spacingUnit),
            Text(
              'All scheduled habits complete for today.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

final class const _TodayHabitCard({
  required final TodayHabitItem item,
  required final VoidCallback onToggle,
  required final VoidCallback onOpenDetail,
  final VoidCallback? onToggleSkip,
  final int index = 0,
  final int totalCount = 1,
  final bool canReorder = false,
  final bool showMoveButtons = false,
  final VoidCallback? onMoveUp,
  final VoidCallback? onMoveDown,
  final bool showScheduleCaption = false,
  final bool showReminder = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final Habit habit = item.habit;
    final HabitStreakSummary streak = item.streakSummary;
    final HabitColorTokens colorTokens = habitColorTokensFor(
      context,
      habit.color,
    );
    final double viewportWidth = MediaQuery.sizeOf(context).width;
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
    final bool showSkipToggle = item.isScheduledToday && onToggleSkip != null;
    final bool useActionFooter =
        showSkipToggle && viewportWidth < 380 && scaledFont >= 22;
    final HabitIconBadgeSize badgeSize =
        useActionFooter || (viewportWidth < 360 && scaledFont >= 24)
        ? HabitIconBadgeSize.small
        : HabitIconBadgeSize.medium;

    final int last7Completed = streak.last7Days
        .where((HabitDayStatus s) => s.state == HabitDayState.completed)
        .length;
    final int last7Scheduled = streak.last7Days
        .where(
          (HabitDayStatus s) =>
              s.state == HabitDayState.completed ||
              s.state == HabitDayState.pending ||
              s.state == HabitDayState.missed,
        )
        .length;

    final String toggleLabel = item.isCompletedToday
        ? "Uncheck '${habit.title}' for today"
        : "Mark '${habit.title}' as done for today";
    final String skipLabel = item.isSkippedToday
        ? "Undo skip for '${habit.title}' today"
        : "Skip '${habit.title}' for today";
    final String statusText;
    if (item.isCompletedToday) {
      statusText = ', done';
    } else if (item.isSkippedToday) {
      statusText = ', skipped';
    } else {
      statusText = '';
    }
    final String reminderText = !showReminder || habit.reminder == null
        ? ''
        : ', reminder ${formatReminderClock(context, habit.reminder!)}';
    final String streakText = streak.currentStreak > 0
        ? ', ${streak.currentStreak} day streak'
        : '';
    final String positionText = canReorder
        ? ', position ${index + 1} of $totalCount'
        : '';
    final String cardLabel =
        'View details for ${habit.title}'
        '$statusText'
        '$streakText'
        '$reminderText'
        ', last 7 days: $last7Completed of $last7Scheduled scheduled completed'
        '$positionText';

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (useActionFooter) ...<Widget>[
            _TodayHabitCardBody(
              item: item,
              colorTokens: colorTokens,
              badgeSize: badgeSize,
              cardLabel: cardLabel,
              showScheduleCaption: showScheduleCaption,
              showReminder: showReminder,
              fullWidth: true,
              onOpenDetail: onOpenDetail,
            ),
            Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacingUnit,
                vertical: tokens.spacingUnit * 0.25,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  HabitSkipToggle(
                    isSkipped: item.isSkippedToday,
                    semanticLabel: skipLabel,
                    onTap: onToggleSkip,
                  ),
                  const SizedBox(width: 8),
                  HabitCheckInToggle(
                    isCompleted: item.isCompletedToday,
                    semanticLabel: toggleLabel,
                    onTap: onToggle,
                  ),
                ],
              ),
            ),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: _TodayHabitCardBody(
                    item: item,
                    colorTokens: colorTokens,
                    badgeSize: badgeSize,
                    cardLabel: cardLabel,
                    showScheduleCaption: showScheduleCaption,
                    showReminder: showReminder,
                    fullWidth: false,
                    onOpenDetail: onOpenDetail,
                  ),
                ),
                if (showSkipToggle)
                  Padding(
                    padding: EdgeInsets.only(right: tokens.spacingUnit * 0.5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        HabitSkipToggle(
                          isSkipped: item.isSkippedToday,
                          semanticLabel: skipLabel,
                          onTap: onToggleSkip,
                        ),
                        HabitCheckInToggle(
                          isCompleted: item.isCompletedToday,
                          semanticLabel: toggleLabel,
                          onTap: onToggle,
                        ),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: EdgeInsets.only(right: tokens.spacingUnit * 0.75),
                    child: HabitCheckInToggle(
                      isCompleted: item.isCompletedToday,
                      semanticLabel: toggleLabel,
                      onTap: onToggle,
                    ),
                  ),
              ],
            ),
          if (canReorder && showMoveButtons) ...<Widget>[
            Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacingUnit,
                vertical: tokens.spacingUnit * 0.25,
              ),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  AppIconButton(
                    icon: Icons.arrow_upward,
                    tooltip: 'Move ${habit.title} up',
                    onPressed: onMoveUp,
                  ),
                  AppIconButton(
                    icon: Icons.arrow_downward,
                    tooltip: 'Move ${habit.title} down',
                    onPressed: onMoveDown,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

final class const _TodayHabitCardBody({
  required final TodayHabitItem item,
  required final HabitColorTokens colorTokens,
  required final HabitIconBadgeSize badgeSize,
  required final String cardLabel,
  required final bool showScheduleCaption,
  required final bool showReminder,
  required final bool fullWidth,
  required final VoidCallback onOpenDetail,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final Habit habit = item.habit;
    final HabitStreakSummary streak = item.streakSummary;
    final bool isMutedTitle = item.isCompletedToday || item.isSkippedToday;
    final bool displayReminder = showReminder && habit.reminder != null;
    final bool hasMetadataChips = streak.currentStreak > 6 || displayReminder;

    return Semantics(
      container: true,
      button: true,
      enabled: true,
      label: cardLabel,
      child: InkWell(
        onTap: onOpenDetail,
        borderRadius: fullWidth
            ? BorderRadius.vertical(top: Radius.circular(tokens.radiusMd))
            : BorderRadius.horizontal(left: Radius.circular(tokens.radiusMd)),
        child: ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacingUnit * 1.5,
              tokens.spacingUnit * 1.5,
              fullWidth ? tokens.spacingUnit * 1.5 : tokens.spacingUnit * 0.75,
              tokens.spacingUnit * 1.5,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                HabitIconBadge(
                  icon: habit.icon,
                  color: habit.color,
                  size: badgeSize,
                  muted: item.isSkippedToday,
                ),
                SizedBox(width: tokens.spacingUnit * 1.25),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        habit.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: isMutedTitle
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface,
                        ),
                      ),
                      if (showScheduleCaption) ...<Widget>[
                        SizedBox(height: tokens.spacingUnit * 0.4),
                        Text(
                          formatScheduleSummary(habit.schedule),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      SizedBox(height: tokens.spacingUnit * 0.75),
                      HabitMiniSevenDayDots(
                        days: streak.last7Days,
                        accentTokens: colorTokens,
                      ),
                      if (hasMetadataChips) ...<Widget>[
                        SizedBox(height: tokens.spacingUnit * 0.75),
                        Wrap(
                          spacing: tokens.spacingUnit,
                          runSpacing: tokens.spacingUnit * 0.6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            // Streaks of 6 days or fewer are already readable
                            // from the 7-day mini dots.
                            if (streak.currentStreak > 6)
                              _StreakPill(
                                days: streak.currentStreak,
                                completedToday: item.isCompletedToday,
                              ),
                            if (displayReminder)
                              _ReminderPill(
                                formattedTime: formatReminderClock(
                                  context,
                                  habit.reminder!,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class const _StreakPill({
  required final int days,
  required final bool completedToday,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppSemanticColors semanticColors = AppSemanticColors.of(context);

    final Color bg = completedToday
        ? semanticColors.successContainer
        : scheme.secondaryContainer;
    final Color fg = completedToday
        ? semanticColors.onSuccessContainer
        : scheme.onSecondaryContainer;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.local_fire_department_outlined, size: 14, color: fg),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${days}d streak',
                softWrap: true,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class const _ReminderPill({required final String formattedTime})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.notifications_none,
              size: 14,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                formattedTime,
                softWrap: true,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class const _UnscheduledTodaySection({
  required final List<TodayHabitItem> items,
  required final bool expanded,
  required final bool showReminder,
  required final VoidCallback onToggleExpanded,
  required final ValueChanged<TodayHabitItem> onToggleItem,
  required final ValueChanged<String> onOpenHabitDetail,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          container: true,
          button: true,
          expanded: expanded,
          label:
              'Not scheduled today, ${items.length} '
              '${items.length == 1 ? 'habit' : 'habits'}, '
              '${expanded ? 'collapse' : 'expand'}',
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onToggleExpanded,
              borderRadius: BorderRadius.circular(tokens.radiusSm),
              child: ExcludeSemantics(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.spacingUnit * 0.75,
                      vertical: tokens.spacingUnit,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Not scheduled today (${items.length})',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedCrossFade(
          duration: disableAnimations ? Duration.zero : tokens.motionStandard,
          crossFadeState: expanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: EdgeInsets.only(top: tokens.spacingUnit),
            child: Column(
              children: <Widget>[
                for (final TodayHabitItem item in items) ...<Widget>[
                  _TodayHabitCard(
                    item: item,
                    showScheduleCaption: true,
                    showReminder: showReminder,
                    onToggle: () => onToggleItem(item),
                    onOpenDetail: () => onOpenHabitDetail(item.habit.id),
                  ),
                  SizedBox(height: tokens.spacingUnit * 1.25),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
