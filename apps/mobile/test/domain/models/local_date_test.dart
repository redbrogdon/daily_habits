import 'package:checks/checks.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LocalDate', () {
    test(
      'strictly parses valid calendar dates and rejects impossible ones',
      () {
        check(LocalDate.tryParse('2026-12-03'))
            .equals(const LocalDate(year: 2026, month: 12, day: 3));
        check(LocalDate.tryParse('2024-02-29'))
            .equals(const LocalDate(year: 2024, month: 2, day: 29));

        // Non-leap year Feb 29, Feb 30, month 13, malformed formats must fail.
        check(LocalDate.tryParse('2026-02-29')).isNull;
        check(LocalDate.tryParse('2026-02-30')).isNull;
        check(LocalDate.tryParse('2026-04-31')).isNull;
        check(LocalDate.tryParse('2026-13-01')).isNull;
        check(LocalDate.tryParse('2026-00-10')).isNull;
        check(LocalDate.tryParse('2026-1-3')).isNull;
        check(LocalDate.tryParse('not-a-date')).isNull;

        check(() => LocalDate.parse('2026-02-30')).throws<FormatException>();
      },
    );

    test(
      'handles leap years, year boundaries, and DST transitions cleanly',
      () {
        const LocalDate feb28Leap = LocalDate(year: 2024, month: 2, day: 28);
        check(feb28Leap.addDays(1))
            .equals(const LocalDate(year: 2024, month: 2, day: 29));
        check(feb28Leap.addDays(2))
            .equals(const LocalDate(year: 2024, month: 3, day: 1));

        const LocalDate dec31 = LocalDate(year: 2025, month: 12, day: 31);
        check(dec31.addDays(1))
            .equals(const LocalDate(year: 2026, month: 1, day: 1));
        check(dec31.addDays(1).addDays(-1))
            .equals(const LocalDate(year: 2025, month: 12, day: 31));

        // US DST spring-forward (2026-03-08) and fall-back (2026-11-01).
        const LocalDate beforeSpringDst = LocalDate(
          year: 2026,
          month: 3,
          day: 7,
        );
        check(beforeSpringDst.addDays(1))
            .equals(const LocalDate(year: 2026, month: 3, day: 8));
        check(beforeSpringDst.addDays(2))
            .equals(const LocalDate(year: 2026, month: 3, day: 9));

        const LocalDate fallDst = LocalDate(year: 2026, month: 11, day: 1);
        check(fallDst.addDays(1))
            .equals(const LocalDate(year: 2026, month: 11, day: 2));
        check(fallDst.addDays(-1))
            .equals(const LocalDate(year: 2026, month: 10, day: 31));
      },
    );

    test('formats ISO dates, year-month keys, and ISO weekdays accurately', () {
      // 2026-12-03 is a Thursday (ISO weekday 4); 2026-11-30 is Monday (1).
      const LocalDate monday = LocalDate(year: 2026, month: 11, day: 30);
      const LocalDate thursday = LocalDate(year: 2026, month: 12, day: 3);
      const LocalDate sunday = LocalDate(year: 2026, month: 12, day: 6);

      check(monday.weekday).equals(1);
      check(thursday.weekday).equals(4);
      check(sunday.weekday).equals(7);
      check(thursday.toIsoDate()).equals('2026-12-03');
      check(thursday.toYearMonth()).equals('2026-12');
      check(monday.isBefore(thursday)).isTrue;
      check(sunday.isAfter(thursday)).isTrue;
    });
  });
}
