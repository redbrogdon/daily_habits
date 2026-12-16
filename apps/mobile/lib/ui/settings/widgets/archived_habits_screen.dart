import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/habit_repository.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/habit_streak_summary.dart';
import '../../../domain/models/local_date.dart';
import '../../../utils/result.dart';
import '../../core/themes/design_tokens.dart';
import '../../core/ui/app_buttons.dart';
import '../../core/ui/app_feedback_states.dart';
import '../../core/ui/app_habit_appearance.dart';
import '../../core/ui/app_surfaces.dart';
import '../../shared/habit_formatters.dart';
import '../../shared/storage_recovery_view.dart';
import '../view_models/settings_view_model.dart';

/// Archived Habits (`/settings/archived`) screen listing archived habits with
/// detail navigation, restore, and confirmed permanent deletion actions.
final class const ArchivedHabitsScreen({
  /// ViewModel supplying archived habits, streak summaries, and mutations.
  required final SettingsViewModel viewModel,

  /// Callback returning to the caller screen (or `/settings` fallback).
  required final VoidCallback onBack,

  /// Callback opening `/habits/:habitId`.
  required final ValueChanged<String> onOpenHabitDetail,
  super.key,
}) extends StatefulWidget {
  /// Creates an [ArchivedHabitsScreen].
  this;

  @override
  State<ArchivedHabitsScreen> createState() => _ArchivedHabitsScreenState();
}

final class _ArchivedHabitsScreenState extends State<ArchivedHabitsScreen> {
  Future<void> _handleRestore(Habit habit) async {
    final Result<Habit> result = await widget.viewModel.restoreHabit(habit.id);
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

  Future<void> _handleDelete(Habit habit) async {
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
    final Result<void> result = await widget.viewModel.deleteHabit(habit.id);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok<void>():
        _showMessage("Deleted '${habit.title}'");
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
        return Scaffold(
          appBar: AppBar(
            leading: AppIconButton(
              icon: Icons.arrow_back,
              tooltip: 'Back',
              onPressed: widget.onBack,
            ),
            title: Semantics(
              header: true,
              child: const Text('Archived habits'),
            ),
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return _ArchivedHabitsBody(
                  viewModel: widget.viewModel,
                  viewportWidth: constraints.maxWidth,
                  onOpenHabitDetail: widget.onOpenHabitDetail,
                  onRestoreHabit: _handleRestore,
                  onDeleteHabit: _handleDelete,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

final class const _ArchivedHabitsBody({
  required final SettingsViewModel viewModel,
  required final double viewportWidth,
  required final ValueChanged<String> onOpenHabitDetail,
  required final ValueChanged<Habit> onRestoreHabit,
  required final ValueChanged<Habit> onDeleteHabit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double horizontalPadding = responsiveHorizontalPadding(
      viewportWidth,
      tokens.spacingUnit,
    );
    final double maxContentWidth = viewportWidth >= 840 ? 760 : 680;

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
      return _ArchivedHabitsLoadingSkeletons(
        horizontalPadding: horizontalPadding,
        maxContentWidth: maxContentWidth,
      );
    }

    final List<Habit> archived = viewModel.archivedHabits;
    if (archived.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: tokens.spacingUnit * 2,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: const AppEmptyStateCard(
              icon: Icons.archive_outlined,
              title: 'No archived habits',
              description:
                  'Archived habits stay tucked away here with their full '
                  'history.',
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: ListView.builder(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            tokens.spacingUnit * 1.5,
            horizontalPadding,
            tokens.spacingUnit * 4,
          ),
          itemCount: archived.length,
          itemBuilder: (BuildContext context, int index) {
            final Habit habit = archived[index];
            return Padding(
              padding: EdgeInsets.only(bottom: tokens.spacingUnit * 1.25),
              child: _ArchivedHabitCard(
                habit: habit,
                streakSummary: viewModel.streakSummaryFor(habit),
                onOpenDetail: () => onOpenHabitDetail(habit.id),
                onRestore: () => onRestoreHabit(habit),
                onDelete: () => onDeleteHabit(habit),
              ),
            );
          },
        ),
      ),
    );
  }
}

final class const _ArchivedHabitsLoadingSkeletons({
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
            for (int i = 0; i < 3; i++) ...<Widget>[
              const AppSkeletonCard(
                lineCount: 2,
                showAvatar: true,
                semanticLabel: 'Loading archived habit',
              ),
              if (i < 2) SizedBox(height: tokens.spacingUnit * 1.25),
            ],
          ],
        ),
      ),
    );
  }
}

final class const _ArchivedHabitCard({
  required final Habit habit,
  required final HabitStreakSummary streakSummary,
  required final VoidCallback onOpenDetail,
  required final VoidCallback onRestore,
  required final VoidCallback onDelete,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double viewportWidth = MediaQuery.sizeOf(context).width;
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
    final HabitIconBadgeSize badgeSize = viewportWidth < 360 && scaledFont >= 24
        ? HabitIconBadgeSize.small
        : HabitIconBadgeSize.medium;
    final LocalDate archivedDate = LocalDate.fromDateTime(
      (habit.archivedAt ?? habit.updatedAt).toLocal(),
    );
    final String subtitle =
        '${formatScheduleSummary(habit.schedule)} · '
        'Archived ${formatShortMonthDay(archivedDate)}';

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            container: true,
            button: true,
            label:
                'View archived habit ${habit.title}, $subtitle, '
                'best streak ${streakSummary.bestStreak} days',
            child: InkWell(
              onTap: onOpenDetail,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(tokens.radiusMd),
              ),
              child: ExcludeSemantics(
                child: Padding(
                  padding: EdgeInsets.all(tokens.spacingUnit * 1.75),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      HabitIconBadge(
                        icon: habit.icon,
                        color: habit.color,
                        size: badgeSize,
                        muted: true,
                      ),
                      SizedBox(width: tokens.spacingUnit * 1.25),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              habit.title,
                              style: theme.textTheme.titleMedium,
                            ),
                            SizedBox(height: tokens.spacingUnit * 0.35),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            SizedBox(height: tokens.spacingUnit * 0.75),
                            Wrap(
                              spacing: tokens.spacingUnit,
                              runSpacing: tokens.spacingUnit * 0.6,
                              children: <Widget>[
                                const AppStatusBadge(
                                  label: 'Archived',
                                  icon: Icons.archive_outlined,
                                  tone: AppStatusTone.neutral,
                                ),
                                AppStatusBadge(
                                  label: 'Best: ${streakSummary.bestStreak}d',
                                  tone: AppStatusTone.neutral,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          Padding(
            padding: EdgeInsets.all(tokens.spacingUnit * 1.25),
            child: Wrap(
              spacing: tokens.spacingUnit,
              runSpacing: tokens.spacingUnit,
              alignment: WrapAlignment.end,
              children: <Widget>[
                AppButton(
                  label: 'Restore',
                  variant: AppButtonVariant.secondary,
                  leadingIcon: Icons.unarchive_outlined,
                  onPressed: onRestore,
                ),
                AppButton(
                  label: 'Delete',
                  variant: AppButtonVariant.destructive,
                  leadingIcon: Icons.delete_outline,
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
