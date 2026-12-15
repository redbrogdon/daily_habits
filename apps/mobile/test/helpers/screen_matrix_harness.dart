import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Describes a single device, orientation, text-scale, inset, and platform
/// configuration used to verify a screen for layout and runtime errors.
@immutable
final class const ScreenViewportVariant({
  /// Human-readable label reported in failure diagnostics.
  required final String name,

  /// Logical viewport dimensions in density-independent pixels (`width x height`).
  required final Size logicalSize,

  /// Accessibility font scale factor applied via `MediaQuery`.
  final double textScaleFactor = 1.0,

  /// Simulated hardware safe-area insets (status bar, notch, home indicator).
  final EdgeInsets viewPadding = EdgeInsets.zero,

  /// Simulated bottom system UI overlap (e.g., on-screen soft keyboard height).
  final double viewInsetsBottom = 0.0,

  /// Target operating system override (`iOS`, `android`, `macOS`, etc.).
  final TargetPlatform platform = TargetPlatform.android,

  /// Active Material `ThemeMode` (`light` or `dark`).
  final ThemeMode themeMode = ThemeMode.light,
}) {
  /// Creates a [ScreenViewportVariant] test configuration.
  this;
}

/// Canonical matrix of device sizes, orientations, accessibility text scales,
/// soft-keyboard insets, themes, and target platforms.
const List<ScreenViewportVariant> kStandardScreenMatrix =
    <ScreenViewportVariant>[
      ScreenViewportVariant(
        name: 'compact-phone-portrait-320x568',
        logicalSize: Size(320, 568),
        platform: TargetPlatform.iOS,
      ),
      ScreenViewportVariant(
        name: 'phone-portrait-notch-390x844',
        logicalSize: Size(390, 844),
        viewPadding: EdgeInsets.only(top: 47, bottom: 34),
        platform: TargetPlatform.iOS,
      ),
      ScreenViewportVariant(
        name: 'phone-portrait-dark-android-360x800',
        logicalSize: Size(360, 800),
        viewPadding: EdgeInsets.only(top: 24, bottom: 16),
        platform: TargetPlatform.android,
        themeMode: ThemeMode.dark,
      ),
      ScreenViewportVariant(
        name: 'phone-landscape-844x390',
        logicalSize: Size(844, 390),
        viewPadding: EdgeInsets.only(left: 47, right: 47, bottom: 21),
        platform: TargetPlatform.iOS,
      ),
      ScreenViewportVariant(
        name: 'phone-portrait-200pct-text-360x800',
        logicalSize: Size(360, 800),
        textScaleFactor: 2.0,
        platform: TargetPlatform.android,
      ),
      ScreenViewportVariant(
        name: 'phone-portrait-keyboard-open-390x844',
        logicalSize: Size(390, 844),
        viewPadding: EdgeInsets.only(top: 47),
        viewInsetsBottom: 320,
        platform: TargetPlatform.iOS,
      ),
      ScreenViewportVariant(
        name: 'tablet-portrait-768x1024',
        logicalSize: Size(768, 1024),
        platform: TargetPlatform.iOS,
      ),
      ScreenViewportVariant(
        name: 'tablet-landscape-1024x768',
        logicalSize: Size(1024, 768),
        platform: TargetPlatform.android,
        themeMode: ThemeMode.dark,
      ),
      ScreenViewportVariant(
        name: 'desktop-wide-macos-1440x900',
        logicalSize: Size(1440, 900),
        platform: TargetPlatform.macOS,
      ),
    ];

/// Pumps the widget returned by [buildApp] across every [ScreenViewportVariant]
/// in [variants], failing immediately if any `RenderFlex` overflow, unbounded
/// constraint error, or uncaught framework exception occurs.
///
/// Set [settleAnimations] to `false` when testing indeterminate loading states
/// (such as `CircularProgressIndicator`) that intentionally animate forever.
Future<void> pumpScreenMatrix(
  WidgetTester tester,
  Widget Function(ThemeMode themeMode) buildApp, {
  List<ScreenViewportVariant> variants = kStandardScreenMatrix,
  bool settleAnimations = true,
  Future<void> Function(WidgetTester tester, ScreenViewportVariant variant)?
  verifyVariant,
}) async {
  final FlutterExceptionHandler? originalOnError = FlutterError.onError;

  try {
    for (final ScreenViewportVariant variant in variants) {
      final List<FlutterErrorDetails> capturedErrors = <FlutterErrorDetails>[];
      FlutterError.onError = (FlutterErrorDetails details) {
        capturedErrors.add(details);
      };

      debugDefaultTargetPlatformOverride = variant.platform;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = variant.logicalSize;
      tester.view.viewPadding = FakeViewPadding(
        left: variant.viewPadding.left,
        top: variant.viewPadding.top,
        right: variant.viewPadding.right,
        bottom: variant.viewPadding.bottom,
      );
      tester.view.padding = tester.view.viewPadding;
      tester.view.viewInsets = FakeViewPadding(
        bottom: variant.viewInsetsBottom,
      );
      tester.platformDispatcher.textScaleFactorTestValue =
          variant.textScaleFactor;

      await tester.pumpWidget(buildApp(variant.themeMode));
      if (settleAnimations) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump(const Duration(milliseconds: 250));
      }

      final Object? pendingException = tester.takeException();
      if (pendingException != null) {
        fail(
          'Viewport variant "${variant.name}" (${variant.logicalSize.width.toInt()}x'
          '${variant.logicalSize.height.toInt()}, platform: ${variant.platform.name}, '
          'textScale: ${variant.textScaleFactor}x, keyboard: ${variant.viewInsetsBottom}px) '
          'threw an uncaught exception:\n$pendingException',
        );
      }

      if (capturedErrors.isNotEmpty) {
        final String formatted = capturedErrors
            .map((FlutterErrorDetails d) => d.exceptionAsString())
            .join('\n---\n');
        fail(
          'Viewport variant "${variant.name}" (${variant.logicalSize.width.toInt()}x'
          '${variant.logicalSize.height.toInt()}, platform: ${variant.platform.name}, '
          'textScale: ${variant.textScaleFactor}x, keyboard: ${variant.viewInsetsBottom}px, '
          'theme: ${variant.themeMode.name}) triggered ${capturedErrors.length} '
          'Flutter layout/rendering error(s):\n$formatted',
        );
      }

      if (verifyVariant != null) {
        await verifyVariant(tester, variant);
      }
    }
  } finally {
    FlutterError.onError = originalOnError;
    debugDefaultTargetPlatformOverride = null;
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetViewPadding();
    tester.view.resetPadding();
    tester.view.resetViewInsets();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  }
}
