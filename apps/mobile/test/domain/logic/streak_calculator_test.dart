import 'package:checks/checks.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/logic/habit_validator.dart';
import 'package:daily_habits/domain/logic/streak_calculator.dart';
import 'package:daily_habits/domain/models/daily_progress_summary.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_streak_summary.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

Habit _makeHabit({
  String id = 'hab_1',
  String title = 'Morning walk',
  HabitSchedule schedule = const HabitSchedule.daily(),
  bool isArchived = false,
  DateTime? createdAt,
}) {
  final DateTime created = createdAt ?? DateTime(2026, 11, 1, 9, 0).toUtc();
  return Habit(
    id: id,
    title: title,
    note: '',
    schedule: schedule,
    reminder: null,
    sortOrder: 0,
    isArchived: isArchived,
    createdAt: created,
    updatedAt: created,
    archivedAt: isArchived ? created : null,
  );
}

void main() {
  group('StreakCalculator', () {
    test('preserves active streak during today-pending grace and resets after '
        'midnight rollover of a missed scheduled day', () {
      final Habit daily = _makeHabit();
      const LocalDate dec3 = LocalDate(year: 2026, month: 12, day: 3);
      const LocalDate dec4 = LocalDate(year: 2026, month: 12, day: 4);
      final Set<LocalDate> completions = <LocalDate>{
        const LocalDate(year: 2026, month: 12, day: 1),
        const LocalDate(year: 2026, month: 12, day: 2),
      };

      // On Dec 3 before checking off, Dec 1 + Dec 2 stay active (streak = 2).
      final HabitStreakSummary pendingToday = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: completions,
        today: dec3,
      );
      check(pendingToday.currentStreak).equals(2);
      check(pendingToday.bestStreak).equals(2);
      check(pendingToday.last7Days.last.state).equals(HabitDayState.pending);

      // Checking off Dec 3 extends the active streak to 3.
      final HabitStreakSummary doneToday = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: <LocalDate>{...completions, dec3},
        today: dec3,
      );
      check(doneToday.currentStreak).equals(3);
      check(doneToday.bestStreak).equals(3);

      // Rolling past midnight to Dec 4 when Dec 3 was missed resets current to 0.
      final HabitStreakSummary rolledOver = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: completions,
        today: dec4,
      );
      check(rolledOver.currentStreak).equals(0);
      check(rolledOver.bestStreak).equals(2);
    });

    test(
      'skips unscheduled weekdays for Mon/Wed/Fri schedules and supports bonus '
      'completions on rest days',
      () {
        final Habit mwf = _makeHabit(
          schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
        );
        // 2026-11-30 = Mon, 12-01 = Tue, 12-02 = Wed, 12-03 = Thu, 12-04 = Fri.
        const LocalDate mon = LocalDate(year: 2026, month: 11, day: 30);
        const LocalDate tue = LocalDate(year: 2026, month: 12, day: 1);
        const LocalDate wed = LocalDate(year: 2026, month: 12, day: 2);
        const LocalDate thu = LocalDate(year: 2026, month: 12, day: 3);
        const LocalDate fri = LocalDate(year: 2026, month: 12, day: 4);

        final Set<LocalDate> monWed = <LocalDate>{mon, wed};

        // Thursday (unscheduled) keeps streak = 2.
        check(
          StreakCalculator.computeCurrentStreak(
            habit: mwf,
            completedDates: monWed,
            today: thu,
          ),
        ).equals(2);

        // Friday morning (scheduled, pending) keeps streak = 2.
        check(
          StreakCalculator.computeCurrentStreak(
            habit: mwf,
            completedDates: monWed,
            today: fri,
          ),
        ).equals(2);

        // Completing Friday advances streak to 3.
        check(
          StreakCalculator.computeCurrentStreak(
            habit: mwf,
            completedDates: <LocalDate>{...monWed, fri},
            today: fri,
          ),
        ).equals(3);

        // Bonus completion on Tuesday adds cleanly to both current & best.
        final HabitStreakSummary withBonus = StreakCalculator.summarizeHabit(
          habit: mwf,
          completedDates: <LocalDate>{mon, tue, wed},
          today: thu,
        );
        check(withBonus.currentStreak).equals(3);
        check(withBonus.bestStreak).equals(3);
      },
    );

    test('classifies beforeCreated, missed, notScheduled, future, and ignores '
        'backward clock-skew completions (> today)', () {
      final Habit habit = _makeHabit(
        schedule: HabitSchedule.specificWeekdays(const <int>[1, 3, 5]),
        createdAt: DateTime(2026, 12, 2, 10, 0).toUtc(), // Created Wed Dec 2
      );
      const LocalDate dec1Tue = LocalDate(year: 2026, month: 12, day: 1);
      const LocalDate dec2Wed = LocalDate(year: 2026, month: 12, day: 2);
      const LocalDate dec3Thu = LocalDate(year: 2026, month: 12, day: 3);
      const LocalDate dec4Fri = LocalDate(year: 2026, month: 12, day: 4);
      const LocalDate dec5Sat = LocalDate(year: 2026, month: 12, day: 5);

      final Set<LocalDate> skewed = <LocalDate>{dec5Sat};

      check(
        StreakCalculator.classifyDay(
          habit: habit,
          date: dec1Tue,
          completedDates: skewed,
          today: dec4Fri,
        ),
      ).equals(HabitDayState.beforeCreated);

      check(
        StreakCalculator.classifyDay(
          habit: habit,
          date: dec2Wed,
          completedDates: skewed,
          today: dec4Fri,
        ),
      ).equals(HabitDayState.missed);

      check(
        StreakCalculator.classifyDay(
          habit: habit,
          date: dec3Thu,
          completedDates: skewed,
          today: dec4Fri,
        ),
      ).equals(HabitDayState.notScheduled);

      check(
        StreakCalculator.classifyDay(
          habit: habit,
          date: dec5Sat,
          completedDates: skewed,
          today: dec4Fri,
        ),
      ).equals(HabitDayState.future);

      final HabitStreakSummary summary = StreakCalculator.summarizeHabit(
        habit: habit,
        completedDates: skewed,
        today: dec4Fri,
      );
      check(summary.totalCompletions).equals(0);
      check(summary.currentStreak).equals(0);
      check(summary.bestStreak).equals(0);
    });

    test('computes DailyProgressSummary with bonus completions, rest days, and '
        'archived exclusion', () {
      // 2026-12-03 is Thursday (ISO weekday 4).
      const LocalDate thu = LocalDate(year: 2026, month: 12, day: 3);
      final Habit dailyA = _makeHabit(id: 'a');
      final Habit thuB = _makeHabit(
        id: 'b',
        schedule: HabitSchedule.specificWeekdays(const <int>[4]),
      );
      final Habit monOnly = _makeHabit(
        id: 'c',
        schedule: HabitSchedule.specificWeekdays(const <int>[1]),
      );
      final Habit archived = _makeHabit(id: 'd', isArchived: true);

      final DailyProgressSummary summary = StreakCalculator.summarizeDay(
        habits: <Habit>[dailyA, thuB, monOnly, archived],
        completedHabitIds: const <String>{'a', 'c', 'd'},
        date: thu,
      );

      check(summary.scheduledCount).equals(2);
      check(summary.completedScheduledCount).equals(1);
      check(summary.bonusCompletedCount).equals(1);
      check(summary.totalCompletedCount).equals(2);
      check(summary.completionPercent).equals(50);
      check(summary.isRestDay).isFalse;

      final DailyProgressSummary restSummary = StreakCalculator.summarizeDay(
        habits: <Habit>[monOnly],
        completedHabitIds: const <String>{'c'},
        date: thu,
      );
      check(restSummary.isRestDay).isTrue;
      check(restSummary.bonusCompletedCount).equals(1);
      check(restSummary.completionPercent).equals(0);
    });

    test('maintains bestStreak >= currentStreak across historical runs and '
        'prioritizes completed over beforeCreated for backfilled dates', () {
      final Habit daily = _makeHabit(
        createdAt: DateTime(2026, 12, 1, 9, 0).toUtc(),
      );
      const LocalDate nov29 = LocalDate(year: 2026, month: 11, day: 29);
      const LocalDate nov30 = LocalDate(year: 2026, month: 11, day: 30);
      const LocalDate dec1 = LocalDate(year: 2026, month: 12, day: 1);
      const LocalDate dec2 = LocalDate(year: 2026, month: 12, day: 2);
      // Gap on Dec 3; fresh 2-day run on Dec 4 + Dec 5.
      const LocalDate dec4 = LocalDate(year: 2026, month: 12, day: 4);
      const LocalDate dec5 = LocalDate(year: 2026, month: 12, day: 5);

      final Set<LocalDate> completions = <LocalDate>{
        nov29,
        nov30,
        dec1,
        dec2,
        dec4,
        dec5,
      };

      // Backfilled completion before createdLocalDate (Dec 1) is completed.
      check(
        StreakCalculator.classifyDay(
          habit: daily,
          date: nov29,
          completedDates: completions,
          today: dec5,
        ),
      ).equals(HabitDayState.completed);

      final HabitStreakSummary summary = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: completions,
        today: dec5,
      );
      check(summary.currentStreak).equals(2);
      check(summary.bestStreak).equals(4);
      check(summary.bestStreak).isGreaterOrEqual(summary.currentStreak);
      check(summary.totalCompletions).equals(6);
    });

    test(
      'computes window completion rates and monthly completion counts safely',
      () {
        final Habit daily = _makeHabit(
          id: 'daily',
          createdAt: DateTime(2026, 12, 1, 9, 0).toUtc(),
        );
        final Habit monOnly = _makeHabit(
          id: 'mon',
          schedule: HabitSchedule.specificWeekdays(const <int>[1]),
          createdAt: DateTime(2026, 12, 2, 9, 0).toUtc(),
        );
        // 2026-12-03 is Thursday.
        const LocalDate dec1 = LocalDate(year: 2026, month: 12, day: 1);
        const LocalDate dec2 = LocalDate(year: 2026, month: 12, day: 2);
        const LocalDate dec3 = LocalDate(year: 2026, month: 12, day: 3);
        const LocalDate dec4Future = LocalDate(year: 2026, month: 12, day: 4);
        const LocalDate nov30 = LocalDate(year: 2026, month: 11, day: 30);

        final Map<LocalDate, Set<String>> map = <LocalDate, Set<String>>{
          nov30: const <String>{'daily'},
          dec1: const <String>{'daily'},
          dec3: const <String>{'daily', 'orphan_id'},
          dec4Future: const <String>{'daily'},
        };

        // Empty list or 0 scheduled occurrences returns null.
        check(
          StreakCalculator.computeWindowCompletionRate(
            habits: const <Habit>[],
            completionsByDate: map,
            today: dec3,
            days: 7,
          ),
        ).isNull;
        check(
          StreakCalculator.computeWindowCompletionRate(
            habits: <Habit>[monOnly],
            completionsByDate: map,
            today: dec3,
            days: 7,
          ),
        ).isNull;

        // Daily habit existed Dec 1..Dec 3 (3 days) + backfilled Nov 30 (1 day)
        // = 4 scheduled occurrences in 7-day window, 3 completed (Nov 30, Dec 1, Dec 3).
        check(
          StreakCalculator.computeWindowCompletionRate(
            habits: <Habit>[daily],
            completionsByDate: map,
            today: dec3,
            days: 7,
          ),
        ).equals(75);

        // Dec completions for `daily` exclude Nov 30, future Dec 4, and orphan_id.
        check(
          StreakCalculator.countCompletionsInMonth(
            habits: <Habit>[daily],
            completionsByDate: map,
            year: 2026,
            month: 12,
            today: dec3,
          ),
        ).equals(2);

        // Unscheduled days in a month before dec2 are skipped for monOnly.
        check(
          StreakCalculator.countCompletionsInMonth(
            habits: <Habit>[monOnly],
            completionsByDate: <LocalDate, Set<String>>{
              dec2: const <String>{'mon'},
            },
            year: 2026,
            month: 12,
            today: dec3,
          ),
        ).equals(1);
      },
    );

    test('treats isSkippedToday immediately as missed in classifyDay, drops '
        'currentStreak to 0 while preserving bestStreak, and leaves '
        'DailyProgressSummary unchanged', () {
      // 2026-12-03 is Thursday (ISO weekday 4).
      const LocalDate dec1 = LocalDate(year: 2026, month: 12, day: 1);
      const LocalDate dec2 = LocalDate(year: 2026, month: 12, day: 2);
      const LocalDate dec3 = LocalDate(year: 2026, month: 12, day: 3);
      const LocalDate dec4 = LocalDate(year: 2026, month: 12, day: 4);
      final Habit daily = _makeHabit(id: 'daily');
      final Habit monOnly = _makeHabit(
        id: 'mon',
        schedule: HabitSchedule.specificWeekdays(const <int>[1]),
      );
      final Set<LocalDate> priorRun = <LocalDate>{dec1, dec2};

      // classifyDay: scheduled today + isSkippedToday + not completed -> missed.
      check(
        StreakCalculator.classifyDay(
          habit: daily,
          date: dec3,
          completedDates: priorRun,
          today: dec3,
          isSkippedToday: true,
        ),
      ).equals(HabitDayState.missed);

      // Completed takes precedence over isSkippedToday.
      check(
        StreakCalculator.classifyDay(
          habit: daily,
          date: dec3,
          completedDates: <LocalDate>{...priorRun, dec3},
          today: dec3,
          isSkippedToday: true,
        ),
      ).equals(HabitDayState.completed);

      // Past, future, and unscheduled dates ignore isSkippedToday.
      check(
        StreakCalculator.classifyDay(
          habit: daily,
          date: dec2,
          completedDates: priorRun,
          today: dec3,
          isSkippedToday: true,
        ),
      ).equals(HabitDayState.completed);
      check(
        StreakCalculator.classifyDay(
          habit: daily,
          date: dec4,
          completedDates: priorRun,
          today: dec3,
          isSkippedToday: true,
        ),
      ).equals(HabitDayState.future);
      check(
        StreakCalculator.classifyDay(
          habit: monOnly,
          date: dec3,
          completedDates: const <LocalDate>{},
          today: dec3,
          isSkippedToday: true,
        ),
      ).equals(HabitDayState.notScheduled);

      // computeCurrentStreak & summarizeHabit: drops to 0 immediately,
      // preserves bestStreak, and updates last7Days.last to missed.
      final HabitStreakSummary skipped = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: priorRun,
        today: dec3,
        isSkippedToday: true,
      );
      check(skipped.currentStreak).equals(0);
      check(skipped.bestStreak).equals(2);
      check(skipped.totalCompletions).equals(2);
      check(skipped.last7Days.last.date).equals(dec3);
      check(skipped.last7Days.last.state).equals(HabitDayState.missed);

      // Un-skipping restores prior streak immediately.
      final HabitStreakSummary restored = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: priorRun,
        today: dec3,
        isSkippedToday: false,
      );
      check(restored.currentStreak).equals(2);
      check(restored.bestStreak).equals(2);
      check(restored.last7Days.last.state).equals(HabitDayState.pending);

      // Completing today advances streak to 3 even if stale flag were true.
      final HabitStreakSummary completed = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: <LocalDate>{...priorRun, dec3},
        today: dec3,
        isSkippedToday: true,
      );
      check(completed.currentStreak).equals(3);
      check(completed.bestStreak).equals(3);
      check(completed.last7Days.last.state).equals(HabitDayState.completed);

      // Midnight rollover after skipped day: currentStreak stays 0 seamlessly.
      final HabitStreakSummary rolledOver = StreakCalculator.summarizeHabit(
        habit: daily,
        completedDates: priorRun,
        today: dec4,
        isSkippedToday: false,
      );
      check(rolledOver.currentStreak).equals(0);
      check(rolledOver.bestStreak).equals(2);

      // DailyProgressSummary stays strictly completedScheduled / scheduled.
      final DailyProgressSummary progress = StreakCalculator.summarizeDay(
        habits: <Habit>[
          daily,
          _makeHabit(id: 'd2'),
          _makeHabit(id: 'd3'),
        ],
        completedHabitIds: const <String>{'daily'},
        date: dec3,
      );
      check(progress.scheduledCount).equals(3);
      check(progress.completedScheduledCount).equals(1);
      check(progress.completionPercent).equals(33);
    });
  });

  group('HabitValidator', () {
    test('enforces all draft, date, and reorder bounds deterministically', () {
      void expectCode(Result<void> res, DomainErrorCode code) {
        check(res)
            .isA<Error<void>>()
            .has('error', (Error<void> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(code);
      }

      expectCode(
        HabitValidator.validateDraft(const HabitDraft(title: '   \n  ')),
        DomainErrorCode.validationTitleEmpty,
      );
      expectCode(
        HabitValidator.validateDraft(HabitDraft(title: 'a' * 81)),
        DomainErrorCode.validationTitleTooLong,
      );
      expectCode(
        HabitValidator.validateDraft(
          HabitDraft(title: 'Valid', note: 'n' * 241),
        ),
        DomainErrorCode.validationNoteTooLong,
      );
      expectCode(
        HabitValidator.validateDraft(
          HabitDraft(
            title: 'Valid',
            schedule: HabitSchedule.specificWeekdays(const <int>[]),
          ),
        ),
        DomainErrorCode.validationWeekdaysEmpty,
      );
      expectCode(
        HabitValidator.validateDraft(
          HabitDraft(
            title: 'Valid',
            schedule: HabitSchedule.specificWeekdays(const <int>[0, 8]),
          ),
        ),
        DomainErrorCode.validationWeekdaysInvalid,
      );
      expectCode(
        HabitValidator.validateDraft(
          const HabitDraft(
            title: 'Valid',
            reminder: HabitReminder(hour: 24, minute: 0),
          ),
        ),
        DomainErrorCode.validationReminderTimeInvalid,
      );
      expectCode(
        HabitValidator.validateCompletionDate(
          date: const LocalDate(year: 2026, month: 12, day: 4),
          today: const LocalDate(year: 2026, month: 12, day: 3),
        ),
        DomainErrorCode.validationFutureDateNotAllowed,
      );
      expectCode(
        HabitValidator.validateCompletionDate(
          date: const LocalDate(year: 1999, month: 12, day: 31),
          today: const LocalDate(year: 2026, month: 12, day: 3),
        ),
        DomainErrorCode.validationFutureDateNotAllowed,
      );
      expectCode(
        HabitValidator.validateReorderIds(
          orderedActiveHabitIds: const <String>['a', 'a'],
          activeHabits: <Habit>[
            _makeHabit(id: 'a'),
            _makeHabit(id: 'b'),
          ],
        ),
        DomainErrorCode.validationReorderInvalid,
      );

      check(HabitValidator.normalizeTitle('  Eat\nhealthy\r\nbreakfast  '))
          .equals('Eat healthy breakfast');
    });
  });
}
