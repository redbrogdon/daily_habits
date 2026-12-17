import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_env.dart';
import '../../../data/repositories/habit_repository.dart';
import '../../../data/services/reminder_notification_service.dart';
import '../../../domain/models/habit.dart';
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

/// Settings (`/settings`) screen surfacing appearance preferences, reminder
/// permissions & timezone diagnostics, archived habits access, local storage
/// status, and debug-only design workbench tools.
final class const SettingsScreen({
  /// ViewModel supplying settings preferences, permission status, and storage
  /// recovery commands.
  required final SettingsViewModel viewModel,

  /// Callback opening the Archived Habits screen (`/settings/archived`).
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
    unawaited(widget.viewModel.loadNotificationStatus());
  }

  @override
  void didUpdateWidget(SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      unawaited(widget.viewModel.loadNotificationStatus());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.viewModel.recheckOnResume());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _handleThemeModeChange(AppThemeMode mode) async {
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

  Future<void> _openThemePresetSheet() async {
    final String? selectedId = await showAppModalSheet<String>(
      context: context,
      title: 'Theme style',
      bodyBuilder: (BuildContext sheetContext) {
        return _ThemePresetSheetBody(
          selectedPresetId: widget.viewModel.themePresetId,
          onSelectPreset: (String presetId) =>
              popOwnModalRoute<String>(sheetContext, presetId),
        );
      },
    );
    if (selectedId == null || !mounted) {
      return;
    }
    final Result<HabitSettings> result = await widget.viewModel
        .setThemePresetId(selectedId);
    if (!mounted) {
      return;
    }
    if (result case Error<HabitSettings>(:final Exception error)) {
      _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _handleRequestNotifications() async {
    final NotificationPermissionStatus status = await widget.viewModel
        .requestNotificationPermission();
    if (!mounted) {
      return;
    }
    if (status == NotificationPermissionStatus.granted) {
      _showMessage('Notifications enabled for habit reminders.');
    } else if (status == NotificationPermissionStatus.denied) {
      _showMessage(
        'Notifications are blocked in system settings. Enable them to receive '
        'habit reminders.',
      );
    }
  }

  Future<void> _handleRequestExactAlarms() async {
    final ExactAlarmPermissionStatus status = await widget.viewModel
        .requestExactAlarmPermission();
    if (!mounted) {
      return;
    }
    if (status == ExactAlarmPermissionStatus.granted) {
      _showMessage('Exact reminder timing enabled.');
    }
  }

  Future<void> _handleToggleEndOfDayReminder(bool enabled) async {
    final Result<HabitSettings> result = await widget.viewModel
        .setEndOfDayReminderEnabled(enabled: enabled);
    if (!mounted) {
      return;
    }
    if (result case Error<HabitSettings>(:final Exception error)) {
      _showMessage(domainErrorToUiMessage(error));
    }
  }

  Future<void> _handlePickEndOfDayReminderTime() async {
    if (ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final HabitReminder currentTime =
        widget.viewModel.effectiveEndOfDayReminderTime;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: currentTime.hour,
        minute: currentTime.minute,
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    final Result<HabitSettings> result = await widget.viewModel
        .setEndOfDayReminderTime(hour: picked.hour, minute: picked.minute);
    if (!mounted) {
      return;
    }
    if (result case Error<HabitSettings>(:final Exception error)) {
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
            title: Semantics(header: true, child: const Text('Settings')),
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return _SettingsBody(
                  viewModel: widget.viewModel,
                  viewportWidth: constraints.maxWidth,
                  onThemeModeChanged: _handleThemeModeChange,
                  onOpenThemePresetSheet: _openThemePresetSheet,
                  onRequestNotifications: _handleRequestNotifications,
                  onRequestExactAlarms: _handleRequestExactAlarms,
                  onToggleEndOfDayReminder: (bool enabled) {
                    unawaited(_handleToggleEndOfDayReminder(enabled));
                  },
                  onPickEndOfDayReminderTime: () {
                    unawaited(_handlePickEndOfDayReminderTime());
                  },
                  onOpenArchivedHabits: widget.onOpenArchivedHabits,
                  onOpenDesignSystem: widget.onOpenDesignSystem,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

final class const _SettingsBody({
  required final SettingsViewModel viewModel,
  required final double viewportWidth,
  required final ValueChanged<AppThemeMode> onThemeModeChanged,
  required final VoidCallback onOpenThemePresetSheet,
  required final VoidCallback onRequestNotifications,
  required final VoidCallback onRequestExactAlarms,
  required final ValueChanged<bool> onToggleEndOfDayReminder,
  required final VoidCallback onPickEndOfDayReminderTime,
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

    final DesignThemePreset activePreset = AppTheme.presetForId(
      viewModel.themePresetId,
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            tokens.spacingUnit * 1.5,
            horizontalPadding,
            tokens.spacingUnit * 4,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const _SectionTitle(label: 'Appearance'),
              SizedBox(height: tokens.spacingUnit),
              _AppearanceSettingsCard(
                selectedThemeMode: viewModel.themeMode,
                activePreset: activePreset,
                onThemeModeChanged: onThemeModeChanged,
                onOpenThemePresetSheet: onOpenThemePresetSheet,
              ),
              SizedBox(height: tokens.spacingUnit * 2.5),
              const _SectionTitle(label: 'Reminders'),
              SizedBox(height: tokens.spacingUnit),
              _RemindersSettingsCard(
                remindersSupported: viewModel.remindersSupported,
                permissionStatus: viewModel.permissionStatus,
                exactAlarmStatus: viewModel.exactAlarmStatus,
                currentTimezone: viewModel.currentTimezone,
                isRequestingPermission: viewModel.isRequestingPermission,
                onRequestNotifications: onRequestNotifications,
                onRequestExactAlarms: onRequestExactAlarms,
              ),
              if (viewModel.remindersSupported) ...<Widget>[
                SizedBox(height: tokens.spacingUnit * 1.25),
                _EndOfDayReminderCard(
                  enabled: viewModel.endOfDayReminderEnabled,
                  effectiveTime: viewModel.effectiveEndOfDayReminderTime,
                  permissionStatus: viewModel.permissionStatus,
                  onToggleChanged: onToggleEndOfDayReminder,
                  onPickTime: onPickEndOfDayReminderTime,
                ),
              ],
              SizedBox(height: tokens.spacingUnit * 2.5),
              const _SectionTitle(label: 'Habits & data'),
              SizedBox(height: tokens.spacingUnit),
              _ArchivedHabitsEntryCard(
                archivedCount: viewModel.archivedHabitCount,
                onTap: onOpenArchivedHabits,
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              _LocalStorageSummaryCard(
                activeCount: viewModel.activeHabitCount,
                archivedCount: viewModel.archivedHabitCount,
              ),
              if (kDebugMode && onOpenDesignSystem != null) ...<Widget>[
                SizedBox(height: tokens.spacingUnit * 2.5),
                const _SectionTitle(label: 'Developer'),
                SizedBox(height: tokens.spacingUnit),
                _DeveloperWorkbenchCard(onTap: onOpenDesignSystem!),
              ],
              SizedBox(height: tokens.spacingUnit * 2.5),
              const _SectionTitle(label: 'About'),
              SizedBox(height: tokens.spacingUnit),
              const _AboutSettingsCard(),
            ],
          ),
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

final class const _SectionTitle({required final String label})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Semantics(
      header: true,
      child: Text(
        label,
        style: theme.textTheme.titleSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

final class const _AppearanceSettingsCard({
  required final AppThemeMode selectedThemeMode,
  required final DesignThemePreset activePreset,
  required final ValueChanged<AppThemeMode> onThemeModeChanged,
  required final VoidCallback onOpenThemePresetSheet,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final ColorScheme previewScheme = isDark
        ? activePreset.darkScheme
        : activePreset.lightScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Theme mode', style: theme.textTheme.titleMedium),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Choose light, dark, or match your device appearance.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              AppChoiceChips<AppThemeMode>(
                semanticGroupLabel: 'Theme mode',
                selectedValue: selectedThemeMode,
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
        SizedBox(height: tokens.spacingUnit * 1.25),
        AppCard(
          onTap: onOpenThemePresetSheet,
          semanticLabel:
              'Theme style: ${activePreset.name}. Change theme style',
          child: Row(
            children: <Widget>[
              _PresetSwatchBadge(previewScheme: previewScheme),
              SizedBox(width: tokens.spacingUnit * 1.5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Theme style', style: theme.textTheme.titleMedium),
                    SizedBox(height: tokens.spacingUnit * 0.25),
                    Text(
                      activePreset.name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: tokens.spacingUnit),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ],
    );
  }
}

final class const _PresetSwatchBadge({required final ColorScheme previewScheme})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: previewScheme.primaryContainer,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        border: Border.all(color: scheme.outline, width: 1),
      ),
      child: SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: previewScheme.primary,
              shape: BoxShape.circle,
            ),
            child: const SizedBox(width: 18, height: 18),
          ),
        ),
      ),
    );
  }
}

final class const _ThemePresetSheetBody({
  required final String selectedPresetId,
  required final ValueChanged<String> onSelectPreset,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool isDark = theme.brightness == Brightness.dark;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < kDailyHabitsThemePresets.length; i++) ...<Widget>[
          _ThemePresetOptionTile(
            preset: kDailyHabitsThemePresets[i],
            isSelected: kDailyHabitsThemePresets[i].id == selectedPresetId,
            isDark: isDark,
            onTap: () => onSelectPreset(kDailyHabitsThemePresets[i].id),
          ),
          if (i < kDailyHabitsThemePresets.length - 1)
            Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
        ],
        SizedBox(height: tokens.spacingUnit),
      ],
    );
  }
}

final class const _ThemePresetOptionTile({
  required final DesignThemePreset preset,
  required final bool isSelected,
  required final bool isDark,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final ColorScheme previewScheme = isDark
        ? preset.darkScheme
        : preset.lightScheme;

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      label: '${preset.name}. ${preset.tagline}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacingUnit * 0.75,
                vertical: tokens.spacingUnit * 1.25,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _PresetSwatchBadge(previewScheme: previewScheme),
                  SizedBox(width: tokens.spacingUnit * 1.5),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(preset.name, style: theme.textTheme.titleMedium),
                        SizedBox(height: tokens.spacingUnit * 0.25),
                        Text(
                          preset.tagline,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isSelected) ...<Widget>[
                    SizedBox(width: tokens.spacingUnit),
                    Icon(Icons.check_circle, color: scheme.primary),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _RemindersSettingsCard({
  required final bool remindersSupported,
  required final NotificationPermissionStatus permissionStatus,
  required final ExactAlarmPermissionStatus exactAlarmStatus,
  required final String? currentTimezone,
  required final bool isRequestingPermission,
  required final VoidCallback onRequestNotifications,
  required final VoidCallback onRequestExactAlarms,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    if (!remindersSupported) {
      return AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              Icons.notifications_off_outlined,
              color: scheme.onSurfaceVariant,
            ),
            SizedBox(width: tokens.spacingUnit * 1.5),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Local reminders unavailable',
                    style: theme.textTheme.titleMedium,
                  ),
                  SizedBox(height: tokens.spacingUnit * 0.35),
                  Text(
                    'Scheduled habit notifications are supported on Android '
                    'and iOS devices.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final (
      String statusLabel,
      AppStatusTone statusTone,
    ) = switch (permissionStatus) {
      NotificationPermissionStatus.granted => (
        'Allowed',
        AppStatusTone.success,
      ),
      NotificationPermissionStatus.denied => ('Blocked', AppStatusTone.error),
      NotificationPermissionStatus.notDetermined => (
        'Not enabled',
        AppStatusTone.warning,
      ),
      NotificationPermissionStatus.unsupported => (
        'Unavailable',
        AppStatusTone.neutral,
      ),
    };

    final bool showExactAlarmRow =
        exactAlarmStatus != ExactAlarmPermissionStatus.notApplicable;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: tokens.spacingUnit,
            runSpacing: tokens.spacingUnit * 0.75,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.notifications_outlined,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  SizedBox(width: tokens.spacingUnit),
                  Flexible(
                    child: Text(
                      'Notifications',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              AppStatusBadge(label: statusLabel, tone: statusTone),
            ],
          ),
          if (permissionStatus !=
              NotificationPermissionStatus.granted) ...<Widget>[
            SizedBox(height: tokens.spacingUnit * 0.75),
            Text(
              permissionStatus == NotificationPermissionStatus.denied
                  ? 'Notifications are turned off in system settings. Allow '
                        'notifications to receive daily habit reminders.'
                  : 'Allow notifications so Daily Habits can send scheduled '
                        'habit reminders.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: tokens.spacingUnit * 1.25),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton(
                label: permissionStatus == NotificationPermissionStatus.denied
                    ? 'Check again'
                    : 'Allow notifications',
                variant: permissionStatus == NotificationPermissionStatus.denied
                    ? AppButtonVariant.secondary
                    : AppButtonVariant.primary,
                isLoading: isRequestingPermission,
                onPressed: isRequestingPermission
                    ? null
                    : onRequestNotifications,
              ),
            ),
          ],
          if (showExactAlarmRow) ...<Widget>[
            SizedBox(height: tokens.spacingUnit * 1.25),
            Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
            SizedBox(height: tokens.spacingUnit * 1.25),
            Wrap(
              spacing: tokens.spacingUnit,
              runSpacing: tokens.spacingUnit * 0.75,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.alarm_outlined,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                    SizedBox(width: tokens.spacingUnit),
                    Flexible(
                      child: Text(
                        'Exact reminder timing',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                AppStatusBadge(
                  label: exactAlarmStatus == ExactAlarmPermissionStatus.granted
                      ? 'Exact'
                      : 'Flexible timing',
                  tone: exactAlarmStatus == ExactAlarmPermissionStatus.granted
                      ? AppStatusTone.success
                      : AppStatusTone.warning,
                ),
              ],
            ),
            if (exactAlarmStatus ==
                ExactAlarmPermissionStatus.denied) ...<Widget>[
              SizedBox(height: tokens.spacingUnit * 0.75),
              Text(
                'Reminders currently use flexible battery-friendly timing. '
                'Allow exact alarms for on-the-minute delivery.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppButton(
                  label: 'Allow exact alarms',
                  variant: AppButtonVariant.secondary,
                  onPressed: onRequestExactAlarms,
                ),
              ),
            ],
          ],
          SizedBox(height: tokens.spacingUnit * 1.25),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          SizedBox(height: tokens.spacingUnit * 0.5),
          AppKeyValueRow(
            label: 'Timezone',
            value: currentTimezone ?? 'Device local',
            leadingIcon: Icons.public_outlined,
          ),
        ],
      ),
    );
  }
}

final class const _EndOfDayReminderCard({
  required final bool enabled,
  required final HabitReminder effectiveTime,
  required final NotificationPermissionStatus permissionStatus,
  required final ValueChanged<bool> onToggleChanged,
  required final VoidCallback onPickTime,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final String formattedClock = formatReminderClock(context, effectiveTime);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'End-of-day reminder',
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Text(
              enabled ? formattedClock : 'Off',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            value: enabled,
            onChanged: onToggleChanged,
          ),
          SizedBox(height: tokens.spacingUnit * 0.5),
          Text(
            "One daily reminder to finish recording today's habits.",
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (enabled) ...<Widget>[
            SizedBox(height: tokens.spacingUnit * 1.25),
            AppButton(
              label: '$formattedClock — Change time',
              leadingIcon: Icons.access_time,
              variant: AppButtonVariant.outline,
              expand: true,
              onPressed: onPickTime,
            ),
            if (permissionStatus ==
                NotificationPermissionStatus.denied) ...<Widget>[
              SizedBox(height: tokens.spacingUnit),
              Text(
                'Notifications are turned off in system settings. Allow '
                'notifications above to receive your end-of-day reminder.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

final class const _ArchivedHabitsEntryCard({
  required final int archivedCount,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final String countText = archivedCount == 1
        ? '1 archived habit'
        : '$archivedCount archived habits';

    return AppCard(
      onTap: onTap,
      semanticLabel: 'Archived habits, $countText',
      child: Row(
        children: <Widget>[
          Icon(Icons.archive_outlined, color: scheme.onSurfaceVariant),
          SizedBox(width: tokens.spacingUnit * 1.5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Archived habits', style: theme.textTheme.titleMedium),
                SizedBox(height: tokens.spacingUnit * 0.25),
                Text(
                  'View, restore, or permanently delete archived habits.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: tokens.spacingUnit),
          AppStatusBadge(label: '$archivedCount', tone: AppStatusTone.neutral),
          SizedBox(width: tokens.spacingUnit * 0.5),
          Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

final class const _LocalStorageSummaryCard({
  required final int activeCount,
  required final int archivedCount,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppKeyValueRow(
            label: 'Saved habits',
            value: '$activeCount active · $archivedCount archived',
            leadingIcon: Icons.storage_outlined,
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          SizedBox(height: tokens.spacingUnit),
          Text(
            'All habits, check-in history, and preferences stay stored '
            'locally on this device.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

final class const _DeveloperWorkbenchCard({required final VoidCallback onTap})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return AppCard(
      onTap: onTap,
      semanticLabel:
          'Design System Workbench. Preview theme presets and components',
      child: Row(
        children: <Widget>[
          Icon(Icons.palette_outlined, color: scheme.primary),
          SizedBox(width: tokens.spacingUnit * 1.5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Design System Workbench',
                  style: theme.textTheme.titleMedium,
                ),
                SizedBox(height: tokens.spacingUnit * 0.25),
                Text(
                  'Preview theme presets, tokens, and component catalog.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: tokens.spacingUnit),
          Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

final class const _AboutSettingsCard() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const AppKeyValueRow(
            label: 'Application',
            value: AppEnv.appDisplayName,
            leadingIcon: Icons.check_circle_outline,
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          const AppKeyValueRow(
            label: 'Privacy',
            value: 'Offline-first on this device',
            leadingIcon: Icons.lock_outline,
          ),
        ],
      ),
    );
  }
}
