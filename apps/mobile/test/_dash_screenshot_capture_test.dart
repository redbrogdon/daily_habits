import 'dart:io';
import 'dart:ui' as ui;

import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/ui/settings/widgets/settings_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _loadSdkFonts() async {
  String? flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null || flutterRoot.isEmpty) {
    final String resolved = Platform.resolvedExecutable;
    // .../bin/cache/dart-sdk/bin/dart or .../bin/cache/artifacts/engine/...
    final Directory dir = File(resolved).parent;
    Directory? cursor = dir;
    while (cursor != null) {
      if (Directory('${cursor.path}/bin/cache/artifacts/material_fonts')
          .existsSync()) {
        flutterRoot = cursor.path;
        break;
      }
      final Directory parent = cursor.parent;
      if (parent.path == cursor.path) {
        break;
      }
      cursor = parent;
    }
  }
  if (flutterRoot == null) {
    return;
  }
  final String fontsDir = '$flutterRoot/bin/cache/artifacts/material_fonts';

  final FontLoader roboto = FontLoader('Roboto');
  for (final String name in <String>[
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Italic.ttf',
  ]) {
    final File file = File('$fontsDir/$name');
    if (file.existsSync()) {
      roboto.addFont(
        Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
  }
  await roboto.load();

  final File iconsFile = File('$fontsDir/MaterialIcons-Regular.otf');
  if (iconsFile.existsSync()) {
    final FontLoader materialIcons = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(iconsFile.readAsBytesSync()),
        ),
      );
    await materialIcons.load();
  }
}

void main() {
  testWidgets('capture end-of-day reminder screenshots', (
    WidgetTester tester,
  ) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(_loadSdkFonts);

    final String? outDir = Platform.environment['DASH_ARTIFACTS_DIR'];
    final bool shouldWriteScreenshots =
        Platform.environment['CAPTURE_SCREENSHOTS'] == 'true' &&
        outDir != null &&
        outDir.isNotEmpty &&
        Directory(outDir).existsSync();

    final FakeHabitRepository repository = FakeHabitRepository(
      initialSettings: const HabitSettings(
        lastKnownTimezone: 'America/New_York',
        notificationsPermissionPrompted: true,
      ),
      clock: () => DateTime(2026, 6, 15, 9, 0),
    );
    final FakeReminderNotificationService reminders =
        FakeReminderNotificationService(
          permissionStatus: NotificationPermissionStatus.granted,
          exactAlarmStatus: ExactAlarmPermissionStatus.granted,
          timezoneIdentifier: 'America/New_York',
        );
    final SettingsViewModel vm = SettingsViewModel(
      habitRepository: repository,
      reminderService: reminders,
      clock: () => DateTime(2026, 6, 15, 9, 0),
    );
    addTearDown(() {
      vm.dispose();
      repository.dispose();
    });

    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('End-of-day reminder'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final RenderRepaintBoundary boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      expect(byteData, isNotNull);
      if (shouldWriteScreenshots) {
        File('$outDir/settings_eod_off.png')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      }
    });

    await vm.setEndOfDayReminderTime(hour: 21, minute: 30);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('9:30 PM — Change time'));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final RenderRepaintBoundary boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      expect(byteData, isNotNull);
      if (shouldWriteScreenshots) {
        File('$outDir/settings_eod_on.png')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      }
    });
  });
}
