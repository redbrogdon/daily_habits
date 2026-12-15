import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../domain/models/habit_appearance.dart';
import '../themes/design_tokens.dart';
import '../themes/habit_appearance_tokens.dart';
import '../themes/habit_color_palette.dart';
import '../themes/theme_presets.dart';
import '../ui/app_buttons.dart';
import '../ui/app_feedback_states.dart';
import '../ui/app_habit_appearance.dart';
import '../ui/app_inputs.dart';
import '../ui/app_navigation_shell.dart';
import '../ui/app_surfaces.dart';
import 'launcher_icon_concepts.dart';

/// Interactive `/dev/design-system` workbench for evaluating all 10 Daily Habits
/// theme presets and the reusable accessible component catalog.
///
/// Mounted strictly behind `if (kDebugMode)` in `app_router.dart` so production
/// builds never expose development tooling.
final class const DesignSystemWorkbenchScreen({
  /// Candidate theme presets exposed in the live switcher.
  final List<DesignThemePreset> presets = kDailyHabitsThemePresets,

  /// Zero-based index of the preset displayed when the workbench opens.
  final int initialPresetIndex = 0,
  super.key,
}) extends StatefulWidget {
  /// Creates a [DesignSystemWorkbenchScreen].
  this;

  @override
  State<DesignSystemWorkbenchScreen> createState() =>
      _DesignSystemWorkbenchScreenState();
}

