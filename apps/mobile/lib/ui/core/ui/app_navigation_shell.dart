import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../themes/design_tokens.dart';

/// Navigation item configuration shared between bottom bar and rail layouts.
@immutable
final class const AppNavigationDestination({
  /// Concise destination title displayed in navigation controls.
  required final String label,

  /// Outlined icon displayed when this destination is unselected.
  required final IconData icon,

  /// Filled icon displayed when this destination is active.
  required final IconData selectedIcon,
}) {
  /// Creates an [AppNavigationDestination].
  this;
}

/// Adaptive navigation preview switching between a compact bottom
/// [NavigationBar] (`< breakpoint`) and a medium/expanded [NavigationRail]
/// (`>= breakpoint`).
final class const AppAdaptiveNavigationPreview({
  /// Ordered navigation destinations (requires at least 2 items).
  required final List<AppNavigationDestination> destinations,

  /// Zero-based index of the currently selected destination.
  required final int selectedIndex,

  /// Callback invoked when the user selects another destination.
  required final ValueChanged<int> onDestinationSelected,

  /// Content preview shown inside the active navigation pane.
  required final Widget previewBody,

  /// Width breakpoint in logical pixels switching from bottom bar to rail.
  final double breakpoint = 600,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppAdaptiveNavigationPreview].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double strokeWidth = math.max(1.0, tokens.borderWidth);
    final BorderRadius borderRadius = BorderRadius.circular(tokens.radiusMd);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool useRail = constraints.maxWidth >= breakpoint;
        final double scaledFont = MediaQuery.textScalerOf(context).scale(14);
        final double railHeight = scaledFont >= 22 ? 320 : 260;

        return Material(
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: borderRadius,
            side: BorderSide(color: scheme.outline, width: strokeWidth),
          ),
          clipBehavior: Clip.antiAlias,
          child: useRail
              ? _RailNavigationPreview(
                  destinations: destinations,
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onDestinationSelected,
                  previewBody: previewBody,
                  height: railHeight,
                )
              : _BottomBarNavigationPreview(
                  destinations: destinations,
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onDestinationSelected,
                  previewBody: previewBody,
                ),
        );
      },
    );
  }
}

final class const _RailNavigationPreview({
  required final List<AppNavigationDestination> destinations,
  required final int selectedIndex,
  required final ValueChanged<int> onDestinationSelected,
  required final Widget previewBody,
  required final double height,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          NavigationRail(
            backgroundColor: scheme.surfaceContainer,
            selectedIndex: selectedIndex,
            onDestinationSelected: onDestinationSelected,
            labelType: NavigationRailLabelType.all,
            destinations: <NavigationRailDestination>[
              for (final AppNavigationDestination item in destinations)
                NavigationRailDestination(
                  icon: Icon(item.icon),
                  selectedIcon: Icon(item.selectedIcon),
                  label: Text(item.label),
                ),
            ],
          ),
          VerticalDivider(width: 1, thickness: 1, color: scheme.outline),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(tokens.spacingUnit * 2),
              child: previewBody,
            ),
          ),
        ],
      ),
    );
  }
}

final class const _BottomBarNavigationPreview({
  required final List<AppNavigationDestination> destinations,
  required final int selectedIndex,
  required final ValueChanged<int> onDestinationSelected,
  required final Widget previewBody,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(tokens.spacingUnit * 2),
          child: previewBody,
        ),
        Divider(height: 1, thickness: 1, color: scheme.outline),
        NavigationBar(
          backgroundColor: scheme.surfaceContainer,
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: <NavigationDestination>[
            for (final AppNavigationDestination item in destinations)
              NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(item.selectedIcon),
                label: item.label,
              ),
          ],
        ),
      ],
    );
  }
}

/// Full-screen adaptive navigation shell switching between a bottom
/// [NavigationBar] on Compact viewports (`< 600px`), a labeled left
/// [NavigationRail] on Medium/narrow-Expanded viewports (`600px – 1023px`),
/// and an extended [NavigationRail] on wide Expanded viewports (`>= 1024px`).
final class const AppAdaptiveScaffold({
  /// Ordered primary navigation destinations (requires at least 2 items).
  required final List<AppNavigationDestination> destinations,

  /// Zero-based index of the active navigation branch.
  required final int selectedIndex,

  /// Callback invoked when the user switches navigation destinations.
  required final ValueChanged<int> onDestinationSelected,

  /// Active destination content rendered in the primary body area.
  required final Widget body,

  /// Optional floating action button shown on Compact (`< 600px`) viewports.
  final Widget? floatingActionButton,

  /// Optional leading action widget rendered atop the compact/medium rail.
  final Widget? railLeading,

  /// Optional leading action widget rendered atop the extended (`>= 1024px`)
  /// navigation rail; falls back to [railLeading] when omitted.
  final Widget? extendedRailLeading,

  /// Width breakpoint switching from bottom bar to navigation rail.
  final double railBreakpoint = 600,

  /// Width breakpoint extending the navigation rail with inline labels.
  final double extendedRailBreakpoint = 1024,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppAdaptiveScaffold].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final bool useRail = width >= railBreakpoint;
        final bool isExtended = width >= extendedRailBreakpoint;

        if (!useRail) {
          return Scaffold(
            body: body,
            floatingActionButton: floatingActionButton,
            bottomNavigationBar: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
                NavigationBar(
                  backgroundColor: scheme.surfaceContainer,
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onDestinationSelected,
                  destinations: <NavigationDestination>[
                    for (final AppNavigationDestination item in destinations)
                      NavigationDestination(
                        icon: Icon(item.icon),
                        selectedIcon: Icon(item.selectedIcon),
                        label: item.label,
                      ),
                  ],
                ),
              ],
            ),
          );
        }

        return Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _AdaptiveNavigationRailPane(
                destinations: destinations,
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                extended: isExtended,
                leading: isExtended
                    ? (extendedRailLeading ?? railLeading)
                    : railLeading,
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: scheme.outlineVariant,
              ),
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }
}

final class const _AdaptiveNavigationRailPane({
  required final List<AppNavigationDestination> destinations,
  required final int selectedIndex,
  required final ValueChanged<int> onDestinationSelected,
  required final bool extended,
  required final Widget? leading,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return SafeArea(
      right: false,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: NavigationRail(
                  backgroundColor: scheme.surfaceContainer,
                  extended: extended,
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onDestinationSelected,
                  labelType: extended
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  leading: leading == null
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 8),
                          child: leading,
                        ),
                  destinations: <NavigationRailDestination>[
                    for (final AppNavigationDestination item in destinations)
                      NavigationRailDestination(
                        icon: Icon(item.icon),
                        selectedIcon: Icon(item.selectedIcon),
                        label: Text(item.label),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
