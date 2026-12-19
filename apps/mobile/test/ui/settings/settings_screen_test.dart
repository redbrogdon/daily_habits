import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/core/themes/design_tokens.dart';
import 'package:daily_habits/ui/core/themes/theme_presets.dart';
import 'package:daily_habits/ui/core/ui/app_feedback_states.dart';
import 'package:daily_habits/ui/settings/view_models/settings_view_model.dart';
import 'package:daily_habits/ui/settings/widgets/archived_habits_screen.dart';
import 'package:daily_habits/ui/settings/widgets/settings_screen.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DateTime _mondayClock() => DateTime(2026, 6, 15, 9, 0);

Habit _sampleHabit({
  required String id,
  required String title,
  DateTime? archivedAt,
}) => Habit(
  id: id,
  title: title,
  note: '',
  schedule: const HabitSchedule.daily(),
  reminder: const HabitReminder(hour: 8, minute: 0),
  sortOrder: 0,
  isArchived: archivedAt != null,
  createdAt: DateTime.utc(2026, 6, 1, 8, 0),
  updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
  archivedAt: archivedAt,
);

void main() {
  group('SettingsScreen & ArchivedHabitsScreen Flows', () {
    testWidgets(
      'switches theme mode & theme style live, persists across restart, and '
      'restricts compact FAB to Today tab',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.notDetermined,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            reminderNotificationService: reminders,
            clock: _mondayClock,
          ),
        );
        await tester.pumpAndSettle();

        // Create a habit so compact FAB is eligible on Today.
        await tester.tap(find.byTooltip('New habit'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).first,
          'Morning stretch',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Save habit'));
        await tester.tap(find.text('Save habit'));
        await tester.pumpAndSettle();

        // Compact FAB visible on Today, hidden on History & Settings.
        check(find.byType(FloatingActionButton).evaluate()).isNotEmpty;

        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        check(find.byType(FloatingActionButton).evaluate()).isEmpty;

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        check(find.byType(FloatingActionButton).evaluate()).isEmpty;

        // Default theme mode is System and preset is Nordic Calm.
        MaterialApp app = tester.widget<MaterialApp>(find.byType(MaterialApp));
        check(app.themeMode).equals(ThemeMode.system);
        check(find.text('Nordic Calm').evaluate()).isNotEmpty;

        // Switch Theme mode -> Dark.
        await tester.tap(find.widgetWithText(ChoiceChip, 'Dark'));
        await tester.pumpAndSettle();
        app = tester.widget<MaterialApp>(find.byType(MaterialApp));
        check(app.themeMode).equals(ThemeMode.dark);

        // Open Theme style modal sheet and pick Midnight Obsidian.
        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Midnight Obsidian'));
        await tester.pumpAndSettle();
        check(find.text('Midnight Obsidian').evaluate()).isNotEmpty;
        await tester.tap(find.text('Midnight Obsidian'));
        await tester.pumpAndSettle();

        final DesignThemePreset obsidianPreset = kDailyHabitsThemePresets
            .firstWhere((DesignThemePreset p) => p.id == 'midnight-obsidian');
        app = tester.widget<MaterialApp>(find.byType(MaterialApp));
        check(app.darkTheme!.colorScheme.primary)
            .equals(obsidianPreset.darkScheme.primary);
        check(find.text('Midnight Obsidian').evaluate()).isNotEmpty;

        // Cold restart against the same storage restores Dark + Midnight Obsidian.
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: storage,
            reminderNotificationService: reminders,
            clock: _mondayClock,
          ),
        );
        await tester.pumpAndSettle();

        app = tester.widget<MaterialApp>(find.byType(MaterialApp));
        check(app.themeMode).equals(ThemeMode.dark);
        check(app.darkTheme!.colorScheme.primary)
            .equals(obsidianPreset.darkScheme.primary);
      },
    );

    testWidgets(
      'requests notification & Android exact alarm permissions and updates '
      'status badges',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[_sampleHabit(id: 'h1', title: 'Morning walk')],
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
          habitRepository: repository,
          reminderService: reminders,
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
          ),
        );
        await tester.pumpAndSettle();

        check(find.text('Not enabled').evaluate()).isNotEmpty;
        check(find.text('Flexible timing').evaluate()).isNotEmpty;
        check(find.text('Europe/Berlin').evaluate()).isNotEmpty;

        await tester.tap(find.text('Allow notifications'));
        await tester.pumpAndSettle();
        check(find.text('Allowed').evaluate()).isNotEmpty;
        check(
          find.text('Notifications enabled for habit reminders.').evaluate(),
        ).isNotEmpty;

        // Dismiss SnackBar so it does not obscure controls near the bottom.
        ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
            .hideCurrentSnackBar();
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Allow exact alarms'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Allow exact alarms'));
        await tester.pumpAndSettle();
        check(find.text('Exact').evaluate()).isNotEmpty;
        check(find.text('Exact reminder timing enabled.').evaluate())
            .isNotEmpty;
      },
    );

    testWidgets(
      'navigates to ArchivedHabitsScreen from Today empty state and from '
      'Settings, supporting detail, restore, and delete',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h_arch',
              title: 'Evening reading',
              archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
            ),
          ],
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminders,
            clock: _mondayClock,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        // Today all-archived empty state references Settings and opens Archived Habits.
        check(find.textContaining('restore one from Settings.').evaluate())
            .isNotEmpty;
        check(find.text('Create a habit').evaluate()).isEmpty;
        await tester.tap(find.text('View archived habits'));
        await tester.pumpAndSettle();
        check(find.text('Archived habits').evaluate()).isNotEmpty;
        check(find.text('Evening reading').evaluate()).isNotEmpty;

        // Back returns to Today.
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        check(find.text('No active habits').evaluate()).isNotEmpty;

        // Open Settings -> Archived habits card -> inspect detail -> back -> Restore.
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Archived habits'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archived habits'));
        await tester.pumpAndSettle();
        check(find.text('Evening reading').evaluate()).isNotEmpty;

        await tester.tap(find.text('Evening reading'));
        await tester.pumpAndSettle();
        check(find.textContaining('This habit is archived').evaluate())
            .isNotEmpty;
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        check(find.text('No archived habits').evaluate()).isNotEmpty;
        check(repository.snapshot.value.activeHabits.length).equals(1);
      },
    );

    testWidgets(
      'surfaces storage corrupted recovery view on SettingsScreen and '
      'ArchivedHabitsScreen',
      (WidgetTester tester) async {
        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _mondayClock,
          initialSettings: const HabitSettings(
            notificationsPermissionPrompted: false,
            lastKnownTimezone: 'UTC',
          ),
        );
        repository.simulateCorrupted(
          corruptedKeys: const <String>['dh_v1_habits'],
        );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
          ),
        );
        await tester.pumpAndSettle();
        check(find.text("Couldn't read saved habits").evaluate()).isNotEmpty;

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
        check(find.text("Couldn't read saved habits").evaluate()).isNotEmpty;
      },
    );

    testWidgets('renders loading skeletons, unsupported reminders, and denied '
        'permission retry states on SettingsScreen', (
      WidgetTester tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final FakeHabitRepository loadingRepo = FakeHabitRepository(
        clock: _mondayClock,
      )..simulateLoading();
      final FakeReminderNotificationService unsupportedReminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.unsupported,
          );
      final SettingsViewModel loadingVm = SettingsViewModel(
        habitRepository: loadingRepo,
        reminderService: unsupportedReminders,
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
      await tester.pumpAndSettle();
      check(find.byType(AppSkeletonCard).evaluate().length).equals(3);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ArchivedHabitsScreen(
            viewModel: loadingVm,
            onBack: () {},
            onOpenHabitDetail: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      check(find.byType(AppSkeletonCard).evaluate().length).equals(3);

      // Ready state with unsupported reminders omits exact alarms and shows
      // platform guidance.
      await loadingRepo.load();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SettingsScreen(
            viewModel: loadingVm,
            onOpenArchivedHabits: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      check(find.text('Local reminders unavailable').evaluate()).isNotEmpty;
      check(find.text('Exact reminder timing').evaluate()).isEmpty;

      // Denied permission state shows Blocked badge & Check again CTA.
      final FakeHabitRepository deniedRepo = FakeHabitRepository(
        clock: _mondayClock,
      );
      final FakeReminderNotificationService deniedReminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.denied,
            permissionAfterRequest: NotificationPermissionStatus.denied,
            exactAlarmStatus: ExactAlarmPermissionStatus.notApplicable,
          );
      final SettingsViewModel deniedVm = SettingsViewModel(
        habitRepository: deniedRepo,
        reminderService: deniedReminders,
        clock: _mondayClock,
      );
      addTearDown(() {
        deniedVm.dispose();
        deniedRepo.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SettingsScreen(
            viewModel: deniedVm,
            onOpenArchivedHabits: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      check(find.text('Blocked').evaluate()).isNotEmpty;
      check(find.text('Exact reminder timing').evaluate()).isEmpty;

      await tester.tap(find.text('Check again'));
      await tester.pumpAndSettle();
      check(
        find
            .textContaining('Notifications are blocked in system settings')
            .evaluate(),
      ).isNotEmpty;
    });

    testWidgets(
      'preserves GoRouter stack on Theme style modal scrim/drag dismissal, '
      'renders cleanly at 320px/200% text, and surfaces write errors',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          clock: _mondayClock,
        );
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: DailyHabitsApp(
              localStorageService: FakeLocalStorageService(),
              habitRepository: repository,
              reminderNotificationService: FakeReminderNotificationService(),
              clock: _mondayClock,
              initialLocation: Routes.settings,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Theme style sheet at 320x568 with 200% text scaling -> zero overflow.
        await tester.ensureVisible(find.text('Theme style'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        check(find.text('Morning Paper').evaluate()).isNotEmpty;
        check(tester.takeException()).isNull;

        // Close sheet cleanly via Close button -> stays on SettingsScreen.
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        check(find.byType(SettingsScreen).evaluate()).isNotEmpty;
        check(find.text('Morning Paper').evaluate()).isEmpty;
        check(repository.snapshot.value.settings.themePresetId)
            .equals(kDefaultThemePresetId);

        // At 390x1600, verify scrim tap and downward drag dismiss without
        // popping GoRouter's /settings route.
        tester.view.physicalSize = const Size(390, 1600);
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            initialLocation: Routes.settings,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        check(find.text('Morning Paper').evaluate()).isNotEmpty;

        // Dismiss via scrim tap -> stays on SettingsScreen with Nordic Calm intact.
        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
        check(find.byType(SettingsScreen).evaluate()).isNotEmpty;
        check(find.text('Morning Paper').evaluate()).isEmpty;
        check(repository.snapshot.value.settings.themePresetId)
            .equals(kDefaultThemePresetId);

        // Open again and dismiss via downward drag/fling -> stays on SettingsScreen.
        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        await tester.fling(
          find.text('Theme style').last,
          const Offset(0, 400),
          1000,
        );
        await tester.pumpAndSettle();
        check(find.byType(SettingsScreen).evaluate()).isNotEmpty;
        check(find.text('Morning Paper').evaluate()).isEmpty;
        check(repository.snapshot.value.settings.themePresetId)
            .equals(kDefaultThemePresetId);

        // Simulated STORAGE_WRITE_FAILED on themeMode surfaces SnackBar error.
        repository.nextErrorCode = DomainErrorCode.storageWriteFailed;
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Light'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Light'));
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isNotEmpty;
        check(repository.snapshot.value.settings.themeMode)
            .equals(AppThemeMode.system);
      },
    );

    testWidgets(
      'preserves SemanticsAction.tap on Settings and ArchivedHabits cards, '
      'supports delete cancel, and handles legacy /manage & /settings/archived '
      'deep links',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h_arch',
              title: 'Evening journal',
              archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
            ),
          ],
          clock: _mondayClock,
        );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          repository.dispose();
        });

        // 1. SemanticsAction.tap check on SettingsScreen & ArchivedHabitsScreen.
        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
            ),
          );
          await tester.pumpAndSettle();

          final Finder themeStyleCard = find.bySemanticsLabel(
            RegExp(r'^Theme style:'),
          );
          check(themeStyleCard.evaluate()).isNotEmpty;
          check(
            tester
                .getSemantics(themeStyleCard)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

          final Finder eodSwitch = find.widgetWithText(
            SwitchListTile,
            'End-of-day reminder',
          );
          await tester.scrollUntilVisible(
            eodSwitch,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          check(
            tester
                .getSemantics(eodSwitch)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

          await tester.tap(eodSwitch);
          await tester.pumpAndSettle();

          final Finder changeTimeBtn = find.text('8:00 PM — Change time');
          await tester.ensureVisible(changeTimeBtn);
          await tester.pumpAndSettle();
          check(
            tester
                .getSemantics(changeTimeBtn)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

          final Finder archivedCard = find.bySemanticsLabel(
            RegExp(r'^Archived habits, 1 archived habit$'),
          );
          await tester.scrollUntilVisible(
            archivedCard,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          check(
            tester
                .getSemantics(archivedCard)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;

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

          final Finder archivedItem = find.bySemanticsLabel(
            RegExp(r'^View archived habit Evening journal'),
          );
          check(archivedItem.evaluate()).isNotEmpty;
          check(
            tester
                .getSemantics(archivedItem)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
        } finally {
          semantics.dispose();
        }

        // 2. Delete confirmation Cancel preserves archived habit, Confirm removes it.
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        check(find.text('Delete habit permanently?').evaluate()).isNotEmpty;
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.habitById('h_arch')).isNotNull;

        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();
        check(repository.snapshot.value.habitById('h_arch')).isNull;
        check(find.text("Deleted 'Evening journal'").evaluate()).isNotEmpty;

        // 3. Direct deep-link to /settings/archived Back button falls back to /settings.
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            initialLocation: Routes.archivedHabits,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Archived habits').evaluate()).isNotEmpty;
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        check(find.text('Appearance').evaluate()).isNotEmpty;

        // 4. Legacy /manage route is removed and falls back cleanly via unknown route page.
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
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

    testWidgets(
      'surfaces StorageReadFailedView on ArchivedHabitsScreen and SnackBar '
      'errors on restore/delete/preset write failures',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeLocalStorageService failingStorage = FakeLocalStorageService(
          shouldFailReads: true,
          clock: _mondayClock,
        );
        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: failingStorage,
            reminderNotificationService: FakeReminderNotificationService(),
            clock: _mondayClock,
            initialLocation: Routes.archivedHabits,
          ),
        );
        await tester.pumpAndSettle();
        check(find.text("Couldn't load your habits").evaluate()).isNotEmpty;

        failingStorage.shouldFailReads = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        check(find.text('No archived habits').evaluate()).isNotEmpty;

        // Verify restore/delete STORAGE_WRITE_FAILED snackbars on ArchivedHabitsScreen.
        final FakeHabitRepository writeFailRepo = FakeHabitRepository(
          initialHabits: <Habit>[
            _sampleHabit(
              id: 'h_arch_err',
              title: 'Stretching',
              archivedAt: DateTime.utc(2026, 6, 10, 8, 0),
            ),
          ],
          clock: _mondayClock,
        );
        final SettingsViewModel vm = SettingsViewModel(
          habitRepository: writeFailRepo,
          reminderService: FakeReminderNotificationService(),
          clock: _mondayClock,
        );
        addTearDown(() {
          vm.dispose();
          writeFailRepo.dispose();
        });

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

        writeFailRepo.nextErrorCode = DomainErrorCode.storageWriteFailed;
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isNotEmpty;
        check(writeFailRepo.snapshot.value.archivedHabits.length).equals(1);

        ScaffoldMessenger.of(tester.element(find.byType(ArchivedHabitsScreen)))
            .hideCurrentSnackBar();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        writeFailRepo.nextErrorCode = DomainErrorCode.storageWriteFailed;
        await tester.tap(find.text('Delete permanently'));
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isNotEmpty;
        check(writeFailRepo.snapshot.value.archivedHabits.length).equals(1);

        // Verify themePresetId STORAGE_WRITE_FAILED snackbar on SettingsScreen.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(viewModel: vm, onOpenArchivedHabits: () {}),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Theme style'));
        await tester.pumpAndSettle();
        writeFailRepo.nextErrorCode = DomainErrorCode.storageWriteFailed;
        await tester.tap(find.text('Morning Paper'));
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isNotEmpty;
        check(vm.themePresetId).equals(kDefaultThemePresetId);
      },
    );

    testWidgets('toggles end-of-day reminder, changes time via showTimePicker, '
        'persists across restart, and cancels when turned off', (
      WidgetTester tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: _mondayClock,
      );
      final FakeReminderNotificationService reminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.notDetermined,
            permissionAfterRequest: NotificationPermissionStatus.granted,
          );

      await tester.pumpWidget(
        DailyHabitsApp(
          localStorageService: storage,
          reminderNotificationService: reminders,
          clock: _mondayClock,
          initialLocation: Routes.settings,
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to the End-of-day reminder card.
      await tester.scrollUntilVisible(
        find.text('End-of-day reminder'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      check(find.text('End-of-day reminder').evaluate()).isNotEmpty;
      check(find.text('Off').evaluate()).isNotEmpty;
      check(
        find
            .text("One daily reminder to finish recording today's habits.")
            .evaluate(),
      ).isNotEmpty;
      check(find.textContaining('Change time').evaluate()).isEmpty;

      // Toggle ON -> defaults to 8:00 PM (20:00), requests permission, and
      // schedules reminder.
      final Finder eodSwitch = find.widgetWithText(
        SwitchListTile,
        'End-of-day reminder',
      );
      await tester.ensureVisible(eodSwitch);
      await tester.tap(eodSwitch);
      await tester.pumpAndSettle();

      check(find.text('8:00 PM').evaluate()).isNotEmpty;
      final Finder changeTimeBtn = find.text('8:00 PM — Change time');
      check(changeTimeBtn.evaluate()).isNotEmpty;
      check(reminders.endOfDayReminder)
          .equals(const HabitReminder(hour: 20, minute: 0));
      check(reminders.syncEndOfDayCalls.last)
          .equals(const HabitReminder(hour: 20, minute: 0));

      // Open showTimePicker, switch to text input mode, enter 9:30 PM, and confirm.
      await tester.ensureVisible(changeTimeBtn);
      await tester.pumpAndSettle();
      await tester.tap(changeTimeBtn);
      await tester.pumpAndSettle();

      final Finder textModeToggle = find.byTooltip('Switch to text input mode');
      check(textModeToggle.evaluate()).isNotEmpty;
      await tester.tap(textModeToggle);
      await tester.pumpAndSettle();

      final Finder timeFields = find.byType(TextFormField);
      check(timeFields.evaluate().length).equals(2);
      await tester.enterText(timeFields.at(0), '9');
      await tester.enterText(timeFields.at(1), '30');
      await tester.pumpAndSettle();

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      check(find.text('9:30 PM').evaluate()).isNotEmpty;
      check(find.text('9:30 PM — Change time').evaluate()).isNotEmpty;
      check(reminders.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 30));
      check(reminders.syncEndOfDayCalls.last)
          .equals(const HabitReminder(hour: 21, minute: 30));

      // Opening showTimePicker and cancelling preserves 9:30 PM and /settings.
      await tester.ensureVisible(find.text('9:30 PM — Change time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('9:30 PM — Change time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      check(find.byType(SettingsScreen).evaluate()).isNotEmpty;
      check(find.text('9:30 PM — Change time').evaluate()).isNotEmpty;
      check(reminders.endOfDayReminder)
          .equals(const HabitReminder(hour: 21, minute: 30));

      // Cold restart against the same storage restores 9:30 PM.
      final FakeReminderNotificationService restartedReminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
          );
      await tester.pumpWidget(
        DailyHabitsApp(
          key: UniqueKey(),
          localStorageService: storage,
          reminderNotificationService: restartedReminders,
          clock: _mondayClock,
          initialLocation: Routes.settings,
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('End-of-day reminder'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      check(find.text('9:30 PM').evaluate()).isNotEmpty;
      check(find.text('9:30 PM — Change time').evaluate()).isNotEmpty;

      // Toggle OFF -> shows 'Off', hides Change time button, and cancels OS reminder.
      final Finder restartedSwitch = find.widgetWithText(
        SwitchListTile,
        'End-of-day reminder',
      );
      await tester.ensureVisible(restartedSwitch);
      await tester.tap(restartedSwitch);
      await tester.pumpAndSettle();

      check(find.text('Off').evaluate()).isNotEmpty;
      check(find.textContaining('Change time').evaluate()).isEmpty;
      check(restartedReminders.endOfDayReminder).isNull;
      check(restartedReminders.syncEndOfDayCalls.last).isNull;
    });

    testWidgets('shows denied notification helper text when end-of-day reminder is enabled, '
        'hides card when unsupported, renders cleanly at 320px/200%, and surfaces '
        'write failures', (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. Denied permission helper text when enabled.
      final FakeHabitRepository deniedRepo = FakeHabitRepository(
        initialSettings: const HabitSettings(
          notificationsPermissionPrompted: true,
          endOfDayReminder: HabitReminder(hour: 20, minute: 0),
        ),
        clock: _mondayClock,
      );
      final FakeReminderNotificationService deniedReminders =
          FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.denied,
          );
      final SettingsViewModel deniedVm = SettingsViewModel(
        habitRepository: deniedRepo,
        reminderService: deniedReminders,
        clock: _mondayClock,
      );
      addTearDown(() {
        deniedVm.dispose();
        deniedRepo.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SettingsScreen(
            viewModel: deniedVm,
            onOpenArchivedHabits: () {},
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

      check(
        find
            .textContaining(
              'Allow notifications above to receive your end-of-day reminder',
            )
            .evaluate(),
      ).isNotEmpty;

      // 2. Write failure surfaces SnackBar and leaves toggle enabled.
      deniedRepo.nextErrorCode = DomainErrorCode.storageWriteFailed;
      final Finder deniedSwitch = find.widgetWithText(
        SwitchListTile,
        'End-of-day reminder',
      );
      await tester.ensureVisible(deniedSwitch);
      await tester.tap(deniedSwitch);
      await tester.pumpAndSettle();
      check(
        find
            .text('Could not save your changes right now. Please try again.')
            .evaluate(),
      ).isNotEmpty;
      check(deniedVm.endOfDayReminderEnabled).isTrue;

      // 3. 320x568 with 200% text scale renders enabled card with zero overflow.
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(
              viewModel: deniedVm,
              onOpenArchivedHabits: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('8:00 PM — Change time'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      check(tester.takeException()).isNull;

      // 4. Unsupported reminders hides _EndOfDayReminderCard.
      tester.view.physicalSize = const Size(390, 844);
      final FakeHabitRepository unsupportedRepo = FakeHabitRepository(
        clock: _mondayClock,
      );
      final SettingsViewModel unsupportedVm = SettingsViewModel(
        habitRepository: unsupportedRepo,
        reminderService: FakeReminderNotificationService(
          permissionStatus: NotificationPermissionStatus.unsupported,
        ),
        clock: _mondayClock,
      );
      addTearDown(() {
        unsupportedVm.dispose();
        unsupportedRepo.dispose();
      });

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
      check(find.text('Local reminders unavailable').evaluate()).isNotEmpty;
      check(find.text('End-of-day reminder').evaluate()).isEmpty;
    });
  });
}
