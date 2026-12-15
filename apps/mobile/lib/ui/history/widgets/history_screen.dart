import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../domain/models/daily_progress_summary.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_today_status.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/result.dart';
import '../../core/themes/design_tokens.dart';
import '../../core/themes/habit_appearance_tokens.dart';
import '../../core/ui/app_feedback_states.dart';
import '../../core/ui/app_habit_appearance.dart';
import '../../core/ui/app_inputs.dart';
import '../../core/ui/app_surfaces.dart';
import '../../shared/habit_calendar_widgets.dart';
import '../../shared/habit_checkin_toggle.dart';
import '../../shared/habit_formatters.dart';
import '../../shared/storage_recovery_view.dart';
import '../view_models/history_view_model.dart';

/// History & Streaks (`/history`) screen with 7-day quick strip, Monday-first
/// monthly calendar, and retroactive Selected Day Summary panel.
final class const HistoryScreen({
  /// ViewModel supplying History metrics, calendar navigation, and day edits.
  required final HistoryViewModel viewModel,

  /// Callback opening `/habits/new` from the empty state.
  required final VoidCallback onCreateHabit,

  /// Callback opening `/habits/:habitId` when tapping a habit in Day Summary.
  required final ValueChanged<String> onOpenHabitDetail,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HistoryScreen].
  this;

  Future<void> _handleToggle(BuildContext context, Habit habit) async {
    final LocalDate targetDate = viewModel.selectedDate;
    final HabitTodayStatus previousStatus = viewModel.snapshot.statusOn(
      habit.id,
      targetDate,
    );
    final Result<bool> result = await viewModel.toggleHabitOnSelectedDate(
      habit.id,
    );
    if (!context.mounted) {
      return;
    }

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case Ok<bool>(value: final bool nowCompleted):
        final String dayLabel = targetDate == viewModel.today
            ? 'today'
            : formatShortMonthDay(targetDate);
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
                _handleUndoToggle(
                  messenger: messenger,
                  habitId: habit.id,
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

  Future<void> _handleUndoToggle({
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
    return ListenableBuilder(
      listenable: viewModel,
      builder: (BuildContext context, Widget? _) {
        return Scaffold(
          appBar: AppBar(
            title: Semantics(header: true, child: const Text('History')),
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return _HistoryBody(
                  viewModel: viewModel,
                  viewportWidth: constraints.maxWidth,
                  onCreateHabit: onCreateHabit,
                  onOpenHabitDetail: onOpenHabitDetail,
                  onToggleHabit: (Habit habit) => _handleToggle(context, habit),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

final class const _HistoryBody({
  required final HistoryViewModel viewModel,
  required final double viewportWidth,
  required final VoidCallback onCreateHabit,
  required final ValueChanged<String> onOpenHabitDetail,
  required final ValueChanged<Habit> onToggleHabit,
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
      return _HistoryLoadingSkeletons(horizontalPadding: horizontalPadding);
    }

    if (viewModel.activeHabits.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(horizontalPadding),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: AppEmptyStateCard(
              icon: Icons.calendar_month_outlined,
              title: 'Your history starts today',
              description:
                  'Add a habit and check in to see streaks and monthly '
                  'progress here.',
              actionLabel: 'Create a habit',
              onAction: onCreateHabit,
            ),
          ),
        ),
      );
    }

    final Widget calendarPane = _HistoryCalendarColumn(viewModel: viewModel);
    final Widget daySummaryPane = _SelectedDaySummaryCard(
      viewModel: viewModel,
      onToggleHabit: onToggleHabit,
      onOpenHabitDetail: onOpenHabitDetail,
    );

    // Master-detail 2-pane layout on Expanded (>= 840px) viewports.
    if (viewportWidth >= 840) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              flex: 6,
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(vertical: tokens.spacingUnit * 2),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: calendarPane,
                  ),
                ),
              ),
            ),
            SizedBox(width: tokens.spacingUnit * 2.5),
            Expanded(
              flex: 5,
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(vertical: tokens.spacingUnit * 2),
                child: daySummaryPane,
              ),
            ),
          ],
        ),
      );
    }

    final double maxContentWidth = viewportWidth >= 600 ? 720 : double.infinity;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            tokens.spacingUnit * 1.5,
            horizontalPadding,
            tokens.spacingUnit * 4,
          ),
          children: <Widget>[
            calendarPane,
            SizedBox(height: tokens.spacingUnit * 2),
            daySummaryPane,
          ],
        ),
      ),
    );
  }
}

final class const _HistoryLoadingSkeletons({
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
              lineCount: 2,
              showAvatar: false,
              semanticLabel: 'Loading streak metrics',
            ),
            SizedBox(height: tokens.spacingUnit * 2),
            const AppSkeletonCard(
              lineCount: 5,
              showAvatar: false,
              semanticLabel: 'Loading monthly calendar',
            ),
          ],
        ),
      ),
    );
  }
}

