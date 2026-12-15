import 'dart:async';

import 'package:flutter/semantics.dart';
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
import '../../core/ui/app_inputs.dart';
import '../../core/ui/app_surfaces.dart';
import '../../shared/habit_formatters.dart';
import '../../shared/storage_recovery_view.dart';
import '../view_models/manage_view_model.dart';

/// Manage Habits (`/manage`) screen supporting search, drag & button reorder,
/// archive/restore, and confirmed permanent deletion.
final class const ManageScreen({
  /// ViewModel supplying Active/Archived habits, search, and mutations.
  required final ManageViewModel viewModel,

  /// Callback opening `/habits/new`.
  required final VoidCallback onCreateHabit,

  /// Callback opening `/habits/:habitId`.
  required final ValueChanged<String> onOpenHabitDetail,

  /// Callback opening `/habits/:habitId/edit`.
  required final ValueChanged<String> onEditHabit,

  /// Optional callback synchronizing URL query parameter `?filter=...`.
  final ValueChanged<ManageFilter>? onFilterChanged,
  super.key,
}) extends StatefulWidget {
  /// Creates a [ManageScreen].
  this;

  @override
  State<ManageScreen> createState() => _ManageScreenState();
}

final class _ManageScreenState extends State<ManageScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: widget.viewModel.searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _handleFilterChange(ManageFilter next) {
    widget.viewModel.setFilter(next);
    widget.onFilterChanged?.call(next);
  }

  void _handleClearSearch() {
    _searchController.clear();
    widget.viewModel.clearSearch();
  }

  void _announceReorder() {
    final String message = widget.viewModel.reorderAnnouncement;
    if (message.isEmpty || !mounted) {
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

  Future<void> _handleReorder(int oldIndex, int newIndex) async {
    final Result<List<Habit>> result = await widget.viewModel.reorderByIndex(
      oldIndex,
      newIndex,
    );
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok<List<Habit>>():
        _announceReorder();
      case Error<List<Habit>>(:final Exception error):
        _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _handleMove(Habit habit, int delta) async {
    final Result<List<Habit>> result = await widget.viewModel.moveHabit(
      habit.id,
      delta,
    );
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok<List<Habit>>():
        _announceReorder();
      case Error<List<Habit>>(:final Exception error):
        _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _handleArchive(Habit habit) async {
    final Result<Habit> result = await widget.viewModel.archiveHabit(habit.id);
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
              unawaited(_handleUndoArchive(messenger, habit.id));
            },
          ),
        );
      case Error<Habit>(:final Exception error):
        _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _handleUndoArchive(
    ScaffoldMessengerState messenger,
    String habitId,
  ) async {
    final Result<Habit> undoResult = await widget.viewModel.restoreHabit(
      habitId,
    );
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
    final double scaledFont = MediaQuery.textScalerOf(context).scale(14);

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (BuildContext context, Widget? _) {
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double viewportWidth = constraints.maxWidth;
            final bool isStorageReady =
                widget.viewModel.health is StorageHealthReady;
            final bool showAppBarTextButton =
                viewportWidth >= 600 && scaledFont < 22;

            return Scaffold(
              appBar: AppBar(
                title: Semantics(header: true, child: const Text('Manage')),
                actions: <Widget>[
                  if (isStorageReady && showAppBarTextButton)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: AppButton(
                        label: 'New habit',
                        leadingIcon: Icons.add,
                        variant: AppButtonVariant.primary,
                        onPressed: widget.onCreateHabit,
                      ),
                    )
                  else if (isStorageReady)
                    AppIconButton(
                      icon: Icons.add,
                      tooltip: 'Create a habit',
                      onPressed: widget.onCreateHabit,
                    ),
                ],
              ),
              body: SafeArea(
                top: false,
                child: _ManageBody(
                  viewModel: widget.viewModel,
                  viewportWidth: viewportWidth,
                  searchController: _searchController,
                  onFilterChanged: _handleFilterChange,
                  onClearSearch: _handleClearSearch,
                  onCreateHabit: widget.onCreateHabit,
                  onOpenHabitDetail: widget.onOpenHabitDetail,
                  onEditHabit: widget.onEditHabit,
                  onReorder: _handleReorder,
                  onMoveHabit: _handleMove,
                  onArchiveHabit: _handleArchive,
                  onRestoreHabit: _handleRestore,
                  onDeleteHabit: _handleDelete,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

final class const _ManageBody({
  required final ManageViewModel viewModel,
  required final double viewportWidth,
  required final TextEditingController searchController,
  required final ValueChanged<ManageFilter> onFilterChanged,
  required final VoidCallback onClearSearch,
  required final VoidCallback onCreateHabit,
  required final ValueChanged<String> onOpenHabitDetail,
  required final ValueChanged<String> onEditHabit,
  required final void Function(int oldIndex, int newIndex) onReorder,
  required final void Function(Habit habit, int delta) onMoveHabit,
  required final ValueChanged<Habit> onArchiveHabit,
  required final ValueChanged<Habit> onRestoreHabit,
  required final ValueChanged<Habit> onDeleteHabit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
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
      return _ManageLoadingSkeletons(
        horizontalPadding: horizontalPadding,
        maxContentWidth: maxContentWidth,
      );
    }

    final List<Habit> visible = viewModel.visibleHabits;
    final bool hasSearch = viewModel.searchQuery.trim().isNotEmpty;
    final bool isActiveSegment = viewModel.filter == ManageFilter.active;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                tokens.spacingUnit * 1.5,
                horizontalPadding,
                tokens.spacingUnit,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppChoiceChips<ManageFilter>(
                    semanticGroupLabel: 'Habit status filter',
                    selectedValue: viewModel.filter,
                    onSelected: onFilterChanged,
                    options: <AppChoiceOption<ManageFilter>>[
                      AppChoiceOption<ManageFilter>(
                        value: ManageFilter.active,
                        label: 'Active (${viewModel.activeHabits.length})',
                      ),
                      AppChoiceOption<ManageFilter>(
                        value: ManageFilter.archived,
                        label: 'Archived (${viewModel.archivedHabits.length})',
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spacingUnit * 1.5),
                  AppSearchBar(
                    controller: searchController,
                    hintText: 'Search habits by title or note',
                    showClearButton: hasSearch,
                    onChanged: viewModel.setSearchQuery,
                    onClear: onClearSearch,
                  ),
                  if (isActiveSegment &&
                      hasSearch &&
                      viewModel.activeHabits.length > 1) ...<Widget>[
                    SizedBox(height: tokens.spacingUnit * 0.75),
                    Text(
                      'Clear search to reorder habits.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _ManageListRegion(
                viewModel: viewModel,
                visibleHabits: visible,
                horizontalPadding: horizontalPadding,
                isActiveSegment: isActiveSegment,
                hasSearch: hasSearch,
                onClearSearch: onClearSearch,
                onCreateHabit: onCreateHabit,
                onOpenHabitDetail: onOpenHabitDetail,
                onEditHabit: onEditHabit,
                onReorder: onReorder,
                onMoveHabit: onMoveHabit,
                onArchiveHabit: onArchiveHabit,
                onRestoreHabit: onRestoreHabit,
                onDeleteHabit: onDeleteHabit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class const _ManageLoadingSkeletons({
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
            for (int i = 0; i < 4; i++) ...<Widget>[
              const AppSkeletonCard(
                lineCount: 2,
                showAvatar: true,
                semanticLabel: 'Loading habit row',
              ),
              if (i < 3) SizedBox(height: tokens.spacingUnit * 1.25),
            ],
          ],
        ),
      ),
    );
  }
}

final class const _ManageEmptyStateCard({
  required final bool hasSearch,
  required final bool isActiveSegment,
  required final VoidCallback onClearSearch,
  required final VoidCallback onCreateHabit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (hasSearch) {
      return AppEmptyStateCard(
        icon: Icons.search_off_outlined,
        title: 'No matching habits',
        description: 'Try a different keyword or clear your search.',
        actionLabel: 'Clear search',
        onAction: onClearSearch,
      );
    }
    if (isActiveSegment) {
      return AppEmptyStateCard(
        icon: Icons.checklist_outlined,
        title: 'No active habits yet',
        description: 'Create a habit to build and track your daily routine.',
        actionLabel: 'Create a habit',
        onAction: onCreateHabit,
      );
    }
    return const AppEmptyStateCard(
      icon: Icons.archive_outlined,
      title: 'No archived habits',
      description:
          'Archived habits stay tucked away here with their full '
          'history.',
    );
  }
}

final class const _ManageListRegion({
  required final ManageViewModel viewModel,
  required final List<Habit> visibleHabits,
  required final double horizontalPadding,
  required final bool isActiveSegment,
  required final bool hasSearch,
  required final VoidCallback onClearSearch,
  required final VoidCallback onCreateHabit,
  required final ValueChanged<String> onOpenHabitDetail,
  required final ValueChanged<String> onEditHabit,
  required final void Function(int oldIndex, int newIndex) onReorder,
  required final void Function(Habit habit, int delta) onMoveHabit,
  required final ValueChanged<Habit> onArchiveHabit,
  required final ValueChanged<Habit> onRestoreHabit,
  required final ValueChanged<Habit> onDeleteHabit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    if (visibleHabits.isEmpty) {
      return SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: tokens.spacingUnit * 2,
        ),
        child: _ManageEmptyStateCard(
          hasSearch: hasSearch,
          isActiveSegment: isActiveSegment,
          onClearSearch: onClearSearch,
          onCreateHabit: onCreateHabit,
        ),
      );
    }

    if (isActiveSegment && viewModel.canReorder) {
      return ReorderableListView.builder(
        buildDefaultDragHandles: false,
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          tokens.spacingUnit,
          horizontalPadding,
          tokens.spacingUnit * 4,
        ),
        itemCount: visibleHabits.length,
        onReorderItem: onReorder,
        itemBuilder: (BuildContext context, int index) {
          final Habit habit = visibleHabits[index];
          return Padding(
            key: ValueKey<String>(habit.id),
            padding: EdgeInsets.only(bottom: tokens.spacingUnit * 1.25),
            child: _ManageActiveHabitCard(
              habit: habit,
              index: index,
              totalCount: visibleHabits.length,
              streakSummary: viewModel.streakSummaryFor(habit),
              canReorder: true,
              showReminder: viewModel.remindersSupported,
              onOpenDetail: () => onOpenHabitDetail(habit.id),
              onEdit: () => onEditHabit(habit.id),
              onArchive: () => onArchiveHabit(habit),
              onMoveUp: index > 0 ? () => onMoveHabit(habit, -1) : null,
              onMoveDown: index < visibleHabits.length - 1
                  ? () => onMoveHabit(habit, 1)
                  : null,
            ),
          );
        },
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        tokens.spacingUnit,
        horizontalPadding,
        tokens.spacingUnit * 4,
      ),
      itemCount: visibleHabits.length,
      itemBuilder: (BuildContext context, int index) {
        final Habit habit = visibleHabits[index];
        return Padding(
          padding: EdgeInsets.only(bottom: tokens.spacingUnit * 1.25),
          child: isActiveSegment
              ? _ManageActiveHabitCard(
                  habit: habit,
                  index: index,
                  totalCount: visibleHabits.length,
                  streakSummary: viewModel.streakSummaryFor(habit),
                  canReorder: false,
                  showReminder: viewModel.remindersSupported,
                  onOpenDetail: () => onOpenHabitDetail(habit.id),
                  onEdit: () => onEditHabit(habit.id),
                  onArchive: () => onArchiveHabit(habit),
                  onMoveUp: null,
                  onMoveDown: null,
                )
              : _ManageArchivedHabitCard(
                  habit: habit,
                  streakSummary: viewModel.streakSummaryFor(habit),
                  onOpenDetail: () => onOpenHabitDetail(habit.id),
                  onRestore: () => onRestoreHabit(habit),
                  onDelete: () => onDeleteHabit(habit),
                ),
        );
      },
    );
  }
}

final class const _ManageActiveHabitCard({
  required final Habit habit,
  required final int index,
  required final int totalCount,
  required final HabitStreakSummary streakSummary,
  required final bool canReorder,
  required final bool showReminder,
  required final VoidCallback onOpenDetail,
  required final VoidCallback onEdit,
  required final VoidCallback onArchive,
  required final VoidCallback? onMoveUp,
  required final VoidCallback? onMoveDown,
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

    final String reminderSuffix = !showReminder || habit.reminder == null
        ? ''
        : ' · ${formatReminderClock(context, habit.reminder!)}';
    final String metadata =
        '${formatScheduleSummary(habit.schedule)}$reminderSuffix';
    final String streakLabel =
        '${streakSummary.currentStreak}d current · '
        '${streakSummary.bestStreak}d best';

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              if (canReorder)
                ExcludeSemantics(
                  child: ReorderableDragStartListener(
                    index: index,
                    child: Tooltip(
                      message: 'Drag to reorder ${habit.title}',
                      child: const ColoredBox(
                        color: Colors.transparent,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(child: Icon(Icons.drag_handle)),
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Semantics(
                  container: true,
                  button: true,
                  label:
                      'View details for ${habit.title}, $metadata, '
                      '$streakLabel, position ${index + 1} of $totalCount',
                  child: InkWell(
                    onTap: onOpenDetail,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(tokens.radiusMd),
                    ),
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          canReorder
                              ? tokens.spacingUnit * 0.5
                              : tokens.spacingUnit * 1.75,
                          tokens.spacingUnit * 1.5,
                          tokens.spacingUnit * 1.75,
                          tokens.spacingUnit,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            HabitIconBadge(
                              icon: habit.icon,
                              color: habit.color,
                              size: badgeSize,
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
                                    metadata,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  SizedBox(height: tokens.spacingUnit * 0.75),
                                  AppStatusBadge(
                                    label: streakLabel,
                                    tone: AppStatusTone.neutral,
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
              ),
            ],
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacingUnit,
              vertical: tokens.spacingUnit * 0.4,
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
                AppIconButton(
                  icon: Icons.edit_outlined,
                  tooltip: 'Edit ${habit.title}',
                  onPressed: onEdit,
                ),
                AppIconButton(
                  icon: Icons.archive_outlined,
                  tooltip: 'Archive ${habit.title}',
                  onPressed: onArchive,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final class const _ManageArchivedHabitCard({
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
