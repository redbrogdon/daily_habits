import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/themes/design_tokens.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/ui/settings/widgets/archived_habits_screen.dart';
import 'package:daily_habits/ui/settings/widgets/settings_screen.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);

Habit _sampleHabit({
  String id = 'h1',
  String title = 'Morning stretch',
  HabitReminder? reminder = const HabitReminder(hour: 8, minute: 0),
  DateTime? archivedAt,
}) => Habit(
  id: id,
  title: title,
  note: '10 minutes',
  schedule: const HabitSchedule.daily(),
  reminder: reminder,
  sortOrder: 0,
  isArchived: archivedAt != null,
  createdAt: DateTime.utc(2026, 6, 1, 8, 0),
  updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
  archivedAt: archivedAt,
);

void main() {
  group('HabitSettings appearance serialization', () {
    test('decodes legacy 2-key JSON with defaults and round-trips themeMode & '
        'themePresetId', () {
      final HabitSettings legacy = HabitSettings.fromJson(
        const <String, Object?>{
          'lastKnownTimezone': 'America/New_York',
          'notificationsPermissionPrompted': true,
        },
      );
      check(legacy.lastKnownTimezone).equals('America/New_York');
      check(legacy.notificationsPermissionPrompted).isTrue;
      check(legacy.themeMode).equals(AppThemeMode.system);
      check(legacy.themePresetId).equals(kDefaultThemePresetId);

      final HabitSettings custom = legacy.copyWith(
        themeMode: AppThemeMode.dark,
        themePresetId: 'warm-terracotta',
      );
      final HabitSettings decoded = HabitSettings.fromJson(custom.toJson());
      check(decoded).equals(custom);
    });

    test('rejects invalid themeMode, invalid themePresetId, or extra keys', () {
      check(
        () => HabitSettings.fromJson(const <String, Object?>{
          'lastKnownTimezone': null,
          'notificationsPermissionPrompted': false,
          'themeMode': 'sepia',
        }),
      ).throws<FormatException>();

      check(
        () => HabitSettings.fromJson(const <String, Object?>{
          'lastKnownTimezone': null,
          'notificationsPermissionPrompted': false,
          'themePresetId': 'Warm Terracotta!',
        }),
      ).throws<FormatException>();

      check(
        () => HabitSettings.fromJson(const <String, Object?>{
          'lastKnownTimezone': null,
          'notificationsPermissionPrompted': false,
          'unexpected': 1,
        }),
      ).throws<FormatException>();
    });
  });

  group('SettingsViewModel & SettingsScreen', () {
    testWidgets(
      'theme mode and theme style selections persist and update DailyHabitsApp '
      'live; Design System Workbench lives in Settings rather than Today',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[_sampleHabit()],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repo,
            reminderNotificationService: reminders,
            clock: _mondayClock,
          ),
        );
        await tester.pumpAndSettle();

        // TodayScreen no longer exposes Design System Workbench in its AppBar.
        check(find.byTooltip('Design System Workbench').evaluate()).isEmpty;
        // Branch 2 is Settings, not Manage, and hides the + New habit FAB.
        check(find.text('Manage').evaluate()).isEmpty;
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        check(find.text('New habit').evaluate()).isEmpty;

        // Default theme mode is System and default preset is Nordic Calm.
        check(find.text('Nordic Calm').evaluate()).isNotEmpty;
        MaterialApp materialApp = tester.widget<MaterialApp>(
          find.byType(MaterialApp),
        );
        check(materialApp.themeMode).equals(ThemeMode.system);
        check(materialApp.theme?.colorScheme.primary).equals(
          AppTheme.presetById(kDefaultThemePresetId).lightScheme.primary,
        );

        // Switch theme mode to Dark -> persists and updates MaterialApp.
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        check(repo.snapshot.value.settings.themeMode).equals(AppThemeMode.dark);
        materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
        check(materialApp.themeMode).equals(ThemeMode.dark);

        // Switch theme mode to Light -> persists and updates MaterialApp.
        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        check(repo.snapshot.value.settings.themeMode)
            .equals(AppThemeMode.light);
        materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
        check(materialApp.themeMode).equals(ThemeMode.light);

        // Open Theme style picker and choose Warm Terracotta.
        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        final Finder terracottaOption = find.text('Warm Terracotta');
        await tester.scrollUntilVisible(
          terracottaOption,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(terracottaOption);
        await tester.pumpAndSettle();

        check(repo.snapshot.value.settings.themePresetId)
            .equals('warm-terracotta');
        final DesignThemePreset expectedPreset = AppTheme.presetById(
          'warm-terracotta',
        );
        materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
        check(materialApp.theme?.colorScheme.primary)
            .equals(expectedPreset.lightScheme.primary);
        check(materialApp.darkTheme?.colorScheme.primary)
            .equals(expectedPreset.darkScheme.primary);

        // Developer section contains Design System Workbench and opens it.
        final Finder workbenchTile = find.text('Design System Workbench');
        await tester.scrollUntilVisible(
          workbenchTile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(workbenchTile);
        await tester.pumpAndSettle();
        check(find.text('Nordic Calm').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'reminder controls request notification & exact-alarm permissions, '
      'reconcile reminders, and render unsupported status cleanly',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[_sampleHabit()],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.notDetermined,
              permissionAfterRequest: NotificationPermissionStatus.granted,
              exactAlarmStatus: ExactAlarmPermissionStatus.denied,
              exactAlarmAfterRequest: ExactAlarmPermissionStatus.granted,
              timezoneIdentifier: 'Europe/Berlin',
            );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Not enabled').evaluate()).isNotEmpty;
        check(find.text('Flexible fallback').evaluate()).isNotEmpty;
        check(find.text('Europe/Berlin').evaluate()).isNotEmpty;

        final Finder enableBtn = find.text('Enable notifications');
        await tester.scrollUntilVisible(
          enableBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(enableBtn);
        await tester.pumpAndSettle();
        check(reminders.permissionRequestCount).equals(1);
        check(reminders.reconcileCallCount).equals(1);
        check(repo.snapshot.value.settings.notificationsPermissionPrompted)
            .isTrue;
        check(find.text('Allowed').evaluate()).isNotEmpty;

        final Finder exactAlarmBtn = find.text('Allow exact alarms');
        await tester.scrollUntilVisible(
          exactAlarmBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(exactAlarmBtn);
        await tester.pumpAndSettle();
        check(reminders.exactAlarmRequestCount).equals(1);
        check(reminders.reconcileCallCount).equals(2);
        check(find.text('Exact').evaluate()).isNotEmpty;

        final Finder resyncBtn = find.text('Re-sync reminders');
        await tester.scrollUntilVisible(
          resyncBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(resyncBtn);
        await tester.pumpAndSettle();
        check(reminders.reconcileCallCount).equals(3);
        check(find.text('Synced 1 reminder trigger').evaluate()).isNotEmpty;

        // Unsupported reminder platforms render Unsupported card with no CTAs.
        final FakeReminderNotificationService unsupportedReminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.unsupported,
            );
        final SettingsViewModel unsupportedVm = SettingsViewModel(
          habitRepository: repo,
          reminderService: unsupportedReminders,
          clock: _mondayClock,
        );
        addTearDown(unsupportedVm.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(
              viewModel: unsupportedVm,
              onOpenArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Unsupported').evaluate()).isNotEmpty;
        check(find.text('Enable notifications').evaluate()).isEmpty;
        check(find.text('Re-sync reminders').evaluate()).isEmpty;
      },
    );

    testWidgets(
      'navigates to Archived Habits from Settings and from Today empty state, '
      'and restores archived habit back to Today',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h_arch',
              title: 'Evening journal',
              archivedAt: DateTime.utc(2026, 6, 10, 20, 0),
            ),
          ],
          clock: _mondayClock,
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repo,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            themeMode: ThemeMode.light,
            initialLocation: Routes.home,
          ),
        );
        await tester.pumpAndSettle();

        // Today all-archived empty state guides user to Settings/Archived.
        check(find.text('View archived habits').evaluate()).isNotEmpty;
        await tester.tap(find.text('View archived habits'));
        await tester.pumpAndSettle();

        check(find.byType(ArchivedHabitsScreen).evaluate()).isNotEmpty;
        check(find.text('Evening journal').evaluate()).isNotEmpty;

        // Restore -> returns habit to active catalog and Today shows it on back.
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        check(find.text('No archived habits').evaluate()).isNotEmpty;

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        check(find.text('Evening journal').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'persists themeMode and themePresetId across cold app restart via '
      'LocalHabitRepository and safely dismisses Theme style sheet under '
      'go_router',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(500, 1600);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeLocalStorageService storage = FakeLocalStorageService();
        final LocalHabitRepository repo1 = LocalHabitRepository(
          storage: storage,
          clock: _mondayClock,
        );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo1,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            initialLocation: Routes.settings,
          ),
        );
        await tester.pumpAndSettle();

        // Dismiss Theme style modal via Close, scrim tap, and downward drag
        // without popping the underlying Settings route.
        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        check(find.text('Morning Paper').evaluate()).isNotEmpty;
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        check(find.text('Morning Paper').evaluate()).isEmpty;
        check(find.byType(SettingsScreen).evaluate()).isNotEmpty;

        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(250, 20));
        await tester.pumpAndSettle();
        check(find.text('Morning Paper').evaluate()).isEmpty;
        check(find.byType(SettingsScreen).evaluate()).isNotEmpty;

        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        await tester.fling(
          find.text('Theme style').last,
          const Offset(0, 400),
          1000,
        );
        await tester.pumpAndSettle();
        check(find.text('Morning Paper').evaluate()).isEmpty;
        check(find.byType(SettingsScreen).evaluate()).isNotEmpty;

        // Select Dark mode + Botanical Studio preset, then cold-restart app.
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        final Finder botanicalOption = find.text('Botanical Studio');
        await tester.scrollUntilVisible(
          botanicalOption,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(botanicalOption);
        await tester.pumpAndSettle();

        repo1.dispose();

        final LocalHabitRepository repo2 = LocalHabitRepository(
          storage: storage,
          clock: _mondayClock,
        );
        addTearDown(repo2.dispose);

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo2,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            initialLocation: Routes.settings,
          ),
        );
        await tester.pumpAndSettle();

        final MaterialApp restartedApp = tester.widget<MaterialApp>(
          find.byType(MaterialApp),
        );
        final DesignThemePreset expected = AppTheme.presetById(
          'botanical-studio',
        );
        check(restartedApp.themeMode).equals(ThemeMode.dark);
        check(restartedApp.darkTheme?.colorScheme.primary)
            .equals(expected.darkScheme.primary);
        check(find.text('Botanical Studio').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'handles loading, corrupted recovery, write-failure snackbars, and '
      'SemanticsAction.tap on SettingsScreen and ArchivedHabitsScreen',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1. Loading skeleton state on SettingsScreen.
        final FakeHabitRepository loadingRepo = FakeHabitRepository(
          initialHealth: const StorageHealthLoading(),
          clock: _mondayClock,
        );
        final SettingsViewModel loadingVm = SettingsViewModel(
          habitRepository: loadingRepo,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          loadingVm.dispose();
          loadingRepo.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(
              viewModel: loadingVm,
              onOpenArchivedHabits: () {},
            ),
          ),
        );
        await tester.pump();
        check(
          find.bySemanticsLabel('Loading settings section').evaluate().length,
        ).equals(3);

        // 2. Corrupted storage recovery on SettingsScreen.
        final FakeHabitRepository corruptRepo = FakeHabitRepository(
          initialHealth: const StorageHealthCorrupted(
            corruptedKeys: <String>['dh_v1_settings'],
          ),
          clock: _mondayClock,
        );
        final SettingsViewModel corruptVm = SettingsViewModel(
          habitRepository: corruptRepo,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          corruptVm.dispose();
          corruptRepo.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(
              viewModel: corruptVm,
              onOpenArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        check(find.text("Couldn't read saved habits").evaluate()).isNotEmpty;
        await tester.tap(find.text('Reset local data'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset local data').last);
        await tester.pumpAndSettle();
        check(find.text('Appearance').evaluate()).isNotEmpty;

        // 3. Ready state: write failures surface SnackBar, and tiles preserve
        // SemanticsAction.tap + >= 48dp height.
        final FakeHabitRepository readyRepo = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h_arch',
              title: 'Morning pages',
              archivedAt: DateTime.utc(2026, 6, 12, 8, 0),
            ),
          ],
          clock: _mondayClock,
        );
        final SettingsViewModel readyVm = SettingsViewModel(
          habitRepository: readyRepo,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          readyVm.dispose();
          readyRepo.dispose();
        });

        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: SettingsScreen(
                viewModel: readyVm,
                onOpenArchivedHabits: () {},
                onOpenDesignSystem: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          final Finder themeStyleTile = find.bySemanticsLabel(
            RegExp(r'^Theme style, currently'),
          );
          check(themeStyleTile.evaluate()).isNotEmpty;
          check(
            tester
                .getSemantics(themeStyleTile)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
          check(tester.getSize(themeStyleTile).height).isGreaterOrEqual(48.0);

          await tester.scrollUntilVisible(
            find.text('Archived habits'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          final Finder archivedTile = find.bySemanticsLabel(
            RegExp(r'^Archived habits, 1 archived habit'),
          );
          check(archivedTile.evaluate()).isNotEmpty;
          check(
            tester
                .getSemantics(archivedTile)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
          check(tester.getSize(archivedTile).height).isGreaterOrEqual(48.0);

          await tester.scrollUntilVisible(
            find.text('Design System Workbench'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          final Finder devTile = find.bySemanticsLabel(
            RegExp(r'^Design System Workbench\.'),
          );
          check(devTile.evaluate()).isNotEmpty;
          check(
            tester
                .getSemantics(devTile)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

          // Inject STORAGE_WRITE_FAILED on setThemeMode -> displays error SnackBar.
          await tester.scrollUntilVisible(
            find.text('Dark'),
            -200,
            scrollable: find.byType(Scrollable).first,
          );
          readyRepo.nextErrorCode = DomainErrorCode.storageWriteFailed;
          await tester.tap(find.text('Dark'));
          await tester.pumpAndSettle();
          check(
            find
                .text(
                  'Could not save your changes right now. Please try again.',
                )
                .evaluate(),
          ).isNotEmpty;

          // ArchivedHabitsScreen: search no-match Clear search, SemanticsAction.tap,
          // and delete-confirm Cancel keeps habit intact.
          String? openedDetailId;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: ArchivedHabitsScreen(
                viewModel: readyVm,
                onBack: () {},
                onOpenHabitDetail: (String id) => openedDetailId = id,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final Finder cardFinder = find.bySemanticsLabel(
            RegExp(r'^View archived habit Morning pages'),
          );
          check(cardFinder.evaluate()).isNotEmpty;
          check(
            tester
                .getSemantics(cardFinder)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

          await tester.tap(cardFinder);
          await tester.pumpAndSettle();
          check(openedDetailId).equals('h_arch');

          await tester.enterText(find.byType(TextField), 'Nonexistent');
          await tester.pumpAndSettle();
          check(find.text('No matching archived habits').evaluate()).isNotEmpty;
          await tester.tap(find.text('Clear search'));
          await tester.pumpAndSettle();
          check(find.text('Morning pages').evaluate()).isNotEmpty;

          // Cancel delete confirmation -> habit remains archived.
          await tester.tap(find.text('Delete'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          check(readyRepo.snapshot.value.habitById('h_arch')).isNotNull;

          // Restore write failure surfaces SnackBar without losing archived item.
          readyRepo.nextErrorCode = DomainErrorCode.storageWriteFailed;
          await tester.tap(find.text('Restore'));
          await tester.pumpAndSettle();
          check(
            find
                .text(
                  'Could not save your changes right now. Please try again.',
                )
                .evaluate(),
          ).isNotEmpty;
          check(readyRepo.snapshot.value.habitById('h_arch')!.isArchived)
              .isTrue;
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'routes legacy /manage path to Page not found fallback with Back to '
      'Today action',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            initialLocation: '/manage',
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Page not found').evaluate()).isNotEmpty;
        await tester.tap(find.text('Back to Today'));
        await tester.pumpAndSettle();
        check(find.text('Start your daily rhythm').evaluate()).isNotEmpty;
      },
    );

    test('SettingsViewModel handles denied permission, resync warnings, and '
        'disposal during in-flight async calls cleanly', () async {
      final FakeHabitRepository repo = FakeHabitRepository(
        initialHabits: <Habit>[_sampleHabit()],
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.notDetermined,
            permissionAfterRequest: NotificationPermissionStatus.denied,
            shouldFailSchedule: true,
          );
      final SettingsViewModel vm = SettingsViewModel(
        habitRepository: repo,
        reminderService: reminders,
        clock: _mondayClock,
      );

      final NotificationPermissionStatus denied = await vm
          .requestNotificationPermission();
      check(denied).equals(NotificationPermissionStatus.denied);
      check(reminders.reconcileCallCount).equals(0);

      final Result<NotificationSyncOutcome> warnResult = await vm
          .resyncReminders();
      check(warnResult).isA<Error<NotificationSyncOutcome>>();

      // Disposal while async calls are in flight must not throw.
      final Future<void> envFuture = vm.refreshEnvironmentStatus();
      final Future<Result<HabitStoreSnapshot>> retryFuture = vm.retryLoad();
      vm.dispose();
      await Future.wait<Object?>(<Future<Object?>>[envFuture, retryFuture]);
      repo.dispose();
    });

    testWidgets(
      'surfaces denied permission & exact-alarm fallback messages and '
      'refreshes timezone on AppLifecycleState.resumed',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[_sampleHabit()],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.notDetermined,
              permissionAfterRequest: NotificationPermissionStatus.denied,
              exactAlarmStatus: ExactAlarmPermissionStatus.denied,
              exactAlarmAfterRequest: ExactAlarmPermissionStatus.denied,
              timezoneIdentifier: 'America/Chicago',
            );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
          ),
        );
        await tester.pumpAndSettle();

        final Finder enableBtn = find.text('Enable notifications');
        await tester.scrollUntilVisible(
          enableBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(enableBtn);
        await tester.pumpAndSettle();
        check(
          find
              .text(
                'Notifications are blocked. Enable them in system settings.',
              )
              .evaluate(),
        ).isNotEmpty;

        final Finder exactBtn = find.text('Allow exact alarms');
        await tester.scrollUntilVisible(
          exactBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(exactBtn);
        await tester.pumpAndSettle();
        check(
          find
              .text(
                'Using flexible fallback timing until exact alarms are allowed.',
              )
              .evaluate(),
        ).isNotEmpty;

        // Resuming the app from system settings refreshes timezone/status live.
        reminders.timezoneIdentifier = 'Asia/Tokyo';
        reminders.permissionStatus = NotificationPermissionStatus.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        check(find.text('Asia/Tokyo').evaluate()).isNotEmpty;
        check(find.text('Allowed').evaluate()).isNotEmpty;
      },
    );

    testWidgets(
      'ArchivedHabitsScreen handles 320x568 + 200% text scale with zero '
      'overflow, StorageReadFailedView retry, and cancels reminder on delete',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1. StorageReadFailedView on ArchivedHabitsScreen + Retry recovery.
        final FakeHabitRepository readFailedRepo = FakeHabitRepository(
          initialLoadError: AppException.fromCode(
            DomainErrorCode.storageReadFailed,
          ),
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        final SettingsViewModel readFailedVm = SettingsViewModel(
          habitRepository: readFailedRepo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          readFailedVm.dispose();
          readFailedRepo.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ArchivedHabitsScreen(
                viewModel: readFailedVm,
                onBack: () {},
                onOpenHabitDetail: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        check(tester.takeException()).isNull;
        final Finder retryBtn = find.text('Retry');
        check(retryBtn.evaluate()).isNotEmpty;
        await tester.ensureVisible(retryBtn);
        await tester.pumpAndSettle();
        await tester.tap(retryBtn);
        await tester.pumpAndSettle();
        check(readFailedRepo.loadCallCount).equals(1);
        check(find.text('No archived habits').evaluate()).isNotEmpty;
        check(tester.takeException()).isNull;

        // 2. Populated ArchivedHabitsScreen at 320x568 + 200% text scale and
        // permanent delete cancelling pending OS reminder slots.
        final Habit archivedWithReminder = _sampleHabit(
          id: 'h_del',
          title: 'Evening meditation practice with a longer title',
          archivedAt: DateTime.utc(2026, 6, 12, 20, 0),
        );
        final int cancelledBeforeDelete = reminders.cancelledIds.length;

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[archivedWithReminder],
          clock: _mondayClock,
        );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repo,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ArchivedHabitsScreen(
                viewModel: vm,
                onBack: () {},
                onOpenHabitDetail: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        check(tester.takeException()).isNull;

        final Finder deleteBtn = find.text('Delete');
        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();

        // 3. On a 390x844 viewport, permanent delete confirms and cancels
        // pending OS reminder slots.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ArchivedHabitsScreen(
              viewModel: vm,
              onBack: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();

        check(repo.snapshot.value.habitById('h_del')).isNull;
        check(reminders.cancelledIds.length)
            .isGreaterThan(cancelledBeforeDelete);
        check(
          find
              .text("Deleted 'Evening meditation practice with a longer title'")
              .evaluate(),
        ).isNotEmpty;
        check(tester.takeException()).isNull;
      },
    );

    testWidgets(
      'ArchivedHabitsScreen delete confirmation dialog renders without '
      'overflow at 320x568 + 200% text scale',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h_arch_overflow',
              title: 'Evening meditation',
              archivedAt: DateTime.utc(2026, 6, 12, 20, 0),
            ),
          ],
          clock: _mondayClock,
        );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repo,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ArchivedHabitsScreen(
                viewModel: vm,
                onBack: () {},
                onOpenHabitDetail: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder deleteBtn = find.text('Delete');
        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        // Reproduces RenderFlex overflow in showAppConfirmDialog
        // (lib/ui/core/ui/app_feedback_states.dart:384) where AlertDialog
        // lacks scrollable: true under 320x568 + 200% text scaling.
        check(tester.takeException()).isNull;
        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();
        check(repo.snapshot.value.habitById('h_arch_overflow')).isNull;
      },
    );

    testWidgets(
      'Theme style picker sheet handles 320x568 + 200% text scale cleanly '
      'and surfaces STORAGE_WRITE_FAILED when preset save fails',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repo = FakeHabitRepository(
          initialHabits: <Habit>[_sampleHabit()],
          clock: _mondayClock,
        );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repo,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repo.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        check(tester.takeException()).isNull;

        final Finder themeStyleTile = find.text('Theme style');
        await tester.scrollUntilVisible(
          themeStyleTile,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(themeStyleTile);
        await tester.pumpAndSettle();
        await tester.tap(themeStyleTile);
        await tester.pumpAndSettle();
        check(tester.takeException()).isNull;

        final Finder terracottaOption = find.text('Warm Terracotta');
        await tester.scrollUntilVisible(
          terracottaOption,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(terracottaOption);
        await tester.pumpAndSettle();
        check(tester.takeException()).isNull;

        // Inject write failure before choosing a new preset -> SnackBar shown,
        // active preset remains Nordic Calm.
        repo.nextErrorCode = DomainErrorCode.storageWriteFailed;
        await tester.tap(terracottaOption);
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isNotEmpty;
        check(repo.snapshot.value.settings.themePresetId)
            .equals(kDefaultThemePresetId);
      },
    );

    test('restoreHabit reschedules reminders with accurate isResolvedToday and '
        'LocalHabitRepository rejects invalid themePresetId', () async {
      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final Habit pendingArchived = _sampleHabit(
        id: 'h_pending',
        title: 'Pending reminder habit',
        archivedAt: DateTime.utc(2026, 6, 12, 8, 0),
      );
      final Habit completedArchived = _sampleHabit(
        id: 'h_done',
        title: 'Completed reminder habit',
        archivedAt: DateTime.utc(2026, 6, 12, 9, 0),
      );

      final FakeHabitRepository repo = FakeHabitRepository(
        initialHabits: <Habit>[pendingArchived, completedArchived],
        initialCompletions: <LocalDate, Set<String>>{
          today: <String>{'h_done'},
        },
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService();
      final SettingsViewModel vm = SettingsViewModel(
        habitRepository: repo,
        reminderService: reminders,
        clock: _mondayClock,
      );

      final Result<Habit> pendingResult = await vm.restoreHabit('h_pending');
      check(pendingResult).isA<Ok<Habit>>();
      final Result<Habit> doneResult = await vm.restoreHabit('h_done');
      check(doneResult).isA<Ok<Habit>>();

      check(reminders.syncCalls.length).equals(2);
      check(reminders.syncCalls[0].habitId).equals('h_pending');
      check(reminders.syncCalls[0].isResolvedToday).isFalse;
      check(reminders.syncCalls[1].habitId).equals('h_done');
      check(reminders.syncCalls[1].isResolvedToday).isTrue;

      vm.dispose();
      repo.dispose();

      // LocalHabitRepository.updateSettings rejects invalid themePresetId.
      final FakeLocalStorageService storage = FakeLocalStorageService();
      final LocalHabitRepository localRepo = LocalHabitRepository(
        storage: storage,
        clock: _mondayClock,
      );
      check(await localRepo.load()).isA<Ok<HabitStoreSnapshot>>();

      final Result<HabitSettings> invalidResult = await localRepo
          .updateSettings(
            localRepo.snapshot.value.settings.copyWith(
              themePresetId: 'Invalid Preset!',
            ),
          );
      check(invalidResult).isA<Error<HabitSettings>>();
      check(
        ((invalidResult as Error<HabitSettings>).error as AppException).code,
      ).equals(DomainErrorCode.storageWriteFailed);
      localRepo.dispose();
    });
  });
}
