import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/themes/theme_presets.dart';
import 'package:daily_habits/ui/core/ui/app_habit_appearance.dart';
import 'package:daily_habits/ui/core/ui/app_surfaces.dart';
import 'package:daily_habits/ui/core/workbench/design_system_workbench_screen.dart';
import 'package:daily_habits/ui/settings/widgets/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/screen_matrix_harness.dart';

void main() {
  group('DesignSystemWorkbenchScreen', () {
    testWidgets('renders cleanly across full viewport & 200% text matrix', (
      WidgetTester tester,
    ) async {
      await pumpScreenMatrix(
        tester,
        (ThemeMode themeMode) => MaterialApp(
          themeMode: themeMode,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const DesignSystemWorkbenchScreen(),
        ),
        verifyVariant:
            (WidgetTester tester, ScreenViewportVariant variant) async {
              check(find.text('1/10: Morning Paper').evaluate()).isNotEmpty;
              check(
                find.text('Palette, Typography & Launcher Icons').evaluate(),
              ).isNotEmpty;

              // Scroll through all 8 catalog sections on narrow / 200%-text
              // viewports to ensure lazily built sections never overflow.
              if (variant.logicalSize.width <= 390 ||
                  variant.textScaleFactor >= 2.0) {
                await tester.scrollUntilVisible(
                  find.text("Today's Habits"),
                  400,
                  maxScrolls: 45,
                  scrollable: find.byType(Scrollable).first,
                );
                await tester.pumpAndSettle();
                check(find.text("Today's Habits").evaluate()).isNotEmpty;
              }
            },
      );
    });

    testWidgets('displays all 10 launcher icon concepts for the active theme', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const DesignSystemWorkbenchScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('10. Reminder Dial'),
        300,
        maxScrolls: 20,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      check(find.text('1. Sunrise Check Ring').evaluate()).isNotEmpty;
      check(find.text('5. Daybreak Horizon').evaluate()).isNotEmpty;
      check(find.text('6. Wellness Capsule').evaluate()).isNotEmpty;
      check(find.text('10. Reminder Dial').evaluate()).isNotEmpty;
    });

    testWidgets('cycles themes via stepper and toggles brightness & states', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const DesignSystemWorkbenchScreen(),
        ),
      );
      await tester.pumpAndSettle();

      check(find.text('1/10: Morning Paper').evaluate()).isNotEmpty;

      final Finder nextThemeButton = find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.chevron_right),
      );
      final Finder prevThemeButton = find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.chevron_left),
      );

      // Step forward via Next theme IconButton.
      await tester.tap(nextThemeButton);
      await tester.pumpAndSettle();
      check(find.text('2/10: Nordic Calm').evaluate()).isNotEmpty;

      // Step backward wraps cleanly back to Morning Paper then Solar Minimalist.
      await tester.tap(prevThemeButton);
      await tester.pumpAndSettle();
      check(find.text('1/10: Morning Paper').evaluate()).isNotEmpty;

      await tester.tap(prevThemeButton);
      await tester.pumpAndSettle();
      check(find.text('10/10: ${kDailyHabitsThemePresets[9].name}').evaluate())
          .isNotEmpty;

      // Toggle Dark brightness chip.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Dark'));
      await tester.pumpAndSettle();
      final ChoiceChip darkChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Dark'),
      );
      check(darkChip.selected).isTrue;

      // Switch simulated state to Error and verify inline text field error.
      await tester.tap(find.text('State: Idle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('State: Error').last);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Enter a habit name before saving.'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      check(find.text('Enter a habit name before saving.').evaluate())
          .isNotEmpty;

      // Switch simulated state to Loading (use pump, not pumpAndSettle,
      // because CircularProgressIndicator animates continuously).
      await tester.scrollUntilVisible(
        find.text('State: Error'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('State: Error'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('State: Loading').last);
      await tester.pump(const Duration(milliseconds: 200));

      check(find.byType(CircularProgressIndicator).evaluate()).isNotEmpty;
    });

    testWidgets(
      'supports interactive Domain Hero habit check-in and SemanticsAction.tap',
      (WidgetTester tester) async {
        final SemanticsHandle semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              home: const DesignSystemWorkbenchScreen(),
            ),
          );
          await tester.pumpAndSettle();

          // Scroll to interactive card in Section 4 and verify SemanticsAction.tap.
          final Finder interactiveCardFinder = find.byWidgetPredicate(
            (Widget w) =>
                w is AppCard &&
                w.semanticLabel != null &&
                w.semanticLabel!.startsWith('Interactive habit summary card'),
          );
          await tester.scrollUntilVisible(
            interactiveCardFinder,
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          check(
            tester
                .getSemantics(interactiveCardFinder)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

          await tester.tap(interactiveCardFinder);
          await tester.pumpAndSettle();
          check(find.textContaining('(taps: 1)').evaluate()).isNotEmpty;

          // Scroll to Section 7 Domain Hero Slice.
          await tester.scrollUntilVisible(
            find.text("Today's Habits"),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          final Finder medSemanticsFinder = find.bySemanticsLabel(
            'Take morning medication, reminder 8:00 AM, not completed',
          );
          await tester.scrollUntilVisible(
            medSemanticsFinder,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          check(find.text('1 of 3 completed').evaluate()).isNotEmpty;
          final LinearProgressIndicator beforeBar = tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              );
          check(beforeBar.semanticsValue).equals('33');

          // Verify custom InkWell target preserves SemanticsAction.tap.
          check(medSemanticsFinder.evaluate()).isNotEmpty;
          check(
            tester
                .getSemantics(medSemanticsFinder)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

          // Tap to complete medication habit and verify live progress updates.
          await tester.tap(medSemanticsFinder);
          await tester.pumpAndSettle();

          check(find.text('2 of 3 completed').evaluate()).isNotEmpty;
          final LinearProgressIndicator afterBar = tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              );
          check(afterBar.semanticsValue).equals('67');
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'opens and dismisses route-guarded confirm dialog & bottom sheet safely',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: const DesignSystemWorkbenchScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final Finder dialogBtn = find.text('Open Confirm Dialog');
        await tester.scrollUntilVisible(
          dialogBtn,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(dialogBtn);
        await tester.pumpAndSettle();
        check(find.text('Archive habit?').evaluate()).isNotEmpty;

        await tester.tap(find.text('Archive'));
        await tester.pumpAndSettle();
        check(find.text('Dialog confirmed.').evaluate()).isNotEmpty;
        // Underlying workbench screen remains mounted.
        check(find.text('1/10: Morning Paper').evaluate()).isNotEmpty;

        final Finder sheetBtn = find.text('Open Bottom Sheet');
        await tester.tap(sheetBtn);
        await tester.pumpAndSettle();
        check(find.text('Quick Reminder Preset').evaluate()).isNotEmpty;

        await tester.tap(find.text('8:00 AM — With breakfast'));
        await tester.pumpAndSettle();
        check(find.text('Bottom sheet selected: 8:00 AM.').evaluate())
            .isNotEmpty;
        check(find.text('1/10: Morning Paper').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'navigates from SettingsScreen debug action to /dev/design-system',
      (WidgetTester tester) async {
        final FakeLocalStorageService storageService =
            FakeLocalStorageService();
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();
        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storageService,
            reminderNotificationService: reminderService,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();

        final Finder workbenchCard = find.text('Design System Workbench');
        await tester.scrollUntilVisible(
          workbenchCard,
          200,
          scrollable: find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(workbenchCard);
        await tester.pumpAndSettle();

        check(find.text('2/10: Nordic Calm').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'scrolls all 8 sections with zero overflows at 320x568 and 200% text scale',
      (WidgetTester tester) async {
        final FlutterExceptionHandler? originalOnError = FlutterError.onError;
        final List<FlutterErrorDetails> scrollErrors = <FlutterErrorDetails>[];
        FlutterError.onError = (FlutterErrorDetails details) {
          scrollErrors.add(details);
        };

        try {
          for (final (Size size, double scale) in const <(Size, double)>[
            (Size(320, 568), 1.0),
            (Size(360, 800), 2.0),
          ]) {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = size;
            tester.platformDispatcher.textScaleFactorTestValue = scale;

            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.light(),
                darkTheme: AppTheme.dark(),
                home: const DesignSystemWorkbenchScreen(),
              ),
            );
            await tester.pumpAndSettle();

            await tester.scrollUntilVisible(
              find.text('Habit Appearance'),
              350,
              maxScrolls: 75,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();

            check(find.text('Habit Appearance').evaluate()).isNotEmpty;
            check(tester.takeException()).isNull;
            check(scrollErrors).isEmpty;
          }
        } finally {
          FlutterError.onError = originalOnError;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        }
      },
    );

    testWidgets(
      'switches adaptive navigation preview between NavigationRail and NavigationBar',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1024, 900);

        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              home: const DesignSystemWorkbenchScreen(),
            ),
          );
          await tester.pumpAndSettle();

          // At wide viewport (Full), Section 6 renders a NavigationRail.
          await tester.scrollUntilVisible(
            find.text('Adaptive Navigation Preview'),
            350,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          check(find.byType(NavigationRail).evaluate()).isNotEmpty;

          // Scroll back up and switch simulated width to 390px -> NavigationBar.
          await tester.scrollUntilVisible(
            find.text('Width: Full'),
            -350,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('Width: Full'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Width: 390px').last);
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            find.text('Adaptive Navigation Preview'),
            350,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          check(find.byType(NavigationBar).evaluate()).isNotEmpty;
        } finally {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        }
      },
    );

    testWidgets(
      'renders Section 8 Habit Appearance interactively in Light and Dark modes',
      (WidgetTester tester) async {
        for (final ThemeMode mode in const <ThemeMode>[
          ThemeMode.light,
          ThemeMode.dark,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              themeMode: mode,
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              home: const DesignSystemWorkbenchScreen(initialPresetIndex: 1),
            ),
          );
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            find.text('Habit Appearance'),
            400,
            maxScrolls: 60,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          check(find.text('Habit Appearance').evaluate()).isNotEmpty;
          check(find.byType(HabitIconBadge).evaluate().length)
              .isGreaterOrEqual(4);
          check(find.byType(HabitIconPicker).evaluate()).isNotEmpty;
          check(find.byType(HabitColorPicker).evaluate()).isNotEmpty;

          await tester.scrollUntilVisible(
            find.bySemanticsLabel('Ocean color'),
            200,
            maxScrolls: 20,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.bySemanticsLabel('Walk icon'));
          await tester.pumpAndSettle();
          await tester.tap(find.bySemanticsLabel('Ocean color'));
          await tester.pumpAndSettle();

          check(find.text('· Walk').evaluate()).isNotEmpty;
          check(find.text('· Ocean').evaluate()).isNotEmpty;
          check(tester.takeException()).isNull;
        }
      },
    );
  });
}
