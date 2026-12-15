import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/flutter_local_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_streak_summary.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/ui/core/themes/app_theme.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_detail_view_model.dart';
import 'package:daily_habits/ui/history/view_models/history_view_model.dart';
import 'package:daily_habits/ui/history/widgets/history_screen.dart';
import 'package:daily_habits/ui/shared/habit_calendar_widgets.dart';
import 'package:daily_habits/ui/shared/habit_skip_toggle.dart';
import 'package:daily_habits/ui/today/view_models/today_view_model.dart';
import 'package:daily_habits/ui/today/widgets/today_screen.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/screen_matrix_harness.dart';

/// Fixed Monday `2026-06-15 09:00` (ISO weekday 1).
DateTime _fixedMonday() => DateTime(2026, 6, 15, 9, 0);

const LocalDate _monday = LocalDate(year: 2026, month: 6, day: 15);

Habit _habit({
  required String id,
  required String title,
  HabitSchedule schedule = const HabitSchedule.daily(),
  HabitReminder? reminder,
  int sortOrder = 0,
}) => Habit(
  id: id,
  title: title,
  note: '',
  schedule: schedule,
  reminder: reminder,
  sortOrder: sortOrder,
  isArchived: false,
  createdAt: DateTime.utc(2026, 6, 1, 8, 0),
  updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
  archivedAt: null,
);

