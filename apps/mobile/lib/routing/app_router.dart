import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories/habit_repository.dart';
import '../data/services/reminder_notification_service.dart';
import '../domain/logic/habit_validator.dart';
import '../ui/core/themes/design_tokens.dart';
import '../ui/core/ui/app_buttons.dart';
import '../ui/core/ui/app_feedback_states.dart';
import '../ui/core/ui/app_navigation_shell.dart';
import '../ui/core/workbench/design_system_workbench_screen.dart';
import '../ui/habit_detail/view_models/habit_detail_view_model.dart';
import '../ui/habit_detail/view_models/habit_form_view_model.dart';
import '../ui/habit_detail/widgets/habit_detail_screen.dart';
import '../ui/habit_detail/widgets/habit_form_screen.dart';
import '../ui/history/view_models/history_view_model.dart';
import '../ui/history/widgets/history_screen.dart';
import '../ui/settings/view_models/settings_view_model.dart';
import '../ui/settings/widgets/archived_habits_screen.dart';
import '../ui/settings/widgets/settings_screen.dart';
import '../ui/today/view_models/today_view_model.dart';
import '../ui/today/widgets/today_screen.dart';
import 'routes.dart';

const List<AppNavigationDestination> _shellDestinations =
    <AppNavigationDestination>[
      AppNavigationDestination(
        label: 'Today',
        icon: Icons.today_outlined,
        selectedIcon: Icons.today,
      ),
      AppNavigationDestination(
        label: 'History',
        icon: Icons.calendar_month_outlined,
        selectedIcon: Icons.calendar_month,
      ),
      AppNavigationDestination(
        label: 'Settings',
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
      ),
    ];

/// Builds the declarative [GoRouter] for Daily Habits with a 3-branch
/// [StatefulShellRoute.indexedStack] hosted by [AppAdaptiveScaffold],
/// top-level habit detail/form and archived-habits push routes, and
/// `kDebugMode`-gated `/dev/design-system`.
GoRouter createAppRouter({
  required HabitRepository habitRepository,
  required ReminderNotificationService reminderService,
  required TodayViewModel todayViewModel,
  required HistoryViewModel historyViewModel,
  required SettingsViewModel settingsViewModel,
  DateTime Function()? clock,
  WidgetBuilder? designSystemBuilder,
  String initialLocation = Routes.home,
}) {
  final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
    debugLabel: 'daily_habits_root_navigator',
  );

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    errorBuilder: (BuildContext context, GoRouterState state) =>
        _UnknownRouteScreen(onBackToToday: () => context.go(Routes.home)),
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder:
            (
              BuildContext context,
              GoRouterState state,
              StatefulNavigationShell navigationShell,
            ) {
              return _DailyHabitsShellHost(
                navigationShell: navigationShell,
                habitRepository: habitRepository,
                onCreateHabit: () => context.push(Routes.habitNew),
              );
            },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: Routes.home,
                builder: (BuildContext context, GoRouterState state) =>
                    TodayScreen(
                      viewModel: todayViewModel,
                      onCreateHabit: () => context.push(Routes.habitNew),
                      onOpenHabitDetail: (String habitId) =>
                          context.push(Routes.habitDetail(habitId)),
                      onViewArchivedHabits: () =>
                          context.push(Routes.archivedHabits),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: Routes.history,
                builder: (BuildContext context, GoRouterState state) =>
                    HistoryScreen(
                      viewModel: historyViewModel,
                      onCreateHabit: () => context.push(Routes.habitNew),
                      onOpenHabitDetail: (String habitId) =>
                          context.push(Routes.habitDetail(habitId)),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: Routes.settings,
                builder: (BuildContext context, GoRouterState state) =>
                    SettingsScreen(
                      viewModel: settingsViewModel,
                      onOpenArchivedHabits: () =>
                          context.push(Routes.archivedHabits),
                      onOpenDesignSystem: kDebugMode
                          ? () => context.push(Routes.designSystem)
                          : null,
                    ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.archivedHabits,
        builder: (BuildContext context, GoRouterState state) =>
            ArchivedHabitsScreen(
              viewModel: settingsViewModel,
              onBack: () => _popOrSettings(context),
              onOpenHabitDetail: (String habitId) =>
                  context.push(Routes.habitDetail(habitId)),
            ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.habitNew,
        builder: (BuildContext context, GoRouterState state) =>
            _HabitFormRouteHost(
              key: const ValueKey<String>('habit-form-new'),
              habitRepository: habitRepository,
              reminderService: reminderService,
              clock: clock,
              onClose: () => _popOrHome(context),
              onBackToToday: () => context.go(Routes.home),
            ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.habitDetailPattern,
        builder: (BuildContext context, GoRouterState state) {
          final String rawHabitId = state.pathParameters['habitId'] ?? '';
          final String habitId = HabitValidator.isValidHabitId(rawHabitId)
              ? rawHabitId
              : '';
          return _HabitDetailRouteHost(
            key: ValueKey<String>('habit-detail-$habitId'),
            habitId: habitId,
            habitRepository: habitRepository,
            reminderService: reminderService,
            clock: clock,
            onBack: () => _popOrHome(context),
            onBackToToday: () => context.go(Routes.home),
            onEdit: () => context.push(Routes.habitEdit(habitId)),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.habitEditPattern,
        builder: (BuildContext context, GoRouterState state) {
          final String rawHabitId = state.pathParameters['habitId'] ?? '';
          final String habitId = HabitValidator.isValidHabitId(rawHabitId)
              ? rawHabitId
              : '';
          return _HabitFormRouteHost(
            key: ValueKey<String>('habit-form-$habitId'),
            habitId: habitId,
            habitRepository: habitRepository,
            reminderService: reminderService,
            clock: clock,
            onClose: () => _popOrHome(context),
            onBackToToday: () => context.go(Routes.home),
          );
        },
      ),
      if (kDebugMode)
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: Routes.designSystem,
          builder: (BuildContext context, GoRouterState state) =>
              designSystemBuilder?.call(context) ??
              const DesignSystemWorkbenchScreen(initialPresetIndex: 1),
        ),
    ],
  );
}

void _popOrHome(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(Routes.home);
  }
}

void _popOrSettings(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(Routes.settings);
  }
}

