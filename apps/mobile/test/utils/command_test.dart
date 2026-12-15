import 'dart:async';

import 'package:checks/checks.dart';
import 'package:daily_habits/utils/command.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Command0 & Command1', () {
    test(
      'tracks running and completed state while preventing duplicate runs',
      () async {
        final Completer<Result<int>> completer = Completer<Result<int>>();
        int invocations = 0;

        final Command0<int> command = Command0<int>(() {
          invocations++;
          return completer.future;
        });

        final Future<void> firstRun = command.execute();
        check(command.running).isTrue;
        check(invocations).equals(1);

        // Second overlapping call must be ignored while running.
        await command.execute();
        check(invocations).equals(1);

        completer.complete(const Result<int>.ok(42));
        await firstRun;

        check(command.running).isFalse;
        check(command.completed).isTrue;
        check(command.error).isFalse;
        check(command.result)
            .isA<Ok<int>>()
            .has('value', (Ok<int> r) => r.value)
            .equals(42);

        command.clearResult();
        check(command.result).isNull;
      },
    );

    test('captures thrown exceptions as Error results in Command1', () async {
      final Command1<String, String> command = Command1<String, String>((
        String input,
      ) async {
        throw Exception('Failed for $input');
      });

      await command.execute('breakfast');

      check(command.running).isFalse;
      check(command.error).isTrue;
      check(command.completed).isFalse;
      check(command.result).isA<Error<String>>();
    });

    test(
      'ignores completion and clearResult safely when disposed mid-flight',
      () async {
        final Completer<Result<int>> completer = Completer<Result<int>>();
        final Command0<int> command = Command0<int>(() => completer.future);
        int notifications = 0;
        command.addListener(() => notifications++);

        final Future<void> runFuture = command.execute();
        check(notifications).equals(1);

        command.dispose();
        completer.complete(const Result<int>.ok(7));
        await runFuture;

        // Post-disposal calls must be safe no-ops without throwing.
        command.clearResult();
        await command.execute();
        check(notifications).equals(1);
      },
    );
  });
}
