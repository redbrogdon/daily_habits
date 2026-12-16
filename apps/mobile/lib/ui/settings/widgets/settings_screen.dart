import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_env.dart';
import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../domain/models/habit_settings.dart';
import '../../../utils/result.dart';
import '../../core/themes/app_theme.dart';
import '../../core/themes/design_tokens.dart';
import '../../core/themes/theme_presets.dart';
import '../../core/ui/app_buttons.dart';
import '../../core/ui/app_feedback_states.dart';
import '../../core/ui/app_inputs.dart';
import '../../core/ui/app_surfaces.dart';
import '../../shared/habit_formatters.dart';
import '../../shared/storage_recovery_view.dart';
import '../view_models/settings_view_model.dart';

/// App-wide Settings (`/settings`) screen for appearance preferences, reminder
/// permissions & diagnostics, archived habits access, and debug tooling.
final class const SettingsScreen({
  /// ViewModel supplying persisted preferences, reminder status, and storage
  /// recovery commands.
  required final SettingsViewModel viewModel,

  /// Callback opening the Archived Habits sub-screen (`/settings/archived`).
  required final VoidCallback onOpenArchivedHabits,

  /// Optional debug-only callback opening `/dev/design-system`.
  final VoidCallback? onOpenDesignSystem,
  super.key,
}) extends StatefulWidget {
  /// Creates a [SettingsScreen].
  this;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

final class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.viewModel.refreshEnvironmentStatus());
  }

  @override
  void didUpdateWidget(SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      unawaited(widget.viewModel.refreshEnvironmentStatus());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.viewModel.refreshEnvironmentStatus());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _handleThemeModeChanged(AppThemeMode mode) async {
    final Result<HabitSettings> result = await widget.viewModel.setThemeMode(
      mode,
    );
    if (!mounted) {
      return;
    }
    if (result case Error<HabitSettings>(:final Exception error)) {
      _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _openThemePresetPicker(String activePresetId) async {
    final String? chosenId = await showAppModalSheet<String>(
      context: context,
      title: 'Theme style',
      bodyBuilder: (BuildContext sheetContext) {
        return _ThemePresetPickerBody(
          activePresetId: activePresetId,
          onSelectPreset: (String id) =>
              popOwnModalRoute<String>(sheetContext, id),
        );
      },
    );
    if (chosenId == null || !mounted) {
      return;
    }
    final Result<HabitSettings> result = await widget.viewModel
        .setThemePresetId(chosenId);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok<HabitSettings>():
        final DesignThemePreset preset = AppTheme.presetById(chosenId);
        _showMessage('Switched theme to ${preset.name}');
      case Error<HabitSettings>(:final Exception error):
        _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _handleRequestNotifications() async {
    final NotificationPermissionStatus status = await widget.viewModel
        .requestNotificationPermission();
    if (!mounted) {
      return;
    }
    switch (status) {
      case NotificationPermissionStatus.granted:
        _showMessage('Notifications enabled');
      case NotificationPermissionStatus.denied:
        _showMessage(
          'Notifications are blocked. Enable them in system settings.',
        );
      case NotificationPermissionStatus.notDetermined:
        _showMessage('Notification permission was not granted.');
      case NotificationPermissionStatus.unsupported:
        _showMessage('Notifications are not supported on this platform.');
    }
  }

  Future<void> _handleRequestExactAlarms() async {
    final ExactAlarmPermissionStatus status = await widget.viewModel
        .requestExactAlarmPermission();
    if (!mounted) {
      return;
    }
    if (status == ExactAlarmPermissionStatus.granted) {
      _showMessage('Exact alarm timing enabled');
    } else if (status == ExactAlarmPermissionStatus.denied) {
      _showMessage(
        'Using flexible fallback timing until exact alarms are allowed.',
      );
    }
  }

  Future<void> _handleResyncReminders() async {
    final Result<NotificationSyncOutcome> result = await widget.viewModel
        .resyncReminders();
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok<NotificationSyncOutcome>(value: final NotificationSyncOutcome ok):
        final int count = ok.scheduledTriggerCount;
        final String label = count == 1 ? 'trigger' : 'triggers';
        _showMessage('Synced $count reminder $label');
      case Error<NotificationSyncOutcome>(:final Exception error):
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
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return Scaffold(
              appBar: AppBar(
                title: Semantics(header: true, child: const Text('Settings')),
              ),
              body: SafeArea(
                top: false,
                child: _SettingsBody(
                  viewModel: widget.viewModel,
                  viewportWidth: constraints.maxWidth,
                  onThemeModeChanged: _handleThemeModeChanged,
                  onOpenThemePresetPicker: () =>
                      _openThemePresetPicker(widget.viewModel.themePresetId),
                  onRequestNotifications: _handleRequestNotifications,
                  onRequestExactAlarms: _handleRequestExactAlarms,
                  onResyncReminders: _handleResyncReminders,
                  onOpenArchivedHabits: widget.onOpenArchivedHabits,
                  onOpenDesignSystem: widget.onOpenDesignSystem,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

final class const _SettingsBody({
  required final SettingsViewModel viewModel,
  required final double viewportWidth,
  required final ValueChanged<AppThemeMode> onThemeModeChanged,
  required final VoidCallback onOpenThemePresetPicker,
  required final VoidCallback onRequestNotifications,
  required final VoidCallback onRequestExactAlarms,
  required final VoidCallback onResyncReminders,
  required final VoidCallback onOpenArchivedHabits,
  required final VoidCallback? onOpenDesignSystem,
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
      return _SettingsLoadingSkeletons(
        horizontalPadding: horizontalPadding,
        maxContentWidth: maxContentWidth,
      );
    }

    final DesignThemePreset activePreset = AppTheme.presetById(
      viewModel.themePresetId,
    );
    final EdgeInsets listPadding = EdgeInsets.fromLTRB(
      horizontalPadding,
      tokens.spacingUnit * 1.5,
      horizontalPadding,
      tokens.spacingUnit * 4,
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: ListView(
          padding: listPadding,
          children: <Widget>[
            const _SettingsSectionHeader(title: 'Appearance'),
            SizedBox(height: tokens.spacingUnit),
            _AppearanceSettingsCard(
              themeMode: viewModel.themeMode,
              activePreset: activePreset,
              onThemeModeChanged: onThemeModeChanged,
              onOpenThemePresetPicker: onOpenThemePresetPicker,
            ),
            SizedBox(height: tokens.spacingUnit * 2.5),
            const _SettingsSectionHeader(title: 'Reminders'),
            SizedBox(height: tokens.spacingUnit),
            _RemindersSettingsCard(
              viewModel: viewModel,
              onRequestNotifications: onRequestNotifications,
              onRequestExactAlarms: onRequestExactAlarms,
              onResyncReminders: onResyncReminders,
            ),
            SizedBox(height: tokens.spacingUnit * 2.5),
            const _SettingsSectionHeader(title: 'Habits & data'),
            SizedBox(height: tokens.spacingUnit),
            _HabitsAndDataCard(
              activeCount: viewModel.activeHabits.length,
              archivedCount: viewModel.archivedHabits.length,
              onOpenArchivedHabits: onOpenArchivedHabits,
            ),
            if (kDebugMode && onOpenDesignSystem != null) ...<Widget>[
              SizedBox(height: tokens.spacingUnit * 2.5),
              const _SettingsSectionHeader(title: 'Developer'),
              SizedBox(height: tokens.spacingUnit),
              _DeveloperToolsCard(onOpenDesignSystem: onOpenDesignSystem!),
            ],
            SizedBox(height: tokens.spacingUnit * 2.5),
            const _SettingsSectionHeader(title: 'About'),
            SizedBox(height: tokens.spacingUnit),
            const _AboutSettingsCard(),
          ],
        ),
      ),
    );
  }
}

final class const _SettingsLoadingSkeletons({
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
                lineCount: 3,
                showAvatar: false,
                semanticLabel: 'Loading settings section',
              ),
              if (i < 2) SizedBox(height: tokens.spacingUnit * 1.5),
            ],
          ],
        ),
      ),
    );
  }
}