final class const _DailyHabitsShellHost({
  required final StatefulNavigationShell navigationShell,
  required final HabitRepository habitRepository,
  required final VoidCallback onCreateHabit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HabitStoreSnapshot>(
      valueListenable: habitRepository.snapshot,
      builder: (BuildContext context, HabitStoreSnapshot snap, Widget? _) {
        final bool isHealthy = snap.health is StorageHealthReady;
        final bool showCompactFab =
            isHealthy &&
            navigationShell.currentIndex == 0 &&
            snap.activeHabits.isNotEmpty;

        return AppAdaptiveScaffold(
          destinations: _shellDestinations,
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (int index) {
            navigationShell.goBranch(
              index,
              initialLocation: index == navigationShell.currentIndex,
            );
          },
          body: navigationShell,
          floatingActionButton: showCompactFab
              ? FloatingActionButton(
                  tooltip: 'New habit',
                  onPressed: onCreateHabit,
                  child: const Icon(Icons.add),
                )
              : null,
          railLeading: isHealthy
              ? FloatingActionButton(
                  elevation: 1,
                  tooltip: 'New habit',
                  onPressed: onCreateHabit,
                  child: const Icon(Icons.add),
                )
              : null,
          extendedRailLeading: isHealthy
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: AppButton(
                    label: 'New habit',
                    leadingIcon: Icons.add,
                    variant: AppButtonVariant.primary,
                    onPressed: onCreateHabit,
                  ),
                )
              : null,
        );
      },
    );
  }
}

final class const _HabitDetailRouteHost({
  required final String habitId,
  required final HabitRepository habitRepository,
  required final ReminderNotificationService reminderService,
  required final DateTime Function()? clock,
  required final VoidCallback onBack,
  required final VoidCallback onBackToToday,
  required final VoidCallback onEdit,
  super.key,
}) extends StatefulWidget {
  @override
  State<_HabitDetailRouteHost> createState() => _HabitDetailRouteHostState();
}

final class _HabitDetailRouteHostState extends State<_HabitDetailRouteHost> {
  late HabitDetailViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = _createViewModel();
  }

  @override
  void didUpdateWidget(_HabitDetailRouteHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.habitId != widget.habitId) {
      _viewModel.dispose();
      _viewModel = _createViewModel();
    }
  }

  HabitDetailViewModel _createViewModel() => HabitDetailViewModel(
    habitId: widget.habitId,
    habitRepository: widget.habitRepository,
    reminderService: widget.reminderService,
    clock: widget.clock,
  );

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HabitDetailScreen(
      key: ValueKey<String>('habit-detail-screen-${widget.habitId}'),
      viewModel: _viewModel,
      onBack: widget.onBack,
      onBackToToday: widget.onBackToToday,
      onEdit: widget.onEdit,
    );
  }
}

final class const _HabitFormRouteHost({
  required final HabitRepository habitRepository,
  required final ReminderNotificationService reminderService,
  required final DateTime Function()? clock,
  required final VoidCallback onClose,
  required final VoidCallback onBackToToday,
  final String? habitId,
  super.key,
}) extends StatefulWidget {
  @override
  State<_HabitFormRouteHost> createState() => _HabitFormRouteHostState();
}

final class _HabitFormRouteHostState extends State<_HabitFormRouteHost> {
  late HabitFormViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = _createViewModel();
  }

  @override
  void didUpdateWidget(_HabitFormRouteHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.habitId != widget.habitId) {
      _viewModel.dispose();
      _viewModel = _createViewModel();
    }
  }

  HabitFormViewModel _createViewModel() => HabitFormViewModel(
    habitRepository: widget.habitRepository,
    reminderService: widget.reminderService,
    habitId: widget.habitId,
    clock: widget.clock,
  );

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HabitFormScreen(
      key: ValueKey<String>('habit-form-screen-${widget.habitId ?? 'new'}'),
      viewModel: _viewModel,
      onClose: widget.onClose,
      onBackToToday: widget.onBackToToday,
    );
  }
}

final class const _UnknownRouteScreen({
  required final VoidCallback onBackToToday,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Page not found')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(tokens.spacingUnit * 2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AppEmptyStateCard(
                icon: Icons.explore_off_outlined,
                title: 'Page not found',
                description:
                    'The requested page could not be found in Daily Habits.',
                actionLabel: 'Back to Today',
                onAction: onBackToToday,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
