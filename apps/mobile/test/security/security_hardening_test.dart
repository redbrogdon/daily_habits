import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:daily_habits/app.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/fake_reminder_notification_service.dart';
import 'package:daily_habits/data/services/flutter_local_notification_service.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/data/services/reminder_notification_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/logic/habit_validator.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/routing/routes.dart';
import 'package:daily_habits/ui/habit_detail/view_models/habit_form_view_model.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime _fixedClock() => DateTime(2026, 6, 15, 9, 0);

Map<String, Object?> _validHabitJson({
  String id = 'habit_1',
  String title = 'Morning walk',
  String note = 'Around the block',
  int sortOrder = 0,
  String createdAtIso = '2026-06-01T08:00:00.000Z',
  String updatedAtIso = '2026-06-01T08:00:00.000Z',
  String? archivedAtIso,
}) => <String, Object?>{
  'id': id,
  'title': title,
  'note': note,
  'schedule': const <String, Object?>{
    'frequency': 'daily',
    'weekdays': <int>[],
  },
  'reminder': const <String, Object?>{'hour': 8, 'minute': 0},
  'sortOrder': sortOrder,
  'isArchived': archivedAtIso != null,
  'createdAtIso': createdAtIso,
  'updatedAtIso': updatedAtIso,
  'archivedAtIso': archivedAtIso,
};