final class const _SettingsSectionHeader({required final String title})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Semantics(
      header: true,
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: scheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

final class const _AppearanceSettingsCard({
  required final AppThemeMode themeMode,
  required final DesignThemePreset activePreset,
  required final ValueChanged<AppThemeMode> onThemeModeChanged,
  required final VoidCallback onOpenThemePresetPicker,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.all(tokens.spacingUnit * 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Theme mode', style: theme.textTheme.titleMedium),
                SizedBox(height: tokens.spacingUnit * 0.5),
                Text(
                  'Choose how Daily Habits adapts to light and dark surfaces.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: tokens.spacingUnit * 1.5),
                AppChoiceChips<AppThemeMode>(
                  semanticGroupLabel: 'Theme mode',
                  selectedValue: themeMode,
                  onSelected: onThemeModeChanged,
                  options: const <AppChoiceOption<AppThemeMode>>[
                    AppChoiceOption<AppThemeMode>(
                      value: AppThemeMode.system,
                      label: 'System',
                      icon: Icons.brightness_auto_outlined,
                    ),
                    AppChoiceOption<AppThemeMode>(
                      value: AppThemeMode.light,
                      label: 'Light',
                      icon: Icons.light_mode_outlined,
                    ),
                    AppChoiceOption<AppThemeMode>(
                      value: AppThemeMode.dark,
                      label: 'Dark',
                      icon: Icons.dark_mode_outlined,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          _SettingsActionTile(
            icon: Icons.palette_outlined,
            title: 'Theme style',
            subtitle: activePreset.name,
            semanticLabel:
                'Theme style, currently ${activePreset.name}. Activate to '
                'choose a theme preset.',
            trailing: _PresetSwatchDots(preset: activePreset),
            borderRadius: BorderRadius.vertical(
              bottom: Radius.circular(tokens.radiusMd),
            ),
            onTap: onOpenThemePresetPicker,
          ),
        ],
      ),
    );
  }
}

final class const _RemindersSettingsCard({
  required final SettingsViewModel viewModel,
  required final VoidCallback onRequestNotifications,
  required final VoidCallback onRequestExactAlarms,
  required final VoidCallback onResyncReminders,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    if (!viewModel.remindersSupported) {
      return AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const AppKeyValueRow(
              leadingIcon: Icons.notifications_off_outlined,
              label: 'Notifications',
              value: 'Unsupported',
              trailing: AppStatusBadge(
                label: 'Unavailable',
                tone: AppStatusTone.neutral,
              ),
            ),
            SizedBox(height: tokens.spacingUnit * 0.5),
            Text(
              'Daily reminder notifications are available on Android and iOS.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final NotificationPermissionStatus permission = viewModel.permissionStatus;
    final ExactAlarmPermissionStatus exactAlarm = viewModel.exactAlarmStatus;
    final (String permValue, AppStatusTone permTone) = switch (permission) {
      NotificationPermissionStatus.granted => (
        'Allowed',
        AppStatusTone.success,
      ),
      NotificationPermissionStatus.denied => ('Blocked', AppStatusTone.warning),
      NotificationPermissionStatus.notDetermined => (
        'Not enabled',
        AppStatusTone.neutral,
      ),
      NotificationPermissionStatus.unsupported => (
        'Unavailable',
        AppStatusTone.neutral,
      ),
    };

    final (String exactValue, AppStatusTone exactTone) = switch (exactAlarm) {
      ExactAlarmPermissionStatus.granted => ('Exact', AppStatusTone.success),
      ExactAlarmPermissionStatus.denied => (
        'Flexible fallback',
        AppStatusTone.warning,
      ),
      ExactAlarmPermissionStatus.notApplicable => (
        'Not applicable',
        AppStatusTone.neutral,
      ),
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppKeyValueRow(
            leadingIcon: Icons.notifications_outlined,
            label: 'Notification permission',
            value: permValue,
            trailing: AppStatusBadge(label: permValue, tone: permTone),
          ),
          if (permission != NotificationPermissionStatus.granted) ...<Widget>[
            SizedBox(height: tokens.spacingUnit * 0.75),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppButton(
                label: permission == NotificationPermissionStatus.denied
                    ? 'Allow notifications'
                    : 'Enable notifications',
                leadingIcon: Icons.notifications_active_outlined,
                variant: AppButtonVariant.secondary,
                isLoading: viewModel.isRequestingPermission,
                onPressed: onRequestNotifications,
              ),
            ),
          ],
          if (exactAlarm !=
              ExactAlarmPermissionStatus.notApplicable) ...<Widget>[
            Divider(
              height: tokens.spacingUnit * 2,
              color: scheme.outlineVariant,
            ),
            AppKeyValueRow(
              leadingIcon: Icons.alarm_outlined,
              label: 'Alarm timing',
              value: exactValue,
              trailing: AppStatusBadge(label: exactValue, tone: exactTone),
            ),
            if (exactAlarm == ExactAlarmPermissionStatus.denied) ...<Widget>[
              SizedBox(height: tokens.spacingUnit * 0.75),
              Text(
                'Reminders still fire using flexible timing. Allow exact '
                'alarms for minute-accurate triggers.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: tokens.spacingUnit),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: AppButton(
                  label: 'Allow exact alarms',
                  leadingIcon: Icons.schedule_outlined,
                  variant: AppButtonVariant.outline,
                  isLoading: viewModel.isRequestingPermission,
                  onPressed: onRequestExactAlarms,
                ),
              ),
            ],
          ],
          Divider(height: tokens.spacingUnit * 2, color: scheme.outlineVariant),
          AppKeyValueRow(
            leadingIcon: Icons.public_outlined,
            label: 'Device timezone',
            value: viewModel.currentTimezone ?? 'Device local',
          ),
          if (permission == NotificationPermissionStatus.granted) ...<Widget>[
            SizedBox(height: tokens.spacingUnit),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppButton(
                label: 'Re-sync reminders',
                leadingIcon: Icons.sync_outlined,
                variant: AppButtonVariant.outline,
                isLoading: viewModel.isResyncingReminders,
                onPressed: onResyncReminders,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

final class const _HabitsAndDataCard({
  required final int activeCount,
  required final int archivedCount,
  required final VoidCallback onOpenArchivedHabits,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final String archivedLabel = archivedCount == 1
        ? '1 archived habit'
        : '$archivedCount archived habits';

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SettingsActionTile(
            icon: Icons.archive_outlined,
            title: 'Archived habits',
            subtitle: archivedCount == 0
                ? 'None archived right now'
                : '$archivedLabel · View, restore, or delete',
            semanticLabel:
                'Archived habits, $archivedLabel. Activate to view, restore, '
                'or delete archived habits.',
            trailing: AppStatusBadge(
              label: '$archivedCount',
              tone: AppStatusTone.neutral,
            ),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(tokens.radiusMd),
            ),
            onTap: onOpenArchivedHabits,
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacingUnit * 2,
              vertical: tokens.spacingUnit * 1.25,
            ),
            child: AppKeyValueRow(
              leadingIcon: Icons.storage_outlined,
              label: 'On-device storage',
              value: '$activeCount active · $archivedCount archived',
              trailing: const AppStatusBadge(
                label: 'Private',
                tone: AppStatusTone.success,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class const _DeveloperToolsCard({
  required final VoidCallback onOpenDesignSystem,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return AppCard(
      padding: EdgeInsets.zero,
      child: _SettingsActionTile(
        icon: Icons.palette_outlined,
        title: 'Design System Workbench',
        subtitle: 'Inspect all 10 theme presets and UI components',
        semanticLabel:
            'Design System Workbench. Inspect all 10 theme presets and UI '
            'components.',
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        onTap: onOpenDesignSystem,
      ),
    );
  }
}

final class _AboutSettingsCard extends StatelessWidget {
  const _AboutSettingsCard();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const AppKeyValueRow(
            leadingIcon: Icons.verified_outlined,
            label: AppEnv.appDisplayName,
            value: 'v1.0.0',
          ),
          SizedBox(height: tokens.spacingUnit * 0.5),
          Text(
            'Offline-first habit tracking. Your habits, streaks, and '
            'completion history stay on this device.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

final class const _SettingsActionTile({
  required final IconData icon,
  required final String title,
  required final String subtitle,
  required final String semanticLabel,
  required final BorderRadius borderRadius,
  required final VoidCallback onTap,
  final Widget? trailing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Semantics(
      container: true,
      button: true,
      enabled: true,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacingUnit * 2,
                vertical: tokens.spacingUnit * 1.5,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Icon(icon, color: scheme.onSurfaceVariant),
                  SizedBox(width: tokens.spacingUnit * 1.5),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: theme.textTheme.titleMedium),
                        SizedBox(height: tokens.spacingUnit * 0.25),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...<Widget>[
                    SizedBox(width: tokens.spacingUnit),
                    trailing!,
                  ],
                  SizedBox(width: tokens.spacingUnit * 0.5),
                  Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _PresetSwatchDots({required final DesignThemePreset preset})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    final ColorScheme scheme = brightness == Brightness.dark
        ? preset.darkScheme
        : preset.lightScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _SwatchDot(color: scheme.primary),
        const SizedBox(width: 4),
        _SwatchDot(color: scheme.secondary),
        const SizedBox(width: 4),
        _SwatchDot(color: scheme.tertiary),
      ],
    );
  }
}

final class const _SwatchDot({required final Color color})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.outline, width: 1),
      ),
      child: const SizedBox(width: 14, height: 14),
    );
  }
}

final class const _ThemePresetPickerBody({
  required final String activePresetId,
  required final ValueChanged<String> onSelectPreset,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < kDailyHabitsThemePresets.length; i++) ...<Widget>[
          _ThemePresetOptionTile(
            preset: kDailyHabitsThemePresets[i],
            isSelected: kDailyHabitsThemePresets[i].id == activePresetId,
            onTap: () => onSelectPreset(kDailyHabitsThemePresets[i].id),
          ),
          if (i < kDailyHabitsThemePresets.length - 1)
            SizedBox(height: tokens.spacingUnit),
        ],
        SizedBox(height: tokens.spacingUnit * 0.5),
        Text(
          'All presets pass WCAG 2.1 AA contrast in both light and dark modes.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

final class const _ThemePresetOptionTile({
  required final DesignThemePreset preset,
  required final bool isSelected,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final BorderRadius borderRadius = BorderRadius.circular(tokens.radiusMd);

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      label:
          '${preset.name}, ${preset.tagline}'
          '${isSelected ? ', selected' : ''}',
      child: Material(
        color: isSelected
            ? scheme.primaryContainer
            : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: isSelected ? scheme.primary : scheme.outline,
            width: isSelected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: EdgeInsets.all(tokens.spacingUnit * 1.5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    _PresetSwatchDots(preset: preset),
                    SizedBox(width: tokens.spacingUnit * 1.5),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            preset.name,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: isSelected
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: tokens.spacingUnit * 0.25),
                          Text(
                            preset.tagline,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: isSelected
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isSelected) ...<Widget>[
                      SizedBox(width: tokens.spacingUnit),
                      Icon(
                        Icons.check_circle,
                        color: scheme.onPrimaryContainer,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
