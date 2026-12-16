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
        await tester.tap(find.text('Create a habit'));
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

    testWidgets(
      'toggles end-of-day reminder, picks activation time, persists across '
      'restart, handles write errors, renders at 320px/200%, and hides when unsupported',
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
              permissionStatus: NotificationPermissionStatus.granted,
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

        // Off by default; time picker button is hidden until enabled.
        check(find.text('End-of-day reminder').evaluate()).isNotEmpty;
        check(
          find.textContaining('Off · Prompt yourself once a day').evaluate(),
        ).isNotEmpty;
        check(find.textContaining('Change time').evaluate()).isEmpty;

        // Toggle end-of-day reminder on -> defaults to 8:00 PM and syncs.
        final Finder switchTile = find.widgetWithText(
          SwitchListTile,
          'End-of-day reminder',
        );
        await tester.ensureVisible(switchTile);
        await tester.pumpAndSettle();
        await tester.tap(switchTile);
        await tester.pumpAndSettle();

        check(find.text('8:00 PM — Change time').evaluate()).isNotEmpty;
        check(reminders.scheduledEndOfDayTrigger).isNotNull();
        check(reminders.scheduledEndOfDayTrigger!.hour).equals(20);
        check(reminders.scheduledEndOfDayTrigger!.minute).equals(0);

        // Open time picker, switch to text input mode, set 9:30 PM, and confirm.
        await tester.ensureVisible(find.text('8:00 PM — Change time'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('8:00 PM — Change time'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Switch to text input mode'));
        await tester.pumpAndSettle();
        final Finder inputs = find.byType(TextFormField);
        await tester.enterText(inputs.at(0), '9');
        await tester.enterText(inputs.at(1), '30');
        await tester.tap(find.text('PM'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        check(find.text('9:30 PM — Change time').evaluate()).isNotEmpty;
        check(reminders.scheduledEndOfDayTrigger).isNotNull();
        check(reminders.scheduledEndOfDayTrigger!.hour).equals(21);
        check(reminders.scheduledEndOfDayTrigger!.minute).equals(30);

        // Cold restart against the same storage preserves 9:30 PM.
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: storage,
            reminderNotificationService: reminders,
            clock: _mondayClock,
            initialLocation: Routes.settings,
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('9:30 PM — Change time'));
        await tester.pumpAndSettle();
        check(find.text('9:30 PM — Change time').evaluate()).isNotEmpty;

        // Verify zero overflow at 320x568 & 200% text scaling while enabled.
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2.0),
            ),
            child: DailyHabitsApp(
              key: UniqueKey(),
              localStorageService: storage,
              reminderNotificationService: reminders,
              clock: _mondayClock,
              initialLocation: Routes.settings,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('9:30 PM — Change time'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        check(tester.takeException()).isNull;

        // Toggle back off at normal viewport and verify cancellation & persistence.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          DailyHabitsApp(
            key: UniqueKey(),
            localStorageService: storage,
            reminderNotificationService: reminders,
            clock: _mondayClock,
            initialLocation: Routes.settings,
          ),
        );
        await tester.pumpAndSettle();
        final Finder switchOff = find.widgetWithText(
          SwitchListTile,
          'End-of-day reminder',
        );
        await tester.ensureVisible(switchOff);
        await tester.pumpAndSettle();
        await tester.tap(switchOff);
        await tester.pumpAndSettle();
        check(find.textContaining('Change time').evaluate()).isEmpty;
        check(reminders.scheduledEndOfDayTrigger).isNull;

        // Unsupported reminders hides end-of-day section cleanly; write failure surfaces SnackBar.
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
        check(find.text('End-of-day reminder').evaluate()).isEmpty;

        // Write error SnackBar when toggling fails.
        final FakeHabitRepository writeFailRepo = FakeHabitRepository(
          clock: _mondayClock,
        );
        final SettingsViewModel writeFailVm = SettingsViewModel(
          habitRepository: writeFailRepo,
          reminderService: FakeReminderNotificationService(
            permissionStatus: NotificationPermissionStatus.granted,
          ),
          clock: _mondayClock,
        );
        addTearDown(() {
          writeFailVm.dispose();
          writeFailRepo.dispose();
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SettingsScreen(
              viewModel: writeFailVm,
              onOpenArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        writeFailRepo.nextErrorCode = DomainErrorCode.storageWriteFailed;
        final Finder failSwitch = find.widgetWithText(
          SwitchListTile,
          'End-of-day reminder',
        );
        await tester.ensureVisible(failSwitch);
        await tester.pumpAndSettle();
        await tester.tap(failSwitch);
        await tester.pumpAndSettle();
        check(
          find
              .text('Could not save your changes right now. Please try again.')
              .evaluate(),
        ).isNotEmpty;
      },
    );

    testWidgets(
      'preserves GoRouter stack when cancelling end-of-day time picker and '
      'exposes SemanticsAction.tap on end-of-day controls',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeHabitRepository repository = FakeHabitRepository(
          initialSettings: const HabitSettings(
            notificationsPermissionPrompted: true,
            lastKnownTimezone: 'UTC',
            endOfDayReminder: HabitReminder(hour: 20, minute: 0),
          ),
          clock: _mondayClock,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.granted,
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: FakeLocalStorageService(),
            habitRepository: repository,
            reminderNotificationService: reminders,
            clock: _mondayClock,
            initialLocation: Routes.settings,
          ),
        );
        await tester.pumpAndSettle();

        final Finder changeTimeBtn = find.text('8:00 PM — Change time');
        await tester.ensureVisible(changeTimeBtn);
        await tester.pumpAndSettle();

        final SemanticsHandle semantics = tester.ensureSemantics();
        try {
          final Finder switchFinder = find.widgetWithText(
            SwitchListTile,
            'End-of-day reminder',
          );
          check(
            tester
                .getSemantics(switchFinder)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
          check(
            tester
                .getSemantics(changeTimeBtn)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
          ).isTrue;
        } finally {
          semantics.dispose();
        }

        // Open time picker and cancel -> GoRouter stays on /settings and time stays 20:00.
        await tester.tap(changeTimeBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        check(find.byType(SettingsScreen).evaluate()).isNotEmpty;
        check(find.text('8:00 PM — Change time').evaluate()).isNotEmpty;
        check(repository.snapshot.value.settings.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 0));
      },
    );
  });
}
