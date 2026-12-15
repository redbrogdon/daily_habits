import 'package:checks/checks.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HabitTodayStatus & Skip Domain Errors', () {
    test(
      'defines mutually exclusive pending, completed, and skipped values',
      () {
        check(HabitTodayStatus.values).deepEquals(const <HabitTodayStatus>[
          HabitTodayStatus.pending,
          HabitTodayStatus.completed,
          HabitTodayStatus.skipped,
        ]);
      },
    );

    test(
      'exposes canonical wire codes and human-safe copy for skip errors',
      () {
        check(DomainErrorCode.validationSkipDateNotToday.code)
            .equals('VALIDATION_SKIP_DATE_NOT_TODAY');
        check(
          defaultMessageForDomainError(
            DomainErrorCode.validationSkipDateNotToday,
          ),
        ).equals('Habits can only be skipped for today.');

        check(DomainErrorCode.habitUnscheduledSkipDisallowed.code)
            .equals('HABIT_UNSCHEDULED_SKIP_DISALLOWED');
        check(
          defaultMessageForDomainError(
            DomainErrorCode.habitUnscheduledSkipDisallowed,
          ),
        ).equals('Only habits scheduled for today can be skipped.');
      },
    );
  });
}
