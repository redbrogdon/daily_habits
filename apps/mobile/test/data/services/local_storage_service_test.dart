import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FakeLocalStorageService', () {
    test(
      'round-trips versioned JSON envelopes and supports deletion',
      () async {
        final DateTime fixedTime = DateTime.utc(2026, 12, 2, 12, 0);
        final FakeLocalStorageService service = FakeLocalStorageService(
          clock: () => fixedTime,
        );

        final Result<StorageEnvelope?> initial = await service.readJson(
          key: 'habits_v1',
        );
        check(initial)
            .isA<Ok<StorageEnvelope?>>()
            .has('value', (Ok<StorageEnvelope?> r) => r.value)
            .isNull;

        final Result<void> written = await service.writeJson(
          key: 'habits_v1',
          schemaVersion: 1,
          payload: const <String, Object?>{'count': 2, 'label': 'Morning'},
        );
        check(written).isA<Ok<void>>();

        final Result<StorageEnvelope?> loaded = await service.readJson(
          key: 'habits_v1',
        );
        check(loaded)
            .isA<Ok<StorageEnvelope?>>()
            .has('value', (Ok<StorageEnvelope?> r) => r.value)
            .isNotNull()
            .has('schemaVersion', (StorageEnvelope e) => e.schemaVersion)
            .equals(1);

        final StorageEnvelope envelope =
            (loaded as Ok<StorageEnvelope?>).value!;
        check(envelope.updatedAtIso).equals(fixedTime.toIso8601String());
        check(envelope.payload['count']).equals(2);
        check(envelope.payload['label']).equals('Morning');

        final Result<Set<String>> keys = await service.listKeys(
          prefix: 'habits',
        );
        check(keys)
            .isA<Ok<Set<String>>>()
            .has('value', (Ok<Set<String>> r) => r.value)
            .deepEquals(<String>{'habits_v1'});

        final Result<void> deleted = await service.delete(key: 'habits_v1');
        check(deleted).isA<Ok<void>>();

        final Result<StorageEnvelope?> afterDelete = await service.readJson(
          key: 'habits_v1',
        );
        check(afterDelete)
            .isA<Ok<StorageEnvelope?>>()
            .has('value', (Ok<StorageEnvelope?> r) => r.value)
            .isNull;
      },
    );

    test(
      'rejects write exceeding maxEntryBytes with capacityExceeded',
      () async {
        final FakeLocalStorageService service = FakeLocalStorageService(
          maxEntryBytes: 64,
        );

        final Result<void> result = await service.writeJson(
          key: 'oversized',
          schemaVersion: 1,
          payload: <String, Object?>{'blob': 'x' * 200},
        );
        check(result)
            .isA<Error<void>>()
            .has('error', (Error<void> e) => e.error)
            .isA<StorageException>()
            .has('kind', (StorageException s) => s.kind)
            .equals(StorageFailureKind.capacityExceeded);
      },
    );

    test(
      'rejects oversized raw entry before jsonDecode with corrupted kind',
      () async {
        final FakeLocalStorageService service = FakeLocalStorageService(
          maxEntryBytes: 32,
          initialRaw: <String, String>{'too_big': 'x' * 100},
        );

        final Result<StorageEnvelope?> result = await service.readJson(
          key: 'too_big',
        );
        check(result)
            .isA<Error<StorageEnvelope?>>()
            .has('error', (Error<StorageEnvelope?> e) => e.error)
            .isA<StorageException>()
            .has('kind', (StorageException s) => s.kind)
            .equals(StorageFailureKind.corrupted);
      },
    );

    test('returns corrupted StorageException for bad JSON, non-object, or bad timestamp', () async {
      final FakeLocalStorageService service = FakeLocalStorageService(
        initialRaw: const <String, String>{
          'broken': '{not valid json',
          'array': '[1, 2, 3]',
          'bad_date':
              '{"schemaVersion":1,"updatedAtIso":"not-a-date","payload":{}}',
        },
      );

      for (final String key in const <String>['broken', 'array', 'bad_date']) {
        final Result<StorageEnvelope?> result = await service.readJson(
          key: key,
        );
        check(result)
            .isA<Error<StorageEnvelope?>>()
            .has('error', (Error<StorageEnvelope?> e) => e.error)
            .isA<StorageException>()
            .has('kind', (StorageException s) => s.kind)
            .equals(StorageFailureKind.corrupted);
      }
    });

    test(
      'quarantineRawEntry copies raw bytes, truncates oversized UTF-8 safely, '
      'and removes sourceKey',
      () async {
        final String emojiPayload = '☀️' * 20;
        final FakeLocalStorageService service = FakeLocalStorageService(
          maxEntryBytes: 24,
          initialRaw: <String, String>{
            'corrupt_key': emojiPayload,
            'intact_key': '{"ok":true}',
          },
        );

        final Result<bool> missingResult = await service.quarantineRawEntry(
          sourceKey: 'absent_key',
          backupKey: 'backup_absent',
        );
        check(missingResult)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;

        final Result<bool> result = await service.quarantineRawEntry(
          sourceKey: 'corrupt_key',
          backupKey: 'backup_1',
        );
        check(result)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isTrue;

        check(service.rawEntries.containsKey('corrupt_key')).isFalse;
        check(service.rawEntries.containsKey('intact_key')).isTrue;
        final String backup = service.rawEntries['backup_1']!;
        check(utf8.encode(backup).length).isLessOrEqual(24);
      },
    );
  });
}