void main() {
  group('Habit Skip Today — QA Adversarial Regressions', () {
    testWidgets(
      'TodayScreen skipped card preserves sortOrder, turns 7th mini dot '
      'missed, announces skipped semantics, and passes full pumpScreenMatrix '
      'plus 320px at 1.5x boundary',
      (WidgetTester tester) async {
        final Habit h1 = _habit(
          id: 'h1',
          title: 'Take morning vitamin D',
          reminder: const HabitReminder(hour: 8, minute: 0),
          sortOrder: 0,
        );
        final Habit h2 = _habit(id: 'h2', title: 'Evening walk', sortOrder: 1);
        final Habit h3 = _habit(
          id: 'h3',
          title: 'Tuesday swim',
          schedule: HabitSchedule.specificWeekdays(const <int>[2]),
          sortOrder: 2,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1, h2, h3],
          initialCompletions: <LocalDate, Set<String>>{
            const LocalDate(year: 2026, month: 6, day: 14): <String>{'h1'},
          },
          initialSkippedDate: _monday,
          initialSkippedHabitIds: const <String>{'h1'},
          clock: _fixedMonday,
        );
        final TodayViewModel viewModel = TodayViewModel(
          habitRepository: repository,
          reminderService: FakeReminderNotificationService(),
          clock: _fixedMonday,
        );
        addTearDown(() {
          viewModel.dispose();
          repository.dispose();
        });

        await pumpScreenMatrix(
          tester,
          (ThemeMode themeMode) => MaterialApp(
            themeMode: themeMode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: TodayScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
          ),
          verifyVariant: (WidgetTester tester, ScreenViewportVariant _) async {
            check(find.text('Take morning vitamin D').evaluate()).isNotEmpty;
            check(find.text('Skipped').evaluate()).isEmpty;
            final List<HabitSkipToggle> skipToggles = tester
                .widgetList<HabitSkipToggle>(find.byType(HabitSkipToggle))
                .toList();
            check(skipToggles).isNotEmpty;
            check(skipToggles.first.isSkipped).isTrue;

            // 7th mini dot for skipped h1 is HabitDayState.missed.
            final HabitMiniSevenDayDots firstDots = tester
                .widgetList<HabitMiniSevenDayDots>(
                  find.byType(HabitMiniSevenDayDots),
                )
                .first;
            check(firstDots.days.last.state).equals(HabitDayState.missed);

            // Skipped card semantics announces ', skipped' and omits streak.
            final Finder cardSemantics = find.bySemanticsLabel(
              RegExp(r'^View details for Take morning vitamin D, skipped,'),
            );
            check(cardSemantics.evaluate()).isNotEmpty;

            // When both cards are in view, skipped card stays in exact
            // sortOrder (h1 above h2).
            if (find.text('Evening walk').evaluate().isNotEmpty) {
              final double h1Top = tester
                  .getTopLeft(find.text('Take morning vitamin D'))
                  .dy;
              final double h2Top = tester
                  .getTopLeft(find.text('Evening walk'))
                  .dy;
              check(h1Top).isLessThan(h2Top);
            }
          },
        );

        // Probe exact single-row boundary just below 22px (320px at 1.5x ->
        // scaledFont == 21.0 < 22) to confirm zero RenderFlex overflow.
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            builder: (BuildContext context, Widget? child) {
              return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              );
            },
            home: TodayScreen(
              viewModel: viewModel,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
              onViewArchivedHabits: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        check(tester.takeException()).isNull;
        check(find.text('Skipped').evaluate()).isEmpty;
        check(
          tester
              .widgetList<HabitSkipToggle>(find.byType(HabitSkipToggle))
              .first
              .isSkipped,
        ).isTrue;
      },
    );

    testWidgets(
      'History aggregate calendar renders partial (not missed) when all '
      'scheduled habits are skipped today but a bonus habit is completed, '
      'and History/Detail Undo degrades cleanly across local midnight',
      (WidgetTester tester) async {
        DateTime now = DateTime(2026, 6, 15, 23, 59);
        final Habit h1 = _habit(id: 'h1', title: 'Morning walk', sortOrder: 0);
        final Habit h2 = _habit(id: 'h2', title: 'Take meds', sortOrder: 1);
        final Habit bonusTue = _habit(
          id: 'h3',
          title: 'Tuesday gym',
          schedule: HabitSchedule.specificWeekdays(const <int>[2]),
          sortOrder: 2,
        );
        final FakeHabitRepository repository = FakeHabitRepository(
          initialHabits: <Habit>[h1, h2, bonusTue],
          initialCompletions: <LocalDate, Set<String>>{
            _monday: <String>{'h3'},
          },
          initialSkippedDate: _monday,
          initialSkippedHabitIds: const <String>{'h1', 'h2'},
          clock: () => now,
        );
        final FakeReminderNotificationService reminders =
            FakeReminderNotificationService();
        final HistoryViewModel historyVm = HistoryViewModel(
          habitRepository: repository,
          reminderService: reminders,
          clock: () => now,
        );
        final HabitDetailViewModel detailVm = HabitDetailViewModel(
          habitId: 'h1',
          habitRepository: repository,
          reminderService: reminders,
          clock: () => now,
        );
        addTearDown(() {
          historyVm.dispose();
          detailVm.dispose();
          repository.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: HistoryScreen(
              viewModel: historyVm,
              onCreateHabit: () {},
              onOpenHabitDetail: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All 2 scheduled habits skipped, 1 unscheduled bonus done -> partial
        // ('today, 0 of 2 completed', NOT ', missed').
        check(
          find
              .bySemanticsLabel(
                'Monday, June 15, today, 0 of 2 completed, selected',
              )
              .evaluate(),
        ).isNotEmpty;
        check(
          find
              .bySemanticsLabel(
                'Monday, June 15, today, 0 of 2 completed, missed, selected',
              )
              .evaluate(),
        ).isEmpty;
        check(find.textContaining('Skipped').evaluate()).isEmpty;

        // Mark h1 done on Monday 23:59, advance clock past midnight, then Undo
        // via HistoryViewModel and HabitDetailViewModel -> degrades cleanly to
        // pending without throwing VALIDATION_SKIP_DATE_NOT_TODAY.
        await historyVm.toggleHabitOnSelectedDate('h1');
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.completed);

        now = DateTime(2026, 6, 16, 0, 1);
        final Result<HabitTodayStatus> historyUndo = await historyVm
            .restoreHabitStatusOnDate(
              habitId: 'h1',
              date: _monday,
              previousStatus: HabitTodayStatus.skipped,
            );
        check(historyUndo)
            .isA<Ok<HabitTodayStatus>>()
            .has('value', (Ok<HabitTodayStatus> r) => r.value)
            .equals(HabitTodayStatus.pending);
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.pending);

        // Repeat midnight-safe Undo verification on HabitDetailViewModel.
        await detailVm.toggleDate(_monday);
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.completed);
        final Result<HabitTodayStatus> detailUndo = await detailVm
            .restoreDateStatus(
              date: _monday,
              previousStatus: HabitTodayStatus.skipped,
            );
        check(detailUndo)
            .isA<Ok<HabitTodayStatus>>()
            .has('value', (Ok<HabitTodayStatus> r) => r.value)
            .equals(HabitTodayStatus.pending);
        check(repository.snapshot.value.statusOn('h1', _monday))
            .equals(HabitTodayStatus.pending);
      },
    );

    test('LocalHabitRepository handles backward clock skew, same-day archive + '
        'unarchive reset, scheduled-preserving updateHabit, orphan skip IDs, '
        'and stale-date / >200-ID dh_v1_skips corruption fail-closed', () async {
      // 2026-06-15 is Monday (ISO weekday 1); 2026-06-16 is Tuesday.
      DateTime currentClock = DateTime(2026, 6, 16, 9, 0);
      const LocalDate mon = LocalDate(year: 2026, month: 6, day: 15);
      const LocalDate tue = LocalDate(year: 2026, month: 6, day: 16);

      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => currentClock,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => currentClock,
      );
      addTearDown(repo.dispose);
      check(await repo.load()).isA<Ok<HabitStoreSnapshot>>();

      final Habit daily = (await repo.createHabit(
        const HabitDraft(title: 'Hydrate'),
      ) as Ok<Habit>).value;
      final Habit monTue = (await repo.createHabit(
        HabitDraft(
          title: 'Stretch',
          schedule: HabitSchedule.specificWeekdays(const <int>[1, 2]),
        ),
      ) as Ok<Habit>).value;

      // Skip on Tuesday, then simulate backward clock skew back to Monday.
      check(
        await repo.setHabitDayStatus(
          habitId: daily.id,
          date: tue,
          status: HabitTodayStatus.skipped,
        ),
      ).isA<Ok<HabitTodayStatus>>();
      final String rawTuesdaySkip = storage.rawEntries[kSkipsStorageKey]!;

      currentClock = DateTime(2026, 6, 15, 22, 0);
      final LocalHabitRepository skewedRepo = LocalHabitRepository(
        storage: storage,
        clock: () => currentClock,
      );
      addTearDown(skewedRepo.dispose);
      check(await skewedRepo.load()).isA<Ok<HabitStoreSnapshot>>();
      // Zero-write auto-expiry on backward clock skew (skippedDate > today).
      check(skewedRepo.snapshot.value.skippedHabitIdsOn(mon)).isEmpty;
      check(skewedRepo.snapshot.value.isSkippedOn(daily.id, mon)).isFalse;
      check(storage.rawEntries[kSkipsStorageKey]).equals(rawTuesdaySkip);

      // Next skip on Monday replaces future-dated entry cleanly.
      check(
        await skewedRepo.setHabitDayStatus(
          habitId: monTue.id,
          date: mon,
          status: HabitTodayStatus.skipped,
        ),
      ).isA<Ok<HabitTodayStatus>>();
      check(skewedRepo.snapshot.value.skippedDate).equals(mon);
      check(skewedRepo.snapshot.value.skippedHabitIdsOn(mon))
          .deepEquals(<String>{monTue.id});

      // Editing schedule while keeping today (Monday) scheduled preserves skip.
      check(
        await skewedRepo.updateHabit(
          habitId: monTue.id,
          draft: HabitDraft(
            title: 'Stretch updated',
            schedule: HabitSchedule.specificWeekdays(const <int>[1, 3]),
          ),
        ),
      ).isA<Ok<Habit>>();
      check(skewedRepo.snapshot.value.isSkippedOn(monTue.id, mon)).isTrue;

      // Archiving then restoring same day leaves habit pending (skip scrubbed).
      check(await skewedRepo.archiveHabit(monTue.id)).isA<Ok<Habit>>();
      check(await skewedRepo.unarchiveHabit(monTue.id)).isA<Ok<Habit>>();
      check(skewedRepo.snapshot.value.statusOn(monTue.id, mon))
          .equals(HabitTodayStatus.pending);

      // Orphan habit ID in dh_v1_skips loads StorageHealthReady safely.
      final String isoNow = currentClock.toUtc().toIso8601String();
      final FakeLocalStorageService orphanStorage = FakeLocalStorageService(
        clock: () => currentClock,
        initialRaw: <String, String>{
          ...storage.rawEntries,
          kSkipsStorageKey: jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>['hab_orphan_deleted_1'],
            },
          }),
        },
      );
      final LocalHabitRepository orphanRepo = LocalHabitRepository(
        storage: orphanStorage,
        clock: () => currentClock,
      );
      addTearDown(orphanRepo.dispose);
      check(await orphanRepo.load()).isA<Ok<HabitStoreSnapshot>>();
      check(orphanRepo.snapshot.value.health).isA<StorageHealthReady>();

      // Stale-date corrupted dh_v1_skips & >200 IDs MUST fail closed.
      for (final Map<String, Object?> badPayload in <Map<String, Object?>>[
        <String, Object?>{
          'date': '2026-06-10',
          'habitIds': <String>['hab_dup', 'hab_dup'],
        },
        <String, Object?>{
          'date': '2026-06-15',
          'habitIds': <String>[for (int i = 0; i < 201; i++) 'hab_overflow_$i'],
        },
      ]) {
        final FakeLocalStorageService corruptStorage = FakeLocalStorageService(
          clock: () => currentClock,
          initialRaw: <String, String>{
            ...storage.rawEntries,
            kSkipsStorageKey: jsonEncode(<String, Object?>{
              'schemaVersion': 1,
              'updatedAtIso': isoNow,
              'payload': badPayload,
            }),
          },
        );
        final LocalHabitRepository corruptCheck = LocalHabitRepository(
          storage: corruptStorage,
          clock: () => currentClock,
        );
        addTearDown(corruptCheck.dispose);
        check(await corruptCheck.load()).isA<Error<HabitStoreSnapshot>>();
        check(corruptCheck.snapshot.value.health)
            .isA<StorageHealthCorrupted>()
            .has('corruptedKeys', (StorageHealthCorrupted s) => s.corruptedKeys)
            .deepEquals(const <String>[kSkipsStorageKey]);

        // Background skip action fails closed (Ok(false)) on corrupted skips.
        final Result<bool> bgSkip = await applyHabitNotificationAction(
          payload: daily.id,
          actionId: kNotificationActionSkipToday,
          responseType: NotificationResponseType.selectedNotificationAction,
          repository: corruptCheck,
          clock: () => currentClock,
        );
        check(bgSkip)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;
      }
    });

    testWidgets(
      'DailyHabitsApp foreground Skip reloads out-of-band background skips '
      'before mutating and safely ignores unscheduled or archived habits',
      (WidgetTester tester) async {
        final DateTime now = _fixedMonday();
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => now,
        );
        final LocalHabitRepository seedRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        late final Habit habitA;
        late final Habit habitB;
        late final Habit unscheduledTue;
        late final Habit archived;
        try {
          await seedRepo.load();
          habitA = (await seedRepo.createHabit(
            const HabitDraft(title: 'Daily A'),
          ) as Ok<Habit>).value;
          habitB = (await seedRepo.createHabit(
            const HabitDraft(title: 'Daily B'),
          ) as Ok<Habit>).value;
          unscheduledTue = (await seedRepo.createHabit(
            HabitDraft(
              title: 'Tuesday only',
              schedule: HabitSchedule.specificWeekdays(const <int>[2]),
            ),
          ) as Ok<Habit>).value;
          archived = (await seedRepo.createHabit(
            const HabitDraft(title: 'Archived C'),
          ) as Ok<Habit>).value;
          await seedRepo.archiveHabit(archived.id);
        } finally {
          seedRepo.dispose();
        }

        final LocalHabitRepository fgRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        addTearDown(fgRepo.dispose);
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: fgRepo,
            reminderNotificationService: reminderService,
            clock: () => now,
          ),
        );
        await tester.pumpAndSettle();

        // Out-of-band background isolate skips habitB WITHOUT signaling port.
        final LocalHabitRepository bgRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        try {
          await bgRepo.load();
          await bgRepo.setHabitDayStatus(
            habitId: habitB.id,
            date: _monday,
            status: HabitTodayStatus.skipped,
          );
        } finally {
          bgRepo.dispose();
        }

        // Foreground Skip on habitA reloads first so habitB is NOT clobbered!
        reminderService.simulateNotificationAction(
          habitId: habitA.id,
          actionId: kNotificationActionSkipToday,
        );
        await tester.pumpAndSettle();
        check(fgRepo.snapshot.value.skippedHabitIdsOn(_monday))
            .deepEquals(<String>{habitA.id, habitB.id});

        // Foreground Skip on unscheduled & archived habits safely no-ops.
        reminderService.simulateNotificationAction(
          habitId: unscheduledTue.id,
          actionId: kNotificationActionSkipToday,
        );
        reminderService.simulateNotificationAction(
          habitId: archived.id,
          actionId: kNotificationActionSkipToday,
        );
        await tester.pumpAndSettle();
        check(fgRepo.snapshot.value.skippedHabitIdsOn(_monday))
            .deepEquals(<String>{habitA.id, habitB.id});
      },
    );
  });
}