final class _FakeSharedPreferencesAsync extends Fake
    implements SharedPreferencesAsync {
  _FakeSharedPreferencesAsync({Map<String, Object>? initial})
    : _store = Map<String, Object>.of(initial ?? const <String, Object>{});

  final Map<String, Object> _store;
  final List<Object> _pendingSetStringThrowables = <Object>[];

  set nextSetStringThrowable(Object? throwable) {
    _pendingSetStringThrowables.clear();
    if (throwable != null) {
      _pendingSetStringThrowables.add(throwable);
    }
  }

  @override
  Future<bool> containsKey(String key) async => _store.containsKey(key);

  @override
  Future<String?> getString(String key) async {
    final Object? value = _store[key];
    if (value == null) {
      return null;
    }
    // Mirrors real SharedPreferencesAsync throwing TypeError for non-string entries.
    return value as String;
  }

  @override
  Future<void> setString(String key, String value) async {
    if (_pendingSetStringThrowables.isNotEmpty) {
      final Object throwable = _pendingSetStringThrowables.removeAt(0);
      // Intentional throw for negative Error-handling tests.
      // ignore: only_throw_errors
      throw throwable;
    }
    _store[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _store.remove(key);
  }

  @override
  Future<Set<String>> getKeys({Set<String>? allowList}) async {
    if (allowList == null) {
      return Set<String>.of(_store.keys);
    }
    return _store.keys.where(allowList.contains).toSet();
  }
}

void main() {
  group('Security Hardening — Untrusted Storage & JSON Validation', () {
    test(
      'accepts canonical baseline & legacy String timeOfDay while rejecting '
      'non-String timeOfDay, extra keys, and prototype-pollution keys',
      () async {
        // Positive baseline: canonical 12-key JSON (including icon & color)
        // decodes cleanly, including legacy payloads omitting icon & color.
        final Habit baseline = Habit.fromJson(_validHabitJson());
        check(baseline.id).equals('habit_1');
        check(baseline.title).equals('Morning walk');
        check(baseline.toJson().keys.toSet()).deepEquals(<String>{
          'id',
          'title',
          'note',
          'icon',
          'color',
          'schedule',
          'reminder',
          'sortOrder',
          'isArchived',
          'createdAtIso',
          'updatedAtIso',
          'archivedAtIso',
        });

        // Invalid explicit icon/color values are strictly rejected fail-closed.
        for (final Object? badAppearance in <Object?>[
          null,
          42,
          true,
          'Pine',
          'rainbow',
          ' diet',
          <Object?>['diet'],
          <String, Object?>{'icon': 'diet'},
        ]) {
          check(
            () => Habit.fromJson(_validHabitJson()..['icon'] = badAppearance),
          ).throws<FormatException>();
          check(
            () => Habit.fromJson(_validHabitJson()..['color'] = badAppearance),
          ).throws<FormatException>();
        }

        // Legacy v1 compatibility: optional String timeOfDay is accepted & dropped by toJson().
        final Map<String, Object?> legacyHabitJson = _validHabitJson()
          ..['timeOfDay'] = 'morning';
        final Habit legacyDecoded = Habit.fromJson(legacyHabitJson);
        check(legacyDecoded).equals(baseline);
        check(legacyDecoded.toJson().containsKey('timeOfDay')).isFalse;

        // Non-String and oversized (>32 char) timeOfDay values are strictly
        // rejected with FormatException.
        for (final Object? badLegacyValue in <Object?>[
          123,
          null,
          true,
          <Object?>['morning'],
          <String, Object?>{'slot': 'morning'},
          'a' * 33,
        ]) {
          final Map<String, Object?> badLegacy = _validHabitJson()
            ..['timeOfDay'] = badLegacyValue;
          check(() => Habit.fromJson(badLegacy)).throws<FormatException>();
        }

        // Supplying legacy timeOfDay must never mask a missing canonical key.
        final Map<String, Object?> missingCanonicalWithLegacy =
            _validHabitJson()
              ..remove('title')
              ..['timeOfDay'] = 'morning';
        check(() => Habit.fromJson(missingCanonicalWithLegacy))
            .throws<FormatException>();

        for (final String badKey in const <String>[
          '__proto__',
          'constructor',
          'prototype',
          'unexpectedField',
        ]) {
          // 1. StorageEnvelope
          check(
            () => StorageEnvelope.fromJson(<String, Object?>{
              'schemaVersion': 1,
              'updatedAtIso': '2026-06-15T09:00:00.000Z',
              'payload': const <String, Object?>{},
              badKey: 'injected',
            }),
          ).throws<FormatException>();

          // 2. HabitSchedule
          check(
            () => HabitSchedule.fromJson(<String, Object?>{
              'frequency': 'daily',
              'weekdays': const <int>[],
              badKey: true,
            }),
          ).throws<FormatException>();

          // 3. HabitReminder
          check(
            () => HabitReminder.fromJson(<String, Object?>{
              'hour': 8,
              'minute': 30,
              badKey: 1,
            }),
          ).throws<FormatException>();

          // 4. Habit
          final Map<String, Object?> habitMap = _validHabitJson()
            ..[badKey] = 'injected';
          check(() => Habit.fromJson(habitMap)).throws<FormatException>();

          // 5. HabitSettings
          check(
            () => HabitSettings.fromJson(<String, Object?>{
              'notificationsPermissionPrompted': false,
              'lastKnownTimezone': 'UTC',
              badKey: 123,
            }),
          ).throws<FormatException>();
        }

        // 6. Habits root payload & 7. Completion shard payload
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _fixedClock,
          initialRaw: <String, String>{
            kHabitsStorageKey: jsonEncode(<String, Object?>{
              'schemaVersion': 1,
              'updatedAtIso': '2026-06-15T09:00:00.000Z',
              'payload': <String, Object?>{
                'habits': const <Object?>[],
                '__proto__': <String, Object?>{'admin': true},
              },
            }),
            '${kCompletionsShardPrefix}2026_06': jsonEncode(<String, Object?>{
              'schemaVersion': 1,
              'updatedAtIso': '2026-06-15T09:00:00.000Z',
              'payload': <String, Object?>{
                'month': '2026-06',
                'days': const <String, Object?>{},
                'extraShardKey': 'boom',
              },
            }),
          },
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: _fixedClock,
        );
        addTearDown(repo.dispose);

        final Result<HabitStoreSnapshot> loadResult = await repo.load();
        check(loadResult).isA<Error<HabitStoreSnapshot>>();
        check(repo.snapshot.value.health).isA<StorageHealthCorrupted>();
        final StorageHealthCorrupted health =
            repo.snapshot.value.health as StorageHealthCorrupted;
        check(health.corruptedKeys).contains(kHabitsStorageKey);
        check(health.corruptedKeys)
            .contains('${kCompletionsShardPrefix}2026_06');
      },
    );

    test('enforces raw title length, single-line title, note bounds, sortOrder, '
        'strict UTC calendar dates, and timezone bounds', () async {
      // Multi-line title rejected even when short.
      check(() => Habit.fromJson(_validHabitJson(title: 'Line 1\nLine 2')))
          .throws<FormatException>();
      check(() => Habit.fromJson(_validHabitJson(title: 'Line 1\rLine 2')))
          .throws<FormatException>();

      // Raw title > 80 chars rejected even when whitespace pads it.
      check(
        () => Habit.fromJson(_validHabitJson(title: '${' ' * 40}${'a' * 41}')),
      ).throws<FormatException>();

      // Raw note > 240 chars rejected.
      check(() => Habit.fromJson(_validHabitJson(note: 'n' * 241)))
          .throws<FormatException>();

      // sortOrder bounds.
      check(() => Habit.fromJson(_validHabitJson(sortOrder: -1)))
          .throws<FormatException>();
      check(() => Habit.fromJson(_validHabitJson(sortOrder: 1000001)))
          .throws<FormatException>();

      // Impossible Gregorian dates rejected in strict ISO validation.
      check(
        () => Habit.fromJson(
          _validHabitJson(createdAtIso: '2026-02-30T08:00:00.000Z'),
        ),
      ).throws<FormatException>();
      check(
        () => StorageEnvelope.fromJson(<String, Object?>{
          'schemaVersion': 1,
          'updatedAtIso': '2026-04-31T00:00:00.000Z',
          'payload': const <String, Object?>{},
        }),
      ).throws<FormatException>();

      // Valid legacy 2-key HabitSettings JSON still decodes with defaults.
      final HabitSettings legacySettings = HabitSettings.fromJson(
        <String, Object?>{
          'notificationsPermissionPrompted': true,
          'lastKnownTimezone': 'UTC',
        },
      );
      check(legacySettings.themeMode).equals(AppThemeMode.system);
      check(legacySettings.themePresetId).equals(kDefaultThemePresetId);

      // Control chars & oversized timezone rejected in HabitSettings.fromJson
      // and updateSettings().
      for (final String badTz in <String>[
        '',
        'America/New_York\nInjected',
        'UTC\r\n',
        'A' * 121,
        ' UTC ',
      ]) {
        check(
          () => HabitSettings.fromJson(<String, Object?>{
            'notificationsPermissionPrompted': false,
            'lastKnownTimezone': badTz,
          }),
        ).throws<FormatException>();
      }

      // Invalid themeMode and themePresetId rejected in HabitSettings.fromJson.
      for (final Object? badThemeMode in <Object?>['', 'sepia', 'LIGHT', 123]) {
        check(
          () => HabitSettings.fromJson(<String, Object?>{
            'notificationsPermissionPrompted': false,
            'lastKnownTimezone': 'UTC',
            'themeMode': badThemeMode,
          }),
        ).throws<FormatException>();
      }
      for (final Object? badPresetId in <Object?>[
        '',
        'Nordic_Calm',
        'nordic-calm\n',
        'a' * 49,
        42,
      ]) {
        check(
          () => HabitSettings.fromJson(<String, Object?>{
            'notificationsPermissionPrompted': false,
            'lastKnownTimezone': 'UTC',
            'themePresetId': badPresetId,
          }),
        ).throws<FormatException>();
      }

      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: _fixedClock,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: _fixedClock,
      );
      addTearDown(repo.dispose);
      await repo.load();

      final Result<HabitSettings> badUpdate = await repo.updateSettings(
        const HabitSettings(
          notificationsPermissionPrompted: false,
          lastKnownTimezone: 'America/New_York\r\nBad',
        ),
      );
      check(badUpdate)
          .isA<Error<HabitSettings>>()
          .has('error', (Error<HabitSettings> e) => e.error)
          .isA<AppException>()
          .has('code', (AppException a) => a.code)
          .equals(DomainErrorCode.storageWriteFailed);

      final Result<HabitSettings> badPresetUpdate = await repo.updateSettings(
        const HabitSettings(
          notificationsPermissionPrompted: false,
          lastKnownTimezone: 'UTC',
          themePresetId: 'INVALID_PRESET!',
        ),
      );
      check(badPresetUpdate)
          .isA<Error<HabitSettings>>()
          .has('error', (Error<HabitSettings> e) => e.error)
          .isA<AppException>()
          .has('code', (AppException a) => a.code)
          .equals(DomainErrorCode.storageWriteFailed);
    });

    test(
      'handles deeply nested JSON, non-string SharedPreferences TypeError, and '
      'non-Exception Error without crashing or poisoning the write queue',
      () async {
        // 1. Deeply nested JSON triggers corrupted classification safely.
        final String deeplyNested = '${'[' * 2500}${']' * 2500}';
        final FakeLocalStorageService deepStorage = FakeLocalStorageService(
          clock: _fixedClock,
          initialRaw: <String, String>{kHabitsStorageKey: deeplyNested},
        );
        final Result<StorageEnvelope?> deepRead = await deepStorage.readJson(
          key: kHabitsStorageKey,
        );
        check(deepRead)
            .isA<Error<StorageEnvelope?>>()
            .has('error', (Error<StorageEnvelope?> e) => e.error)
            .isA<StorageException>()
            .has('kind', (StorageException s) => s.kind)
            .equals(StorageFailureKind.corrupted);

        // 2. Non-string SharedPreferencesAsync entry maps TypeError -> corrupted
        // and quarantineRawEntry removes it cleanly, and Error does not poison
        // SharedPreferencesLocalStorageService's write queue.
        final _FakeSharedPreferencesAsync fakePrefs =
            _FakeSharedPreferencesAsync(
              initial: <String, Object>{kHabitsStorageKey: 12345},
            );
        final SharedPreferencesLocalStorageService prefsStorage =
            SharedPreferencesLocalStorageService(
              preferences: fakePrefs,
              clock: _fixedClock,
            );
        final Result<StorageEnvelope?> typeErrRead = await prefsStorage
            .readJson(key: kHabitsStorageKey);
        check(typeErrRead)
            .isA<Error<StorageEnvelope?>>()
            .has('error', (Error<StorageEnvelope?> e) => e.error)
            .isA<StorageException>()
            .has('kind', (StorageException s) => s.kind)
            .equals(StorageFailureKind.corrupted);

        final Result<bool> quarantined = await prefsStorage.quarantineRawEntry(
          sourceKey: kHabitsStorageKey,
          backupKey:
              '${kCorruptBackupPrefix}0000000000000001_0000_dh_v1_habits',
        );
        check(quarantined).isA<Ok<bool>>();
        check(await fakePrefs.containsKey(kHabitsStorageKey)).isFalse;

        fakePrefs.nextSetStringThrowable = StateError('Simulated prefs Error');
        final Result<void> prefsErrResult = await prefsStorage.writeJson(
          key: 'queue_test',
          schemaVersion: 1,
          payload: const <String, Object?>{'ok': true},
        );
        check(prefsErrResult)
            .isA<Error<void>>()
            .has('error', (Error<void> e) => e.error)
            .isA<StorageException>();
        final Result<void> afterPrefsErr = await prefsStorage.writeJson(
          key: 'queue_test',
          schemaVersion: 1,
          payload: const <String, Object?>{'ok': true},
        );
        check(afterPrefsErr).isA<Ok<void>>();

        // 3. Non-Exception Error thrown inside a queued repository write is
        // mapped cleanly to STORAGE_WRITE_FAILED and does NOT poison
        // subsequent queued operations.
        final FakeLocalStorageService queueStorage = FakeLocalStorageService(
          clock: _fixedClock,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: queueStorage,
          clock: _fixedClock,
        );
        addTearDown(repo.dispose);
        await repo.load();

        queueStorage.nextWriteThrowable = StateError('Simulated VM Error');
        final Result<Habit> repoErrResult = await repo.createHabit(
          const HabitDraft(
            title: 'Will throw Error',
            schedule: HabitSchedule.daily(),
          ),
        );
        check(repoErrResult)
            .isA<Error<Habit>>()
            .has('error', (Error<Habit> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException a) => a.code)
            .equals(DomainErrorCode.storageWriteFailed);

        // Next queued operation MUST still succeed cleanly.
        final Result<Habit> subsequent = await repo.createHabit(
          const HabitDraft(
            title: 'Recovers cleanly',
            schedule: HabitSchedule.daily(),
          ),
        );
        check(subsequent).isA<Ok<Habit>>();
      },
    );

    test(
      'sanitizes quarantine backup keys and caps backups at kMaxCorruptBackups '
      'even when many malformed keys exist',
      () async {
        final Map<String, String> corruptedEntries = <String, String>{
          kHabitsStorageKey: '{corrupt',
          kSettingsStorageKey: '{corrupt',
          '${kCompletionsShardPrefix}2026_01/../../etc\npasswd': '{corrupt',
          '${kCompletionsShardPrefix}2026_02\$bad*chars': '{corrupt',
          '${kCompletionsShardPrefix}2026_03_${'x' * 120}': '{corrupt',
          '${kCompletionsShardPrefix}2026_04': '{corrupt',
          '${kCompletionsShardPrefix}2026_05': '{corrupt',
          '${kCompletionsShardPrefix}2026_06': '{corrupt',
        };
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _fixedClock,
          initialRaw: corruptedEntries,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: _fixedClock,
        );
        addTearDown(repo.dispose);

        await repo.load();
        check(repo.snapshot.value.health).isA<StorageHealthCorrupted>();

        final Result<HabitStoreSnapshot> reset = await repo
            .resetCorruptedStorage();
        check(reset).isA<Ok<HabitStoreSnapshot>>();
        check(repo.snapshot.value.health).isA<StorageHealthReady>();

        final List<String> backupKeys = storage.rawEntries.keys
            .where((String k) => k.startsWith(kCorruptBackupPrefix))
            .toList();
        check(backupKeys.length).equals(kMaxCorruptBackups);

        final RegExp safeBackupKey = RegExp(
          r'^dh_corrupt_backup_\d{16}_\d{4}_[a-zA-Z0-9_-]{1,64}$',
        );
        for (final String key in backupKeys) {
          check(safeBackupKey.hasMatch(key)).isTrue;
        }
        for (final String sourceKey in corruptedEntries.keys) {
          check(storage.rawEntries.containsKey(sourceKey)).isFalse;
        }
      },
    );

    test(
      'rejects reserved "new" ID, guards Routes helpers against traversal, and '
      'rejects crafted deep-link & notification payloads',
      () async {
        check(HabitValidator.isValidHabitId('new')).isFalse;
        check(HabitValidator.isValidHabitId('../manage')).isFalse;
        check(HabitValidator.isValidHabitId('a/b')).isFalse;
        check(HabitValidator.isValidHabitId('valid_habit-1')).isTrue;

        check(() => Habit.fromJson(_validHabitJson(id: 'new')))
            .throws<FormatException>();

        check(Routes.habitDetail('new')).equals(Routes.home);
        check(Routes.habitDetail('../manage')).equals(Routes.home);
        check(Routes.habitEdit('../../etc')).equals(Routes.home);
        check(Routes.habitDetail('habit_1')).equals('/habits/habit_1');
        check(Routes.habitEdit('habit_1')).equals('/habits/habit_1/edit');
      },
    );

    testWidgets(
      'routes crafted notification payloads and invalid deep-link IDs safely '
      'without exposing data or crashing',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _fixedClock,
        );
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService();

        // 1. Crafted deep link '/habits/bad$id' renders Habit not found safely.
        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            reminderNotificationService: reminderService,
            clock: _fixedClock,
            themeMode: ThemeMode.light,
            initialLocation: r'/habits/bad$id',
          ),
        );
        await tester.pumpAndSettle();
        check(find.text('Habit not found').evaluate()).isNotEmpty;

        // 2. Crafted notification tap payloads route cleanly back to Today.
        reminderService.simulateNotificationTap('../manage');
        await tester.pumpAndSettle();
        check(find.text('Today').evaluate()).isNotEmpty;

        reminderService.simulateNotificationTap('new');
        await tester.pumpAndSettle();
        check(find.text('Today').evaluate()).isNotEmpty;
      },
    );

    test(
      'Contract §7.1 & §8.6: submit requests notDetermined permission before '
      'syncHabit and toggleCompletion auto-loads before toggling',
      () async {
        // 1. HabitFormViewModel.submit() prompts when permission is
        // notDetermined (e.g., edit mode on habit that already has reminder).
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: _fixedClock,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: _fixedClock,
        );
        addTearDown(repo.dispose);
        await repo.load();
        final Habit created = (await repo.createHabit(
          const HabitDraft(
            title: 'Take vitamins',
            schedule: HabitSchedule.daily(),
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;

        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              permissionStatus: NotificationPermissionStatus.notDetermined,
              permissionAfterRequest: NotificationPermissionStatus.granted,
            );
        final HabitFormViewModel formVm = HabitFormViewModel(
          habitRepository: repo,
          reminderService: reminderService,
          habitId: created.id,
        );
        addTearDown(formVm.dispose);

        formVm.setTitle('Take daily vitamins');
        final Result<HabitFormSaveOutcome> outcome = await formVm.submit();
        check(outcome).isA<Ok<HabitFormSaveOutcome>>();
        check(reminderService.permissionRequestCount).equals(1);
        check(repo.snapshot.value.settings.notificationsPermissionPrompted)
            .isTrue;

        // 2. Fresh repository calling toggleCompletion BEFORE load() reads
        // persisted completion first instead of flipping against empty state.
        final LocalDate monday = LocalDate.fromDateTime(_fixedClock());
        final Result<bool> firstToggle = await repo.setCompletion(
          habitId: created.id,
          date: monday,
          isCompleted: true,
        );
        check(firstToggle).isA<Ok<bool>>();

        final LocalHabitRepository freshRepo = LocalHabitRepository(
          storage: storage,
          clock: _fixedClock,
        );
        addTearDown(freshRepo.dispose);

        final Result<bool> toggledOff = await freshRepo.toggleCompletion(
          habitId: created.id,
          date: monday,
        );
        check(toggledOff)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;
      },
    );

    test(
      'isolates corrupted dh_v1_skips payloads without overwriting raw bytes '
      'and quarantines only dh_v1_skips while preserving intact habits/shards',
      () async {
        final DateTime now = _fixedClock();
        final String isoNow = now.toUtc().toIso8601String();
        final String validHabits = jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'updatedAtIso': isoNow,
          'payload': <String, Object?>{
            'habits': <Object?>[_validHabitJson(id: 'hab_intact')],
          },
        });
        final String validCompletions = jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'updatedAtIso': isoNow,
          'payload': <String, Object?>{
            'month': '2026-06',
            'days': <String, Object?>{
              '2026-06-14': <String>['hab_intact'],
            },
          },
        });

        final List<String> corruptSkipEntries = <String>[
          '{not-valid-json',
          'x' * (kDefaultMaxStorageEntryBytes + 64),
          jsonEncode(<String, Object?>{
            'schemaVersion': 2,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>['hab_intact'],
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>['hab_intact'],
              '__proto__': <String, Object?>{'admin': true},
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>['hab_intact'],
              'constructor': 'evil',
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>['hab_intact'],
              'unexpectedKey': true,
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-02-30',
              'habitIds': <String>['hab_intact'],
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '1999-12-31',
              'habitIds': <String>['hab_intact'],
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>[],
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>['hab_intact', 'hab_intact'],
            },
          }),
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': isoNow,
            'payload': <String, Object?>{
              'date': '2026-06-15',
              'habitIds': <String>['../evil_id'],
            },
          }),
        ];

        for (final String badEntry in corruptSkipEntries) {
          final FakeLocalStorageService storage = FakeLocalStorageService(
            clock: () => now,
            initialRaw: <String, String>{
              kHabitsStorageKey: validHabits,
              'dh_v1_completions_2026_06': validCompletions,
              kSkipsStorageKey: badEntry,
            },
          );
          final LocalHabitRepository repo = LocalHabitRepository(
            storage: storage,
            clock: () => now,
          );
          addTearDown(repo.dispose);

          final Result<HabitStoreSnapshot> loadResult = await repo.load();
          check(loadResult).isA<Error<HabitStoreSnapshot>>();
          check(repo.snapshot.value.health)
              .isA<StorageHealthCorrupted>()
              .has(
                'corruptedKeys',
                (StorageHealthCorrupted s) => s.corruptedKeys,
              )
              .deepEquals(const <String>[kSkipsStorageKey]);
          // Non-destructive: corrupted bytes remain untouched before confirmation.
          check(storage.rawEntries[kSkipsStorageKey]).equals(badEntry);
        }

        // Confirmed resetCorruptedStorage quarantines dh_v1_skips ONLY and
        // preserves intact habits + completions!
        final FakeLocalStorageService resetStorage = FakeLocalStorageService(
          clock: () => now,
          initialRaw: <String, String>{
            kHabitsStorageKey: validHabits,
            'dh_v1_completions_2026_06': validCompletions,
            kSkipsStorageKey: '{corrupt-skips',
          },
        );
        final LocalHabitRepository resetRepo = LocalHabitRepository(
          storage: resetStorage,
          clock: () => now,
        );
        addTearDown(resetRepo.dispose);

        check(await resetRepo.load()).isA<Error<HabitStoreSnapshot>>();
        check(await resetRepo.resetCorruptedStorage())
            .isA<Ok<HabitStoreSnapshot>>();
        check(resetRepo.snapshot.value.health).isA<StorageHealthReady>();
        check(resetRepo.snapshot.value.habitById('hab_intact')).isNotNull();
        check(
          resetRepo.snapshot.value.isCompleted(
            'hab_intact',
            const LocalDate(year: 2026, month: 6, day: 14),
          ),
        ).isTrue;
        check(resetStorage.rawEntries.containsKey(kSkipsStorageKey)).isFalse;
        final List<String> backupKeys = resetStorage.rawEntries.keys
            .where((String k) => k.startsWith(kCorruptBackupPrefix))
            .toList();
        check(backupKeys.length).equals(1);
        check(backupKeys.first.contains(kSkipsStorageKey)).isTrue;
        check(resetStorage.rawEntries[backupKeys.first])
            .equals('{corrupt-skips');
      },
    );

    test('self-heals invalid, oversized, and prototype-polluted '
        'dh_v1_ios_reminder_snoozes cleanly without setting StorageHealthCorrupted', () async {
      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final int nowMs = _fixedClock().millisecondsSinceEpoch;

      final List<String> badSnoozePayloads = <String>[
        '{not-json',
        'x' * (kMaxEphemeralSchedulerBytes + 32),
        jsonEncode(<String, Object?>{
          'schemaVersion': 2,
          'snoozes': const <String, Object?>{},
        }),
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'snoozes': const <String, Object?>{},
          '__proto__': <String, Object?>{'admin': true},
        }),
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'snoozes': <String, Object?>{
            '../evil': <String, Object?>{
              'dateIso': '2026-06-15',
              'snoozedUntilEpochMs': nowMs + 60000,
            },
          },
        }),
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'snoozes': <String, Object?>{
            '__proto__': <String, Object?>{
              'dateIso': '2026-06-15',
              'snoozedUntilEpochMs': nowMs + 60000,
            },
          },
        }),
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'snoozes': <String, Object?>{
            'constructor': <String, Object?>{
              'dateIso': '2026-06-15',
              'snoozedUntilEpochMs': nowMs + 60000,
            },
          },
        }),
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'snoozes': <String, Object?>{
            'prototype': <String, Object?>{
              'dateIso': '2026-06-15',
              'snoozedUntilEpochMs': nowMs + 60000,
            },
          },
        }),
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'snoozes': <String, Object?>{
            'hab_1': <String, Object?>{
              'dateIso': '2026-06-15',
              'snoozedUntilEpochMs': nowMs + 60000,
              'constructor': 'evil',
            },
          },
        }),
      ];

      for (final String bad in badSnoozePayloads) {
        final _FakeSharedPreferencesAsync prefs = _FakeSharedPreferencesAsync(
          initial: <String, Object>{kIosReminderSnoozesStorageKey: bad},
        );
        final IosReminderSnoozeStore store = IosReminderSnoozeStore(
          preferences: prefs,
        );
        final Map<String, IosHabitSnoozeEntry> read = await store.readActive(
          today: today,
          nowEpochMs: nowMs,
        );
        check(read).isEmpty;
        // Corrupted ephemeral key is silently purged.
        check(await prefs.containsKey(kIosReminderSnoozesStorageKey)).isFalse;
      }
    });

    testWidgets(
      'rejects crafted habitIds, unknown actions, and unscheduled skip_today '
      'in both iOS background handler and Android pending-action replay',
      (WidgetTester tester) async {
        final DateTime now = _fixedClock();
        const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => now,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        addTearDown(repo.dispose);
        await repo.load();
        final Habit tuesdayHabit = (await repo.createHabit(
          HabitDraft(
            title: 'Tuesday gym',
            schedule: HabitSchedule.specificWeekdays(const <int>[2]),
            reminder: const HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;

        // 1. iOS background handler rejects crafted payload / unknown action / unscheduled skip.
        final Result<bool> badIdBg = await enqueueBackgroundNotificationAction(
          response: const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionSnooze,
            payload: '../evil',
          ),
          repositoryFactory: () =>
              LocalHabitRepository(storage: storage, clock: () => now),
          clock: () => now,
        );
        check(badIdBg)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;

        final Result<bool> unscheduledSkipBg =
            await enqueueBackgroundNotificationAction(
              response: NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotificationAction,
                actionId: kNotificationActionSkipToday,
                payload: tuesdayHabit.id,
              ),
              repositoryFactory: () =>
                  LocalHabitRepository(storage: storage, clock: () => now),
              clock: () => now,
            );
        check(unscheduledSkipBg)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;

        // 2. Android pending-action replay discards invalid habitId, unknown
        // actionId, and unscheduled skip_today without mutating status.
        final FakeReminderNotificationService reminderService =
            FakeReminderNotificationService(
              initialPendingNativeActions: <PendingNativeReminderAction>[
                const PendingNativeReminderAction(
                  id: 'bad_id_1',
                  habitId: '../evil',
                  actionId: kNotificationActionMarkDone,
                  date: today,
                  recordedAtEpochMs: 1781514000000,
                ),
                PendingNativeReminderAction(
                  id: 'bad_action_2',
                  habitId: tuesdayHabit.id,
                  actionId: 'unknown_action',
                  date: today,
                  recordedAtEpochMs: 1781514000001,
                ),
                PendingNativeReminderAction(
                  id: 'unsched_skip_3',
                  habitId: tuesdayHabit.id,
                  actionId: kNotificationActionSkipToday,
                  date: today,
                  recordedAtEpochMs: 1781514000002,
                ),
              ],
            );

        await tester.pumpWidget(
          DailyHabitsApp(
            localStorageService: storage,
            habitRepository: repo,
            reminderNotificationService: reminderService,
            clock: () => now,
            themeMode: ThemeMode.light,
          ),
        );
        await tester.pumpAndSettle();

        check(repo.snapshot.value.statusOn(tuesdayHabit.id, today))
            .equals(HabitTodayStatus.pending);
        check(reminderService.acknowledgedNativeActionIds)
            .deepEquals(<String>['bad_id_1', 'bad_action_2', 'unsched_skip_3']);
      },
    );

    test(
      'strictly validates HabitSettings.endOfDayReminder JSON and rejects '
      'kEndOfDayReminderPayload across habit ID and action pipelines',
      () async {
        // 1. Valid null / omitted / valid object decode cleanly.
        final HabitSettings omitted = HabitSettings.fromJson(
          const <String, Object?>{
            'notificationsPermissionPrompted': false,
            'lastKnownTimezone': 'UTC',
          },
        );
        check(omitted.endOfDayReminder).isNull;

        final HabitSettings explicitNull = HabitSettings.fromJson(
          const <String, Object?>{
            'notificationsPermissionPrompted': false,
            'lastKnownTimezone': 'UTC',
            'endOfDayReminder': null,
          },
        );
        check(explicitNull.endOfDayReminder).isNull;

        final HabitSettings validEod = HabitSettings.fromJson(
          const <String, Object?>{
            'notificationsPermissionPrompted': false,
            'lastKnownTimezone': 'UTC',
            'endOfDayReminder': <String, Object?>{'hour': 20, 'minute': 15},
          },
        );
        check(validEod.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 15));

        // 2. Reject non-map endOfDayReminder values.
        for (final Object badValue in <Object>[
          '20:00',
          2000,
          true,
          <Object?>[20, 0],
        ]) {
          check(
            () => HabitSettings.fromJson(<String, Object?>{
              'notificationsPermissionPrompted': false,
              'lastKnownTimezone': 'UTC',
              'endOfDayReminder': badValue,
            }),
          ).throws<FormatException>();
        }

        // 3. Reject extra / prototype-pollution keys and out-of-range fields.
        for (final String badKey in const <String>[
          '__proto__',
          'constructor',
          'prototype',
          'extraKey',
        ]) {
          check(
            () => HabitSettings.fromJson(<String, Object?>{
              'notificationsPermissionPrompted': false,
              'lastKnownTimezone': 'UTC',
              'endOfDayReminder': <String, Object?>{
                'hour': 20,
                'minute': 0,
                badKey: 1,
              },
            }),
          ).throws<FormatException>();
        }

        for (final Map<String, Object?> badReminder in <Map<String, Object?>>[
          const <String, Object?>{'hour': -1, 'minute': 0},
          const <String, Object?>{'hour': 24, 'minute': 0},
          const <String, Object?>{'hour': 20, 'minute': -1},
          const <String, Object?>{'hour': 20, 'minute': 60},
          const <String, Object?>{'hour': '20', 'minute': 0},
          const <String, Object?>{'hour': 20, 'minute': '0'},
          const <String, Object?>{'hour': 20},
        ]) {
          check(
            () => HabitSettings.fromJson(<String, Object?>{
              'notificationsPermissionPrompted': false,
              'lastKnownTimezone': 'UTC',
              'endOfDayReminder': badReminder,
            }),
          ).throws<FormatException>();
        }

        // 4. kEndOfDayReminderPayload is rejected as a habitId and ignored by
        // action/background-action pipelines.
        check(HabitValidator.isValidHabitId(kEndOfDayReminderPayload)).isFalse;

        final DateTime now = _fixedClock();
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => now,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        addTearDown(repo.dispose);
        await repo.load();

        final Result<bool> directAction = await applyHabitNotificationAction(
          payload: kEndOfDayReminderPayload,
          actionId: kNotificationActionMarkDone,
          responseType: NotificationResponseType.selectedNotificationAction,
          repository: repo,
          clock: () => now,
        );
        check(directAction)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;

        final Result<bool> bgAction = await enqueueBackgroundNotificationAction(
          response: const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: kNotificationActionMarkDone,
            payload: kEndOfDayReminderPayload,
          ),
          repositoryFactory: () =>
              LocalHabitRepository(storage: storage, clock: () => now),
          clock: () => now,
        );
        check(bgAction)
            .isA<Ok<bool>>()
            .has('value', (Ok<bool> r) => r.value)
            .isFalse;
      },
    );
  });
}