final class const _HistoryCalendarColumn({
  required final HistoryViewModel viewModel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final List<AppChoiceOption<String?>> scopeOptions =
        <AppChoiceOption<String?>>[
          const AppChoiceOption<String?>(value: null, label: 'All habits'),
          for (final Habit habit in viewModel.activeHabits)
            AppChoiceOption<String?>(
              value: habit.id,
              label: habit.title,
              icon: habit.icon.iconData,
            ),
        ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppChoiceChips<String?>(
          semanticGroupLabel: 'Filter history by habit',
          selectedValue: viewModel.selectedHabitId,
          onSelected: viewModel.selectHabit,
          options: scopeOptions,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        _HistoryMetricsStrip(
          sevenDayRatePercent: viewModel.sevenDayRatePercent,
          bestStreakDays: viewModel.bestStreakDays,
          monthCheckIns: viewModel.displayedMonthCheckIns,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        HabitSevenDayStripCard(
          today: viewModel.today,
          selectedDate: viewModel.selectedDate,
          habit: viewModel.selectedHabit,
          allActiveHabits: viewModel.activeHabits,
          completionsByDate: viewModel.snapshot.completionsByDate,
          skippedTodayHabitIds: viewModel.snapshot.skippedHabitIdsOn(
            viewModel.today,
          ),
          onDayTap: viewModel.selectDate,
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        HabitMonthCalendarCard(
          displayedYear: viewModel.displayedYear,
          displayedMonth: viewModel.displayedMonth,
          today: viewModel.today,
          selectedDate: viewModel.selectedDate,
          habit: viewModel.selectedHabit,
          allActiveHabits: viewModel.activeHabits,
          completionsByDate: viewModel.snapshot.completionsByDate,
          skippedTodayHabitIds: viewModel.snapshot.skippedHabitIdsOn(
            viewModel.today,
          ),
          onPreviousMonth: viewModel.previousMonth,
          onNextMonth: viewModel.nextMonth,
          onDayTap: viewModel.selectDate,
        ),
      ],
    );
  }
}

final class const _HistoryMetricsStrip({
  required final int? sevenDayRatePercent,
  required final int bestStreakDays,
  required final int monthCheckIns,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
    final String rateValue = sevenDayRatePercent == null
        ? '—'
        : '$sevenDayRatePercent%';
    final String monthValue =
        '$monthCheckIns ${monthCheckIns == 1 ? 'check-in' : 'check-ins'}';

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool useHorizontalRow =
            constraints.maxWidth >= 420 && scaledFont < 22;

        final List<Widget> cards = <Widget>[
          _HistoryMetricTile(label: '7-Day Rate', value: rateValue),
          _HistoryMetricTile(
            label: 'Best Streak',
            value: formatStreakDays(bestStreakDays),
          ),
          _HistoryMetricTile(label: 'This Month', value: monthValue),
        ];

        if (useHorizontalRow) {
          return Row(
            children: <Widget>[
              for (int i = 0; i < cards.length; i++) ...<Widget>[
                Expanded(child: cards[i]),
                if (i < cards.length - 1) SizedBox(width: tokens.spacingUnit),
              ],
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (int i = 0; i < cards.length; i++) ...<Widget>[
              cards[i],
              if (i < cards.length - 1) SizedBox(height: tokens.spacingUnit),
            ],
          ],
        );
      },
    );
  }
}

final class const _HistoryMetricTile({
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

final class const _SelectedDaySummaryCard({
  required final HistoryViewModel viewModel,
  required final ValueChanged<Habit> onToggleHabit,
  required final ValueChanged<String> onOpenHabitDetail,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final DailyProgressSummary summary = viewModel.selectedDateSummary;
    final List<Habit> primaryHabits = viewModel.primarySelectedDayHabits;
    final List<Habit> otherHabits = viewModel.otherSelectedDayHabits;

    final String subtitle = summary.isRestDay
        ? 'Rest day'
        : '${summary.completedScheduledCount} of ${summary.scheduledCount} '
              'scheduled';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  formatHeaderDate(viewModel.selectedDate),
                  style: theme.textTheme.titleMedium,
                ),
                SizedBox(height: tokens.spacingUnit * 0.25),
                Wrap(
                  spacing: tokens.spacingUnit,
                  runSpacing: tokens.spacingUnit * 0.5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (summary.bonusCompletedCount > 0)
                      AppStatusBadge(
                        label: '+${summary.bonusCompletedCount} bonus',
                        tone: AppStatusTone.success,
                      ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: tokens.spacingUnit * 1.5),
          if (primaryHabits.isEmpty)
            Text(
              'No habits scheduled on this day.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else
            for (int i = 0; i < primaryHabits.length; i++) ...<Widget>[
              _DaySummaryHabitRow(
                habit: primaryHabits[i],
                selectedDate: viewModel.selectedDate,
                isCompleted: viewModel.isCompletedOnSelectedDate(
                  primaryHabits[i].id,
                ),
                isBonus: !primaryHabits[i].schedule.isScheduledOn(
                  viewModel.selectedDate,
                ),
                onToggle: () => onToggleHabit(primaryHabits[i]),
                onOpenDetail: () => onOpenHabitDetail(primaryHabits[i].id),
              ),
              if (i < primaryHabits.length - 1)
                Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
            ],
          if (otherHabits.isNotEmpty) ...<Widget>[
            SizedBox(height: tokens.spacingUnit * 1.25),
            _OtherDayHabitsDisclosure(
              habits: otherHabits,
              selectedDate: viewModel.selectedDate,
              expanded: viewModel.otherHabitsExpanded,
              onToggleExpanded: viewModel.toggleOtherHabitsExpanded,
              onToggleHabit: onToggleHabit,
              onOpenHabitDetail: onOpenHabitDetail,
            ),
          ],
        ],
      ),
    );
  }
}

final class const _DaySummaryHabitRow({
  required final Habit habit,
  required final LocalDate selectedDate,
  required final bool isCompleted,
  required final bool isBonus,
  required final VoidCallback onToggle,
  required final VoidCallback onOpenDetail,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
    final bool showBonusBadge = isBonus && isCompleted;
    final bool badgeInline = scaledFont < 22;
    final String dateText = formatAccessibleDate(selectedDate);
    final String toggleLabel = isCompleted
        ? "Uncheck '${habit.title}' for $dateText"
        : "Mark '${habit.title}' as done for $dateText";

    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.spacingUnit * 0.5),
      child: Row(
        children: <Widget>[
          HabitCheckInToggle(
            isCompleted: isCompleted,
            semanticLabel: toggleLabel,
            onTap: onToggle,
          ),
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              label:
                  'View details for ${habit.title}'
                  '${isCompleted ? ', completed' : ', not completed'}',
              child: InkWell(
                onTap: onOpenDetail,
                borderRadius: BorderRadius.circular(tokens.radiusSm),
                child: ExcludeSemantics(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: tokens.spacingUnit,
                        vertical: tokens.spacingUnit * 0.75,
                      ),
                      child: Row(
                        children: <Widget>[
                          HabitIconBadge(
                            icon: habit.icon,
                            color: habit.color,
                            size: HabitIconBadgeSize.small,
                          ),
                          SizedBox(width: tokens.spacingUnit),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Text(
                                  habit.title,
                                  style: theme.textTheme.titleSmall,
                                ),
                                Text(
                                  formatScheduleSummary(habit.schedule),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                if (showBonusBadge && !badgeInline) ...<Widget>[
                                  SizedBox(height: tokens.spacingUnit * 0.5),
                                  const AppStatusBadge(
                                    label: 'Bonus',
                                    tone: AppStatusTone.success,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (showBonusBadge && badgeInline) ...<Widget>[
                            SizedBox(width: tokens.spacingUnit),
                            const AppStatusBadge(
                              label: 'Bonus',
                              tone: AppStatusTone.success,
                            ),
                          ],
                          SizedBox(width: tokens.spacingUnit * 0.5),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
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
        ],
      ),
    );
  }
}

final class const _OtherDayHabitsDisclosure({
  required final List<Habit> habits,
  required final LocalDate selectedDate,
  required final bool expanded,
  required final VoidCallback onToggleExpanded,
  required final ValueChanged<Habit> onToggleHabit,
  required final ValueChanged<String> onOpenHabitDetail,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          container: true,
          button: true,
          expanded: expanded,
          label:
              'Other active habits, ${habits.length}, '
              '${expanded ? 'collapse' : 'expand'}',
          child: InkWell(
            onTap: onToggleExpanded,
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Other active habits (${habits.length})',
                        style: theme.textTheme.labelLarge?.copyWith(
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
        if (expanded) ...<Widget>[
          for (int i = 0; i < habits.length; i++) ...<Widget>[
            _DaySummaryHabitRow(
              habit: habits[i],
              selectedDate: selectedDate,
              isCompleted: false,
              isBonus: true,
              onToggle: () => onToggleHabit(habits[i]),
              onOpenDetail: () => onOpenHabitDetail(habits[i].id),
            ),
            if (i < habits.length - 1)
              Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          ],
        ],
      ],
    );
  }
}