final class _DesignSystemWorkbenchScreenState
    extends State<DesignSystemWorkbenchScreen> {
  late int _presetIndex;
  Brightness _brightness = Brightness.light;
  bool _hasExplicitBrightness = false;
  WorkbenchComponentState _componentState = WorkbenchComponentState.idle;
  double _textScale = 1.0;
  double? _maxViewportWidth;
  TargetPlatform _platform = TargetPlatform.iOS;
  bool _hasInitializedPlatform = false;

  @override
  void initState() {
    super.initState();
    assert(
      widget.presets.isNotEmpty,
      'DesignSystemWorkbenchScreen requires at least one DesignThemePreset.',
    );
    _presetIndex = widget.initialPresetIndex.clamp(
      0,
      widget.presets.length - 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ThemeData ambientTheme = Theme.of(context);
    if (!_hasExplicitBrightness) {
      _brightness = ambientTheme.brightness;
    }
    if (!_hasInitializedPlatform) {
      final TargetPlatform ambientPlatform = ambientTheme.platform;
      if (ambientPlatform == TargetPlatform.iOS ||
          ambientPlatform == TargetPlatform.android ||
          ambientPlatform == TargetPlatform.macOS) {
        _platform = ambientPlatform;
      }
      _hasInitializedPlatform = true;
    }
  }

  void _stepPreset(int delta) {
    setState(() {
      _presetIndex =
          (_presetIndex + delta + widget.presets.length) %
          widget.presets.length;
    });
  }

  void _setBrightness(Brightness next) {
    setState(() {
      _brightness = next;
      _hasExplicitBrightness = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final DesignThemePreset preset = widget.presets[_presetIndex];
    final ThemeData previewTheme = preset.buildThemeData(
      brightness: _brightness,
      platform: _platform,
    );
    final MediaQueryData parentMedia = MediaQuery.of(context);
    final double effectiveScale = math.max(
      parentMedia.textScaler.scale(1.0),
      _textScale,
    );
    final MediaQueryData previewMedia = parentMedia.copyWith(
      textScaler: TextScaler.linear(effectiveScale),
    );

    return Theme(
      data: previewTheme,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${_presetIndex + 1}/${widget.presets.length}: ${preset.name}',
            overflow: TextOverflow.ellipsis,
          ),
          actions: <Widget>[
            AppIconButton(
              icon: Icons.chevron_left,
              tooltip: 'Previous theme',
              onPressed: () => _stepPreset(-1),
            ),
            AppIconButton(
              icon: Icons.chevron_right,
              tooltip: 'Next theme',
              onPressed: () => _stepPreset(1),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: EdgeInsets.all(preset.tokens.spacingUnit * 1.5),
            children: <Widget>[
              _WorkbenchInspectorBar(
                presets: widget.presets,
                selectedIndex: _presetIndex,
                brightness: _brightness,
                componentState: _componentState,
                textScale: _textScale,
                maxViewportWidth: _maxViewportWidth,
                platform: _platform,
                onPresetChanged: (int index) =>
                    setState(() => _presetIndex = index),
                onBrightnessChanged: _setBrightness,
                onStateChanged: (WorkbenchComponentState next) =>
                    setState(() => _componentState = next),
                onTextScaleChanged: (double next) =>
                    setState(() => _textScale = next),
                onViewportChanged: (double? width) =>
                    setState(() => _maxViewportWidth = width),
                onPlatformChanged: (TargetPlatform next) =>
                    setState(() => _platform = next),
              ),
              SizedBox(height: preset.tokens.spacingUnit * 2),
              MediaQuery(
                data: previewMedia,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: _maxViewportWidth ?? 960,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _PresetSummaryCard(preset: preset),
                        SizedBox(height: preset.tokens.spacingUnit * 2.5),
                        _DailyHabitsCatalog(
                          preset: preset,
                          simulatedState: _componentState,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class const _WorkbenchInspectorBar({
  required final List<DesignThemePreset> presets,
  required final int selectedIndex,
  required final Brightness brightness,
  required final WorkbenchComponentState componentState,
  required final double textScale,
  required final double? maxViewportWidth,
  required final TargetPlatform platform,
  required final ValueChanged<int> onPresetChanged,
  required final ValueChanged<Brightness> onBrightnessChanged,
  required final ValueChanged<WorkbenchComponentState> onStateChanged,
  required final ValueChanged<double> onTextScaleChanged,
  required final ValueChanged<double?> onViewportChanged,
  required final ValueChanged<TargetPlatform> onPlatformChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double strokeWidth = math.max(1.0, tokens.borderWidth);

    return Material(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        side: BorderSide(color: scheme.outline, width: strokeWidth),
      ),
      child: Padding(
        padding: EdgeInsets.all(tokens.spacingUnit * 1.5),
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 210),
              child: DropdownButton<int>(
                isExpanded: true,
                value: selectedIndex,
                onChanged: (int? idx) {
                  if (idx != null) {
                    onPresetChanged(idx);
                  }
                },
                items: List<DropdownMenuItem<int>>.generate(
                  presets.length,
                  (int i) => DropdownMenuItem<int>(
                    value: i,
                    child: Text(
                      '${i + 1}. ${presets[i].name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                ChoiceChip(
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: const Text('Light'),
                  selected: brightness == Brightness.light,
                  onSelected: (bool selected) {
                    if (selected) {
                      onBrightnessChanged(Brightness.light);
                    }
                  },
                ),
                ChoiceChip(
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: const Text('Dark'),
                  selected: brightness == Brightness.dark,
                  onSelected: (bool selected) {
                    if (selected) {
                      onBrightnessChanged(Brightness.dark);
                    }
                  },
                ),
              ],
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: DropdownButton<WorkbenchComponentState>(
                isExpanded: true,
                value: componentState,
                onChanged: (WorkbenchComponentState? next) {
                  if (next != null) {
                    onStateChanged(next);
                  }
                },
                items: <DropdownMenuItem<WorkbenchComponentState>>[
                  for (final WorkbenchComponentState state
                      in WorkbenchComponentState.values)
                    DropdownMenuItem<WorkbenchComponentState>(
                      value: state,
                      child: Text(
                        'State: ${state.label}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 165),
              child: DropdownButton<double?>(
                isExpanded: true,
                value: maxViewportWidth,
                onChanged: onViewportChanged,
                items: const <DropdownMenuItem<double?>>[
                  DropdownMenuItem<double?>(
                    value: null,
                    child: Text('Width: Full', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem<double?>(
                    value: 390,
                    child: Text(
                      'Width: 390px',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem<double?>(
                    value: 768,
                    child: Text(
                      'Width: 768px',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 185),
              child: DropdownButton<TargetPlatform>(
                isExpanded: true,
                value: platform,
                onChanged: (TargetPlatform? next) {
                  if (next != null) {
                    onPlatformChanged(next);
                  }
                },
                items: const <DropdownMenuItem<TargetPlatform>>[
                  DropdownMenuItem<TargetPlatform>(
                    value: TargetPlatform.iOS,
                    child: Text(
                      'Platform: iOS',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem<TargetPlatform>(
                    value: TargetPlatform.android,
                    child: Text(
                      'Platform: Android',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem<TargetPlatform>(
                    value: TargetPlatform.macOS,
                    child: Text(
                      'Platform: macOS',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text('Text ${(textScale * 100).round()}%'),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Slider(
                    value: textScale,
                    min: 1.0,
                    max: 2.0,
                    divisions: 4,
                    label: '${(textScale * 100).round()}%',
                    onChanged: onTextScaleChanged,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class const _PresetSummaryCard({required final DesignThemePreset preset})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = preset.tokens;
    final double textRatio = wcagContrastRatio(
      scheme.onSurface,
      scheme.surface,
    );
    final double primaryRatio = wcagContrastRatio(
      scheme.onPrimary,
      scheme.primary,
    );
    final double outlineRatio = wcagContrastRatio(
      scheme.outline,
      scheme.surface,
    );
    final String buttonRadiusLabel = tokens.radiusButton >= 999
        ? 'Pill'
        : '${tokens.radiusButton.round()}px';

    return AppCard(
      elevated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(preset.name, style: theme.textTheme.headlineSmall),
          SizedBox(height: tokens.spacingUnit * 0.5),
          Text(
            preset.tagline,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          SizedBox(height: tokens.spacingUnit * 1.5),
          Wrap(
            spacing: tokens.spacingUnit,
            runSpacing: tokens.spacingUnit,
            children: <Widget>[
              AppStatusBadge(label: 'Card ${tokens.radiusMd.round()}px'),
              AppStatusBadge(label: 'Btn $buttonRadiusLabel'),
              AppStatusBadge(label: 'Border ${tokens.borderWidth}px'),
              AppStatusBadge(label: 'Space ${tokens.spacingUnit}px'),
              AppStatusBadge(
                label: 'Motion ${tokens.motionStandard.inMilliseconds}ms',
              ),
              AppStatusBadge(
                label:
                    'Text ${textRatio.toStringAsFixed(1)}:1 '
                    '${textRatio >= 4.5 ? "AA" : "Check"}',
                tone: textRatio >= 4.5
                    ? AppStatusTone.success
                    : AppStatusTone.error,
              ),
              AppStatusBadge(
                label:
                    'CTA ${primaryRatio.toStringAsFixed(1)}:1 '
                    '${primaryRatio >= 4.5 ? "AA" : "Check"}',
                tone: primaryRatio >= 4.5
                    ? AppStatusTone.success
                    : AppStatusTone.error,
              ),
              AppStatusBadge(
                label:
                    'Border ${outlineRatio.toStringAsFixed(1)}:1 '
                    '${outlineRatio >= 3.0 ? "AA" : "Check"}',
                tone: outlineRatio >= 3.0
                    ? AppStatusTone.success
                    : AppStatusTone.error,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

final class const _SectionHeader({
  required final String indexLabel,
  required final String title,
  required final String subtitle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: tokens.spacingUnit,
          runSpacing: tokens.spacingUnit * 0.5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            AppStatusBadge(label: indexLabel, tone: AppStatusTone.neutral),
            Text(title, style: theme.textTheme.titleLarge),
          ],
        ),
        SizedBox(height: tokens.spacingUnit * 0.5),
        Text(
          subtitle,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

final class const _DailyHabitsCatalog({
  required final DesignThemePreset preset,
  required final WorkbenchComponentState simulatedState,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final double sectionGap = preset.tokens.spacingUnit * 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _PaletteTypographyIconsSection(preset: preset),
        SizedBox(height: sectionGap),
        _ButtonsActionsSection(simulatedState: simulatedState),
        SizedBox(height: sectionGap),
        _InputsControlsSection(simulatedState: simulatedState),
        SizedBox(height: sectionGap),
        const _SurfacesBadgesSection(),
        SizedBox(height: sectionGap),
        _FeedbackStatesSection(simulatedState: simulatedState),
        SizedBox(height: sectionGap),
        const _NavigationPreviewSection(),
        SizedBox(height: sectionGap),
        _DomainHeroSliceSection(simulatedState: simulatedState),
        SizedBox(height: sectionGap),
        _HabitAppearanceShowcaseSection(simulatedState: simulatedState),
        SizedBox(height: sectionGap),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Section 1: Palette, Typography & Launcher Icon Concepts
// ---------------------------------------------------------------------------

final class const _PaletteTypographyIconsSection({
  required final DesignThemePreset preset,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    final List<_SwatchSpec> swatches = <_SwatchSpec>[
      _SwatchSpec(
        name: 'Primary',
        background: scheme.primary,
        foreground: scheme.onPrimary,
        minimumRatio: 4.5,
      ),
      _SwatchSpec(
        name: 'Secondary',
        background: scheme.secondary,
        foreground: scheme.onSecondary,
        minimumRatio: 4.5,
      ),
      _SwatchSpec(
        name: 'Surface',
        background: scheme.surface,
        foreground: scheme.onSurface,
        minimumRatio: 4.5,
      ),
      _SwatchSpec(
        name: 'Surface Variant',
        background: scheme.surface,
        foreground: scheme.onSurfaceVariant,
        minimumRatio: 4.5,
      ),
      _SwatchSpec(
        name: 'Surface Low',
        background: scheme.surfaceContainerLow,
        foreground: scheme.onSurface,
        minimumRatio: 4.5,
      ),
      _SwatchSpec(
        name: 'Outline Border',
        background: scheme.surface,
        foreground: scheme.outline,
        minimumRatio: 3.0,
      ),
      _SwatchSpec(
        name: 'Error',
        background: scheme.error,
        foreground: scheme.onError,
        minimumRatio: 4.5,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionHeader(
          indexLabel: 'Section 1',
          title: 'Palette, Typography & Launcher Icons',
          subtitle:
              'Live WCAG 2.1 AA contrast ratios, text scale hierarchy, and '
              'code-composed app icon concepts using active preset tokens.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double maxCardWidth = constraints.maxWidth < 360
                ? constraints.maxWidth
                : 220;
            return Wrap(
              spacing: tokens.spacingUnit * 1.25,
              runSpacing: tokens.spacingUnit * 1.25,
              children: <Widget>[
                for (final _SwatchSpec swatch in swatches)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: math.min(148, constraints.maxWidth),
                      maxWidth: maxCardWidth,
                    ),
                    child: _ColorSwatchTile(spec: swatch),
                  ),
              ],
            );
          },
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Typography Scale', style: theme.textTheme.titleMedium),
              SizedBox(height: tokens.spacingUnit),
              Text('Headline Medium', style: theme.textTheme.headlineMedium),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text('Headline Small', style: theme.textTheme.headlineSmall),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Title Large — Morning Habits',
                style: theme.textTheme.titleLarge,
              ),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Title Medium — Eat a healthy breakfast',
                style: theme.textTheme.titleMedium,
              ),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Body Large — Quick daily check-ins keep your streaks steady.',
                style: theme.textTheme.bodyLarge,
              ),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Body Medium — On-device storage keeps your medication routine private.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Label Large — 8:00 AM DAILY REMINDER',
                style: theme.textTheme.labelLarge,
              ),
              SizedBox(height: tokens.spacingUnit * 0.25),
              Text(
                'Label Small — Updated today',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: tokens.spacingUnit * 2),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Launcher Icon Concepts (10 Code-Composed Options)',
                style: theme.textTheme.titleMedium,
              ),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Ten distinct vector concepts rendered live with ${preset.name} '
                'colors, corner geometry, and stroke weights.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: tokens.spacingUnit * 1.5),
              const LauncherIconConceptsGrid(),
            ],
          ),
        ),
      ],
    );
  }
}

final class const _SwatchSpec({
  required final String name,
  required final Color background,
  required final Color foreground,
  required final double minimumRatio,
});

final class const _ColorSwatchTile({required final _SwatchSpec spec})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double ratio = wcagContrastRatio(spec.foreground, spec.background);
    final bool passes = ratio >= spec.minimumRatio;
    final String thresholdLabel = spec.minimumRatio >= 4.5 ? 'AA' : 'UI';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: spec.background,
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        border: Border.all(
          color: scheme.outline,
          width: math.max(1.0, tokens.borderWidth),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(tokens.spacingUnit * 1.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              spec.name,
              style: theme.textTheme.titleSmall?.copyWith(
                color: spec.foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: tokens.spacingUnit * 0.5),
            Text(
              '${ratio.toStringAsFixed(1)}:1 '
              '(${passes ? "$thresholdLabel Pass" : "Check"})',
              style: theme.textTheme.labelMedium?.copyWith(
                color: spec.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Section 2: Buttons & Actions
// ---------------------------------------------------------------------------

final class const _ButtonsActionsSection({
  required final WorkbenchComponentState simulatedState,
}) extends StatefulWidget {
  @override
  State<_ButtonsActionsSection> createState() => _ButtonsActionsSectionState();
}

final class _ButtonsActionsSectionState extends State<_ButtonsActionsSection> {
  String _lastAction = 'Tap any button to inspect state & focus feedback.';

  void _recordTap(String name) {
    setState(() => _lastAction = 'Last triggered: $name');
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool isLoading =
        widget.simulatedState == WorkbenchComponentState.loading;
    final bool isDisabled =
        widget.simulatedState == WorkbenchComponentState.disabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionHeader(
          indexLabel: 'Section 2',
          title: 'Buttons & Actions',
          subtitle:
              'Five semantic AppButton hierarchies and 48x48dp AppIconButton '
              'targets honoring Idle, Loading, and Disabled workbench states.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: tokens.spacingUnit * 1.25,
                runSpacing: tokens.spacingUnit * 1.25,
                children: <Widget>[
                  AppButton(
                    label: 'Complete Habit',
                    leadingIcon: Icons.check,
                    variant: AppButtonVariant.primary,
                    isLoading: isLoading,
                    onPressed: isDisabled ? null : () => _recordTap('Primary'),
                  ),
                  AppButton(
                    label: 'Add Reminder',
                    leadingIcon: Icons.alarm,
                    variant: AppButtonVariant.secondary,
                    isLoading: isLoading,
                    onPressed: isDisabled
                        ? null
                        : () => _recordTap('Secondary'),
                  ),
                  AppButton(
                    label: 'Skip Today',
                    variant: AppButtonVariant.outline,
                    isLoading: isLoading,
                    onPressed: isDisabled ? null : () => _recordTap('Outline'),
                  ),
                  AppButton(
                    label: 'Details',
                    variant: AppButtonVariant.ghost,
                    isLoading: isLoading,
                    onPressed: isDisabled ? null : () => _recordTap('Ghost'),
                  ),
                  AppButton(
                    label: 'Delete Habit',
                    leadingIcon: Icons.delete_outline,
                    variant: AppButtonVariant.destructive,
                    isLoading: isLoading,
                    onPressed: isDisabled
                        ? null
                        : () => _recordTap('Destructive'),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit * 1.75),
              Text('48x48dp Icon Actions', style: theme.textTheme.titleSmall),
              SizedBox(height: tokens.spacingUnit),
              Wrap(
                spacing: tokens.spacingUnit,
                runSpacing: tokens.spacingUnit,
                children: <Widget>[
                  AppIconButton(
                    icon: Icons.add,
                    tooltip: 'Create habit',
                    bordered: true,
                    onPressed: isDisabled || isLoading
                        ? null
                        : () => _recordTap('Add icon'),
                  ),
                  AppIconButton(
                    icon: Icons.notifications_outlined,
                    tooltip: 'Edit reminder',
                    bordered: true,
                    onPressed: isDisabled || isLoading
                        ? null
                        : () => _recordTap('Reminder icon'),
                  ),
                  AppIconButton(
                    icon: Icons.check_circle,
                    tooltip: 'Marked completed',
                    isSelected: true,
                    bordered: true,
                    onPressed: isDisabled || isLoading
                        ? null
                        : () => _recordTap('Selected icon'),
                  ),
                  AppIconButton(
                    icon: Icons.delete_outline,
                    tooltip: 'Delete habit',
                    isDestructive: true,
                    bordered: true,
                    onPressed: isDisabled || isLoading
                        ? null
                        : () => _recordTap('Delete icon'),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              Text(
                _lastAction,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Section 3: Inputs & Selection Controls
// ---------------------------------------------------------------------------

enum _HabitTimeOfDay { morning, anytime, evening }

final class const _InputsControlsSection({
  required final WorkbenchComponentState simulatedState,
}) extends StatefulWidget {
  @override
  State<_InputsControlsSection> createState() => _InputsControlsSectionState();
}

final class _InputsControlsSectionState extends State<_InputsControlsSection> {
  final TextEditingController _nameController = TextEditingController(
    text: 'Take morning medication',
  );
  final TextEditingController _searchController = TextEditingController();
  bool _reminderEnabled = true;
  bool _showStreaks = true;
  _HabitTimeOfDay _timeOfDay = _HabitTimeOfDay.morning;

  @override
  void dispose() {
    _nameController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final bool isDisabled =
        widget.simulatedState == WorkbenchComponentState.disabled;
    final bool isError = widget.simulatedState == WorkbenchComponentState.error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionHeader(
          indexLabel: 'Section 3',
          title: 'Inputs & Selection Controls',
          subtitle:
              'WCAG 1.4.11 resting outline borders, error validation states, '
              'search bar, toggles, and schedule filter chips.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppTextField(
                label: 'Habit name',
                controller: _nameController,
                enabled: !isDisabled,
                helperText: 'Keep it short and clear for quick check-ins.',
                errorText: isError ? 'Enter a habit name before saving.' : null,
                prefixIcon: const Icon(Icons.edit_outlined),
              ),
              SizedBox(height: tokens.spacingUnit * 1.75),
              AppSearchBar(
                hintText: 'Search daily habits...',
                controller: _searchController,
                enabled: !isDisabled,
                showClearButton: _searchController.text.isNotEmpty,
                onChanged: (_) => setState(() {}),
                onClear: () {
                  _searchController.clear();
                  setState(() {});
                },
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Morning reminder (8:00 AM)'),
                subtitle: const Text('Gentle on-device check-in alert'),
                value: _reminderEnabled,
                onChanged: isDisabled
                    ? null
                    : (bool value) => setState(() => _reminderEnabled = value),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Show 7-day streak dots on home'),
                value: _showStreaks,
                onChanged: isDisabled
                    ? null
                    : (bool? value) {
                        if (value != null) {
                          setState(() => _showStreaks = value);
                        }
                      },
              ),
              SizedBox(height: tokens.spacingUnit),
              Text(
                'Preferred routine window',
                style: theme.textTheme.titleSmall,
              ),
              SizedBox(height: tokens.spacingUnit),
              AppChoiceChips<_HabitTimeOfDay>(
                semanticGroupLabel: 'Preferred routine window',
                selectedValue: _timeOfDay,
                onSelected: isDisabled
                    ? null
                    : (_HabitTimeOfDay next) =>
                          setState(() => _timeOfDay = next),
                options: const <AppChoiceOption<_HabitTimeOfDay>>[
                  AppChoiceOption<_HabitTimeOfDay>(
                    value: _HabitTimeOfDay.morning,
                    label: 'Morning',
                    icon: Icons.wb_sunny_outlined,
                  ),
                  AppChoiceOption<_HabitTimeOfDay>(
                    value: _HabitTimeOfDay.anytime,
                    label: 'Anytime',
                    icon: Icons.schedule,
                  ),
                  AppChoiceOption<_HabitTimeOfDay>(
                    value: _HabitTimeOfDay.evening,
                    label: 'Evening',
                    icon: Icons.nightlight_outlined,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Section 4: Surfaces, Cards & Badges
// ---------------------------------------------------------------------------

final class const _SurfacesBadgesSection() extends StatefulWidget {
  @override
  State<_SurfacesBadgesSection> createState() => _SurfacesBadgesSectionState();
}

final class _SurfacesBadgesSectionState extends State<_SurfacesBadgesSection> {
  int _cardTapCount = 0;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionHeader(
          indexLabel: 'Section 4',
          title: 'Surfaces, Cards & Badges',
          subtitle:
              'Static and accessible interactive AppCards, semantic status '
              'badges, and adaptive key-value metadata rows.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Status Badges', style: theme.textTheme.titleSmall),
              SizedBox(height: tokens.spacingUnit),
              Wrap(
                spacing: tokens.spacingUnit,
                runSpacing: tokens.spacingUnit,
                children: const <Widget>[
                  AppStatusBadge(
                    label: 'Completed',
                    tone: AppStatusTone.success,
                    icon: Icons.check_circle_outline,
                  ),
                  AppStatusBadge(
                    label: 'Due 8:00 AM',
                    tone: AppStatusTone.warning,
                    icon: Icons.alarm,
                  ),
                  AppStatusBadge(
                    label: 'Missed',
                    tone: AppStatusTone.error,
                    icon: Icons.error_outline,
                  ),
                  AppStatusBadge(
                    label: 'Scheduled',
                    tone: AppStatusTone.neutral,
                    icon: Icons.event_repeat,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit * 1.5),
              const Divider(),
              const AppKeyValueRow(
                label: 'Daily goal',
                value: '3 of 4 habits',
                leadingIcon: Icons.track_changes,
              ),
              const AppKeyValueRow(
                label: 'Current streak',
                value: '12 days',
                leadingIcon: Icons.local_fire_department_outlined,
              ),
              const AppKeyValueRow(
                label: 'Storage mode',
                value: 'Private on-device',
                leadingIcon: Icons.lock_outline,
              ),
            ],
          ),
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppCard(
          elevated: true,
          semanticLabel:
              'Interactive habit summary card, tapped $_cardTapCount times',
          onTap: () => setState(() => _cardTapCount += 1),
          child: Row(
            children: <Widget>[
              Icon(Icons.touch_app_outlined, color: scheme.primary),
              SizedBox(width: tokens.spacingUnit * 1.5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Interactive Tappable Card',
                      style: theme.textTheme.titleMedium,
                    ),
                    SizedBox(height: tokens.spacingUnit * 0.25),
                    Text(
                      'Semantics wraps InkWell with ExcludeSemantics inside '
                      '(taps: $_cardTapCount).',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Section 5: All 5 UX Feedback States
// ---------------------------------------------------------------------------

final class const _FeedbackStatesSection({
  required final WorkbenchComponentState simulatedState,
}) extends StatefulWidget {
  @override
  State<_FeedbackStatesSection> createState() => _FeedbackStatesSectionState();
}

final class _FeedbackStatesSectionState extends State<_FeedbackStatesSection> {
  String _modalStatus = 'No modal triggered yet.';

  Future<void> _openConfirmDialog() async {
    final bool? confirmed = await showAppConfirmDialog(
      context: context,
      title: 'Archive habit?',
      message:
          'Archiving hides this habit from today while keeping your past '
          'streak history intact.',
      confirmLabel: 'Archive',
      isDestructive: true,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _modalStatus = confirmed == true
          ? 'Dialog confirmed.'
          : 'Dialog dismissed safely.';
    });
  }

  Future<void> _openModalSheet() async {
    final String? choice = await showAppModalSheet<String>(
      context: context,
      title: 'Quick Reminder Preset',
      bodyBuilder: (BuildContext sheetContext) {
        final AppDesignTokens tokens = AppDesignTokens.of(sheetContext);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Choose when Daily Habits should nudge you for morning medication.',
              style: Theme.of(sheetContext).textTheme.bodyMedium,
            ),
            SizedBox(height: tokens.spacingUnit * 1.5),
            AppButton(
              label: '8:00 AM — With breakfast',
              variant: AppButtonVariant.primary,
              expand: true,
              onPressed: () =>
                  popOwnModalRoute<String>(sheetContext, '8:00 AM'),
            ),
            SizedBox(height: tokens.spacingUnit),
            AppButton(
              label: '9:00 PM — Evening wind-down',
              variant: AppButtonVariant.outline,
              expand: true,
              onPressed: () =>
                  popOwnModalRoute<String>(sheetContext, '9:00 PM'),
            ),
          ],
        );
      },
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _modalStatus = choice != null
          ? 'Bottom sheet selected: $choice.'
          : 'Bottom sheet closed safely.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionHeader(
          indexLabel: 'Section 5',
          title: 'All 5 UX Feedback States',
          subtitle:
              'Loading skeleton, empty CTA, retryable error banner, offline '
              'banner, and route-guarded modals (active state: '
              '${widget.simulatedState.label}).',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        const AppSkeletonCard(semanticLabel: 'Loading daily habits'),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppEmptyStateCard(
          icon: Icons.wb_twilight,
          title: 'No daily habits yet',
          description:
              'Start small with a healthy breakfast or morning medication '
              'check-in.',
          actionLabel: 'Add your first habit',
          onAction: widget.simulatedState == WorkbenchComponentState.disabled
              ? null
              : () => setState(() => _modalStatus = 'Empty CTA tapped.'),
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppErrorBanner(
          title: 'Could not save check-in',
          message:
              'Local storage was busy while recording your habit. Try again.',
          onRetry: () => setState(() => _modalStatus = 'Retry tapped.'),
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        const AppOfflineBanner(
          message:
              'Working offline. All habit check-ins remain safely saved on '
              'this device.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Route-Guarded Modals', style: theme.textTheme.titleSmall),
              SizedBox(height: tokens.spacingUnit),
              Wrap(
                spacing: tokens.spacingUnit * 1.25,
                runSpacing: tokens.spacingUnit * 1.25,
                children: <Widget>[
                  AppButton(
                    label: 'Open Confirm Dialog',
                    variant: AppButtonVariant.outline,
                    onPressed: _openConfirmDialog,
                  ),
                  AppButton(
                    label: 'Open Bottom Sheet',
                    variant: AppButtonVariant.secondary,
                    onPressed: _openModalSheet,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit),
              Text(
                _modalStatus,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Section 6: Adaptive Navigation Preview
// ---------------------------------------------------------------------------

final class const _NavigationPreviewSection() extends StatefulWidget {
  @override
  State<_NavigationPreviewSection> createState() =>
      _NavigationPreviewSectionState();
}

final class _NavigationPreviewSectionState
    extends State<_NavigationPreviewSection> {
  static const List<AppNavigationDestination> _destinations =
      <AppNavigationDestination>[
        AppNavigationDestination(
          label: 'Today',
          icon: Icons.check_circle_outline,
          selectedIcon: Icons.check_circle,
        ),
        AppNavigationDestination(
          label: 'Streaks',
          icon: Icons.calendar_today_outlined,
          selectedIcon: Icons.calendar_today,
        ),
        AppNavigationDestination(
          label: 'Settings',
          icon: Icons.tune_outlined,
          selectedIcon: Icons.tune,
        ),
      ];

  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final AppNavigationDestination active = _destinations[_selectedIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionHeader(
          indexLabel: 'Section 6',
          title: 'Adaptive Navigation Preview',
          subtitle:
              'AppAdaptiveScaffold switches between bottom NavigationBar '
              '(<600px), NavigationRail (600–1023px), and extended rail '
              '(>=1024px). Toggle Width in the inspector bar.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppAdaptiveNavigationPreview(
          destinations: _destinations,
          selectedIndex: _selectedIndex,
          onDestinationSelected: (int index) =>
              setState(() => _selectedIndex = index),
          previewBody: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${active.label} Workspace',
                style: theme.textTheme.titleMedium,
              ),
              SizedBox(height: tokens.spacingUnit * 0.5),
              Text(
                'Previewing destination ${_selectedIndex + 1} of '
                '${_destinations.length} using active theme surfaces.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Section 7: Domain Hero Slice (Daily Habits Interactive Preview)
// ---------------------------------------------------------------------------

final class const _HeroHabitItem({
  required final String id,
  required final String title,
  required final bool isCompleted,
  final String? reminderLabel,
}) {
  _HeroHabitItem copyWith({bool? isCompleted}) => _HeroHabitItem(
    id: id,
    title: title,
    isCompleted: isCompleted ?? this.isCompleted,
    reminderLabel: reminderLabel,
  );
}

final class const _DomainHeroSliceSection({
  required final WorkbenchComponentState simulatedState,
}) extends StatefulWidget {
  @override
  State<_DomainHeroSliceSection> createState() =>
      _DomainHeroSliceSectionState();
}

final class _DomainHeroSliceSectionState
    extends State<_DomainHeroSliceSection> {
  List<_HeroHabitItem> _habits = const <_HeroHabitItem>[
    _HeroHabitItem(
      id: 'breakfast',
      title: 'Eat a healthy breakfast',
      isCompleted: true,
    ),
    _HeroHabitItem(
      id: 'medication',
      title: 'Take morning medication',
      isCompleted: false,
      reminderLabel: '8:00 AM',
    ),
    _HeroHabitItem(id: 'stretch', title: 'Evening stretch', isCompleted: false),
  ];

  void _toggleHabit(String id) {
    setState(() {
      _habits = <_HeroHabitItem>[
        for (final _HeroHabitItem item in _habits)
          if (item.id == id)
            item.copyWith(isCompleted: !item.isCompleted)
          else
            item,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final int completedCount = _habits
        .where((_HeroHabitItem h) => h.isCompleted)
        .length;
    final double progress = _habits.isEmpty
        ? 0
        : completedCount / _habits.length;
    final int progressPercent = (progress * 100).round();
    final bool isDisabled =
        widget.simulatedState == WorkbenchComponentState.disabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionHeader(
          indexLabel: 'Section 7',
          title: 'Domain Hero Slice: Daily Habits',
          subtitle:
              'Interactive daily check-in card so you can evaluate all 10 '
              'themes directly against your real Daily Habits experience.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        if (widget.simulatedState ==
            WorkbenchComponentState.offline) ...<Widget>[
          const AppOfflineBanner(),
          SizedBox(height: tokens.spacingUnit * 1.5),
        ],
        if (widget.simulatedState == WorkbenchComponentState.loading)
          const AppSkeletonCard(semanticLabel: 'Loading daily habits card')
        else
          AppCard(
            elevated: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: tokens.spacingUnit,
                  runSpacing: tokens.spacingUnit,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text("Today's Habits", style: theme.textTheme.titleLarge),
                    const AppStatusBadge(
                      label: '7-day streak',
                      tone: AppStatusTone.success,
                      icon: Icons.local_fire_department_outlined,
                    ),
                  ],
                ),
                SizedBox(height: tokens.spacingUnit),
                Text(
                  '$completedCount of ${_habits.length} completed',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: tokens.spacingUnit * 0.75),
                ClipRRect(
                  borderRadius: BorderRadius.circular(tokens.radiusSm),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    value: progress,
                    semanticsLabel: 'Daily habit completion progress',
                    // Flutter 3.50+ asserts numeric "0"-"100" semanticsValue.
                    semanticsValue: '$progressPercent',
                  ),
                ),
                SizedBox(height: tokens.spacingUnit * 1.5),
                _SevenDayDotStrip(
                  todayComplete: completedCount == _habits.length,
                ),
                SizedBox(height: tokens.spacingUnit * 1.5),
                for (int i = 0; i < _habits.length; i++) ...<Widget>[
                  _HeroHabitRow(
                    habit: _habits[i],
                    onToggle: isDisabled
                        ? null
                        : () => _toggleHabit(_habits[i].id),
                  ),
                  if (i < _habits.length - 1)
                    SizedBox(height: tokens.spacingUnit),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

final class const _SevenDayDotStrip({required final bool todayComplete})
    extends StatelessWidget {
  static const List<(String, bool)> _priorDays = <(String, bool)>[
    ('M', true),
    ('T', true),
    ('W', true),
    ('T', true),
    ('F', true),
    ('S', true),
  ];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final int completedDays = 6 + (todayComplete ? 1 : 0);

    return Semantics(
      container: true,
      label: '$completedDays of 7 days completed this week',
      child: ExcludeSemantics(
        child: Wrap(
          spacing: tokens.spacingUnit,
          runSpacing: tokens.spacingUnit,
          children: <Widget>[
            for (final (String day, bool done) in _priorDays)
              _DayDotChip(
                dayLabel: day,
                isDone: done,
                isToday: false,
                theme: theme,
                scheme: scheme,
                tokens: tokens,
              ),
            _DayDotChip(
              dayLabel: 'S',
              isDone: todayComplete,
              isToday: true,
              theme: theme,
              scheme: scheme,
              tokens: tokens,
            ),
          ],
        ),
      ),
    );
  }
}

final class const _DayDotChip({
  required final String dayLabel,
  required final bool isDone,
  required final bool isToday,
  required final ThemeData theme,
  required final ColorScheme scheme,
  required final AppDesignTokens tokens,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final (Color fill, Color foreground) = switch ((isDone, isToday)) {
      (true, _) => (scheme.primary, scheme.onPrimary),
      (false, true) => (scheme.primaryContainer, scheme.onPrimaryContainer),
      (false, false) => (
        scheme.surfaceContainerLowest,
        scheme.onSurfaceVariant,
      ),
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        border: Border.all(
          color: isToday ? scheme.primary : scheme.outline,
          width: math.max(1.0, tokens.borderWidth),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Center(
            widthFactor: 1,
            child: Text(
              dayLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _HeroHabitRow({
  required final _HeroHabitItem habit,
  required final VoidCallback? onToggle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final BorderRadius borderRadius = BorderRadius.circular(tokens.radiusMd);
    final String reminderSuffix = habit.reminderLabel != null
        ? ', reminder ${habit.reminderLabel}'
        : '';
    final String statusText = habit.isCompleted ? 'completed' : 'not completed';

    return Semantics(
      container: true,
      button: true,
      enabled: onToggle != null,
      checked: habit.isCompleted,
      label: '${habit.title}$reminderSuffix, $statusText',
      child: Material(
        color: habit.isCompleted
            ? scheme.primaryContainer
            : scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: habit.isCompleted ? scheme.primary : scheme.outline,
            width: math.max(1.0, tokens.borderWidth),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onToggle,
          borderRadius: borderRadius,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacingUnit * 1.5,
                  vertical: tokens.spacingUnit * 1.25,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      habit.isCompleted
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: habit.isCompleted
                          ? scheme.onPrimaryContainer
                          : scheme.primary,
                    ),
                    SizedBox(width: tokens.spacingUnit * 1.5),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            habit.title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: habit.isCompleted
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurface,
                              decoration: habit.isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          if (habit.reminderLabel != null) ...<Widget>[
                            SizedBox(height: tokens.spacingUnit * 0.5),
                            AppStatusBadge(
                              label: habit.reminderLabel!,
                              tone: habit.isCompleted
                                  ? AppStatusTone.success
                                  : AppStatusTone.warning,
                              icon: Icons.alarm,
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
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Section 8: Habit Appearance (Icons, Colors & Muted Archived Badges)
// ---------------------------------------------------------------------------

final class const _HabitAppearanceShowcaseSection({
  required final WorkbenchComponentState simulatedState,
}) extends StatefulWidget {
  @override
  State<_HabitAppearanceShowcaseSection> createState() =>
      _HabitAppearanceShowcaseSectionState();
}

final class _HabitAppearanceShowcaseSectionState
    extends State<_HabitAppearanceShowcaseSection> {
  HabitIcon _selectedIcon = HabitIcon.diet;
  HabitColor _selectedColor = HabitColor.pine;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final HabitColorTokens colorTokens = habitColorTokensFor(
      context,
      _selectedColor,
    );
    final bool isDisabled =
        widget.simulatedState == WorkbenchComponentState.disabled;

    final double accentTextRatio = wcagContrastRatio(
      colorTokens.onAccent,
      colorTokens.accent,
    );
    final double containerTextRatio = wcagContrastRatio(
      colorTokens.onContainer,
      colorTokens.container,
    );
    final double accentSurfaceRatio = wcagContrastRatio(
      colorTokens.accent,
      scheme.surface,
    );
    final bool accentTextPasses = accentTextRatio >= 4.5;
    final bool badgeTextPasses = containerTextRatio >= 4.5;
    final bool surfaceUiPasses = accentSurfaceRatio >= 3.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SectionHeader(
          indexLabel: 'Section 8',
          title: 'Habit Appearance',
          subtitle:
              'Curated 12-icon catalog, 10 WCAG 2.1 AA Nordic Calm colors, '
              'HabitIconBadge sizes (including muted archived state), and '
              'inline pickers.',
        ),
        SizedBox(height: tokens.spacingUnit * 1.5),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'HabitIconBadge Variants (${_selectedIcon.label} · '
                '${_selectedColor.label})',
                style: theme.textTheme.titleSmall,
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              Wrap(
                spacing: tokens.spacingUnit * 1.5,
                runSpacing: tokens.spacingUnit,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  _BadgeSizePreview(
                    label: 'Small',
                    badge: HabitIconBadge(
                      icon: _selectedIcon,
                      color: _selectedColor,
                      size: HabitIconBadgeSize.small,
                    ),
                  ),
                  _BadgeSizePreview(
                    label: 'Medium',
                    badge: HabitIconBadge(
                      icon: _selectedIcon,
                      color: _selectedColor,
                      size: HabitIconBadgeSize.medium,
                    ),
                  ),
                  _BadgeSizePreview(
                    label: 'Large',
                    badge: HabitIconBadge(
                      icon: _selectedIcon,
                      color: _selectedColor,
                      size: HabitIconBadgeSize.large,
                    ),
                  ),
                  _BadgeSizePreview(
                    label: 'Muted',
                    badge: HabitIconBadge(
                      icon: _selectedIcon,
                      color: _selectedColor,
                      size: HabitIconBadgeSize.medium,
                      muted: true,
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit * 1.5),
              Wrap(
                spacing: tokens.spacingUnit,
                runSpacing: tokens.spacingUnit * 0.75,
                children: <Widget>[
                  AppStatusBadge(
                    label:
                        'Accent ${accentTextRatio.toStringAsFixed(1)}:1 '
                        '${accentTextPasses ? 'AA' : 'Check'}',
                    tone: accentTextPasses
                        ? AppStatusTone.success
                        : AppStatusTone.error,
                  ),
                  AppStatusBadge(
                    label:
                        'Badge ${containerTextRatio.toStringAsFixed(1)}:1 '
                        '${badgeTextPasses ? 'AA' : 'Check'}',
                    tone: badgeTextPasses
                        ? AppStatusTone.success
                        : AppStatusTone.error,
                  ),
                  AppStatusBadge(
                    label:
                        'Surface ${accentSurfaceRatio.toStringAsFixed(1)}:1 '
                        '${surfaceUiPasses ? 'UI' : 'Check'}',
                    tone: surfaceUiPasses
                        ? AppStatusTone.success
                        : AppStatusTone.error,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacingUnit * 2),
              Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
              SizedBox(height: tokens.spacingUnit * 2),
              HabitIconPicker(
                selectedIcon: _selectedIcon,
                activeColor: _selectedColor,
                onSelected: isDisabled
                    ? null
                    : (HabitIcon next) => setState(() => _selectedIcon = next),
              ),
              SizedBox(height: tokens.spacingUnit * 2),
              HabitColorPicker(
                selectedColor: _selectedColor,
                onSelected: isDisabled
                    ? null
                    : (HabitColor next) =>
                          setState(() => _selectedColor = next),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

final class const _BadgeSizePreview({
  required final String label,
  required final Widget badge,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        badge,
        const SizedBox(width: 8),
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
