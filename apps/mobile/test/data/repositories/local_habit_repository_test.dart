import 'dart:async';
import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:daily_habits/data/repositories/fake_habit_repository.dart';
import 'package:daily_habits/data/repositories/habit_repository.dart';
import 'package:daily_habits/data/repositories/local_habit_repository.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/domain/errors/domain_error.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_appearance.dart';
import 'package:daily_habits/domain/models/habit_settings.dart';
import 'package:daily_habits/domain/models/habit_today_status.dart';
import 'package:daily_habits/domain/models/local_date.dart';
import 'package:daily_habits/utils/result.dart';
import 'package:flutter_test/flutter_test.dart';

final class _GatedLocalStorageService implements LocalStorageService {
  _GatedLocalStorageService({required this._inner, this.onReadKey});

  final FakeLocalStorageService _inner;
  Future<void> Function(String key)? onReadKey;

  @override
  Future<Result<StorageEnvelope?>> readJson({required String key}) async {
    final Future<void> Function(String key)? hook = onReadKey;
    if (hook != null) {
      await hook(key);
    }
    return _inner.readJson(key: key);
  }

  @override
  Future<Result<void>> writeJson({
    required String key,
    required int schemaVersion,
    required Map<String, Object?> payload,
  }) => _inner.writeJson(
    key: key,
    schemaVersion: schemaVersion,
    payload: payload,
  );

  @override
  Future<Result<void>> delete({required String key}) => _inner.delete(key: key);

  @override
  Future<Result<Set<String>>> listKeys({String prefix = ''}) =>
      _inner.listKeys(prefix: prefix);

  @override
  Future<Result<bool>> quarantineRawEntry({
    required String sourceKey,
    required String backupKey,
  }) => _inner.quarantineRawEntry(sourceKey: sourceKey, backupKey: backupKey);
}

void main() {
  group('LocalHabitRepository', () {
    test('persists multi-year monthly completion shards, prunes empty shards, '
        'and scrubs shards on deleteHabit', () async {
      final DateTime now = DateTime.utc(2026, 1, 15, 14, 0);
      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => now,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(repo.dispose);

      check(await repo.load()).isA<Ok<HabitStoreSnapshot>>();

      final Result<Habit> createdRes = await repo.createHabit(
        const HabitDraft(
          title: 'Take vitamins',
          note: 'With breakfast',
          reminder: HabitReminder(hour: 8, minute: 0),
        ),
      );
      final Habit habit = (createdRes as Ok<Habit>).value;

      const LocalDate dec31 = LocalDate(year: 2025, month: 12, day: 31);
      const LocalDate jan01 = LocalDate(year: 2026, month: 1, day: 1);

      check(await repo.toggleCompletion(habitId: habit.id, date: dec31))
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;
      check(await repo.toggleCompletion(habitId: habit.id, date: jan01))
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;

      check(storage.rawEntries.containsKey('dh_v1_completions_2025_12')).isTrue;
      check(storage.rawEntries.containsKey('dh_v1_completions_2026_01')).isTrue;

      // Reload in a fresh repository instance to verify persistence round-trip.
      final LocalHabitRepository reloaded = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(reloaded.dispose);
      check(await reloaded.load()).isA<Ok<HabitStoreSnapshot>>();
      check(reloaded.snapshot.value.isCompleted(habit.id, dec31)).isTrue;
      check(reloaded.snapshot.value.isCompleted(habit.id, jan01)).isTrue;

      // Unchecking Dec 31 deletes the now-empty 2025_12 shard.
      check(
        await reloaded.setCompletion(
          habitId: habit.id,
          date: dec31,
          isCompleted: false,
        ),
      ).isA<Ok<bool>>().has('value', (Ok<bool> r) => r.value).isFalse;
      check(storage.rawEntries.containsKey('dh_v1_completions_2025_12'))
          .isFalse;

      // Deleting the habit scrubs 2026_01 shard too.
      check(await reloaded.deleteHabit(habit.id)).isA<Ok<void>>();
      check(storage.rawEntries.containsKey('dh_v1_completions_2026_01'))
          .isFalse;
      check(reloaded.snapshot.value.habits).isEmpty;
    });

    test('serializes concurrent rapid toggles through FIFO queue', () async {
      final DateTime now = DateTime.utc(2026, 12, 3, 12, 0);
      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => now,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(repo.dispose);
      await repo.load();

      final Habit h1 = (await repo.createHabit(
        const HabitDraft(title: 'A'),
      ) as Ok<Habit>).value;
      final Habit h2 = (await repo.createHabit(
        const HabitDraft(title: 'B'),
      ) as Ok<Habit>).value;
      const LocalDate day = LocalDate(year: 2026, month: 12, day: 3);

      // Fire 3 rapid toggles on h1 (false -> true -> false -> true) and 1 on h2.
      final List<Result<bool>> results = await Future.wait<Result<bool>>(
        <Future<Result<bool>>>[
          repo.toggleCompletion(habitId: h1.id, date: day),
          repo.toggleCompletion(habitId: h2.id, date: day),
          repo.toggleCompletion(habitId: h1.id, date: day),
          repo.toggleCompletion(habitId: h1.id, date: day),
        ],
      );

      for (final Result<bool> r in results) {
        check(r).isA<Ok<bool>>();
      }
      check(repo.snapshot.value.isCompleted(h1.id, day)).isTrue;
      check(repo.snapshot.value.isCompleted(h2.id, day)).isTrue;
    });

    test(
      'isolates STORAGE_CORRUPTED non-destructively, blocks writes, and '
      'quarantines up to 3 backups on confirmed resetCorruptedStorage',
      () async {
        int tick = 1000;
        final FakeLocalStorageService storage = FakeLocalStorageService(
          initialRaw: const <String, String>{
            kHabitsStorageKey: '{corrupt-habits-json',
            kSettingsStorageKey:
                '{"schemaVersion":1,"updatedAtIso":"2026-12-03T10:00:00.000Z",'
                '"payload":{"lastKnownTimezone":"America/New_York",'
                '"notificationsPermissionPrompted":true}}',
          },
          clock: () => DateTime.fromMillisecondsSinceEpoch(tick, isUtc: true),
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: () => DateTime.fromMillisecondsSinceEpoch(tick, isUtc: true),
        );
        addTearDown(repo.dispose);

        final Result<HabitStoreSnapshot> loadResult = await repo.load();
        check(loadResult)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageCorrupted);

        check(repo.snapshot.value.health).isA<StorageHealthCorrupted>();
        // Raw corrupted entry MUST remain untouched before user confirms reset.
        check(storage.rawEntries[kHabitsStorageKey])
            .equals('{corrupt-habits-json');

        // Normal writes are blocked while corrupted.
        final Result<Habit> blockedWrite = await repo.createHabit(
          const HabitDraft(title: 'Blocked'),
        );
        check(blockedWrite)
            .isA<Error<Habit>>()
            .has('error', (Error<Habit> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageCorrupted);

        // Repeated corrupt/reset cycles prune old backups beyond 3.
        for (int round = 1; round <= 4; round++) {
          tick += 1000;
          if (round > 1) {
            storage.setRawEntry(kHabitsStorageKey, '{corrupt-$round');
            await repo.retryLoad();
            check(repo.snapshot.value.health).isA<StorageHealthCorrupted>();
          }
          final Result<HabitStoreSnapshot> resetResult = await repo
              .resetCorruptedStorage();
          check(resetResult).isA<Ok<HabitStoreSnapshot>>();
          check(repo.snapshot.value.health).isA<StorageHealthReady>();
          // Intact settings survived!
          check(repo.snapshot.value.settings).equals(
            const HabitSettings(
              lastKnownTimezone: 'America/New_York',
              notificationsPermissionPrompted: true,
            ),
          );
        }

        final Set<String> backups = storage.rawEntries.keys
            .where((String k) => k.startsWith(kCorruptBackupPrefix))
            .toSet();
        check(backups.length).equals(kMaxCorruptBackups);
      },
    );

    test(
      'rejects schemaVersion != 1, archived completion toggles, future dates, '
      'and preserves snapshot on write failure',
      () async {
        final DateTime now = DateTime.utc(2026, 12, 3, 12, 0);
        final FakeLocalStorageService storage = FakeLocalStorageService(
          initialRaw: const <String, String>{
            kHabitsStorageKey:
                '{"schemaVersion":2,"updatedAtIso":"2026-12-03T10:00:00.000Z",'
                '"payload":{"habits":[]}}',
          },
          clock: () => now,
        );
        final LocalHabitRepository futureVersionRepo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        addTearDown(futureVersionRepo.dispose);

        final Result<HabitStoreSnapshot> badSchema = await futureVersionRepo
            .load();
        check(badSchema)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageCorrupted);

        // Fresh storage for archive/future/write-failure invariants.
        final FakeLocalStorageService cleanStorage = FakeLocalStorageService(
          clock: () => now,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: cleanStorage,
          clock: () => now,
        );
        addTearDown(repo.dispose);
        await repo.load();

        final Habit habit = (await repo.createHabit(
          const HabitDraft(title: 'Read 10 pages'),
        ) as Ok<Habit>).value;

        // Reject future date.
        final Result<bool> futureRes = await repo.toggleCompletion(
          habitId: habit.id,
          date: const LocalDate(year: 2026, month: 12, day: 4),
        );
        check(futureRes)
            .isA<Error<bool>>()
            .has('error', (Error<bool> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.validationFutureDateNotAllowed);

        // Archive and verify toggle is disallowed until restored.
        check(await repo.archiveHabit(habit.id)).isA<Ok<Habit>>();
        final Result<bool> archivedToggle = await repo.toggleCompletion(
          habitId: habit.id,
          date: const LocalDate(year: 2026, month: 12, day: 3),
        );
        check(archivedToggle)
            .isA<Error<bool>>()
            .has('error', (Error<bool> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.habitArchivedCompletionDisallowed);

        // Restore succeeds, then simulate write failure -> snapshot unchanged.
        check(await repo.unarchiveHabit(habit.id)).isA<Ok<Habit>>();
        cleanStorage.shouldFailWrites = true;
        final Result<Habit> failedCreate = await repo.createHabit(
          const HabitDraft(title: 'Should rollback'),
        );
        check(failedCreate)
            .isA<Error<Habit>>()
            .has('error', (Error<Habit> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageWriteFailed);
        check(repo.snapshot.value.habits.length).equals(1);
      },
    );

    test('scrubs deleted habit across multiple shards while preserving sibling '
        'habits and tolerates orphan shard IDs on read', () async {
      final DateTime now = DateTime.utc(2026, 1, 15, 12, 0);
      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => now,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(repo.dispose);
      await repo.load();

      final Habit h1 = (await repo.createHabit(
        const HabitDraft(title: 'Habit One'),
      ) as Ok<Habit>).value;
      final Habit h2 = (await repo.createHabit(
        const HabitDraft(title: 'Habit Two'),
      ) as Ok<Habit>).value;

      const LocalDate dec31 = LocalDate(year: 2025, month: 12, day: 31);
      const LocalDate jan02 = LocalDate(year: 2026, month: 1, day: 2);

      await repo.setCompletion(habitId: h1.id, date: dec31, isCompleted: true);
      await repo.setCompletion(habitId: h1.id, date: jan02, isCompleted: true);
      await repo.setCompletion(habitId: h2.id, date: jan02, isCompleted: true);

      // Idempotent setCompletion repeated with same boolean value succeeds.
      final Result<bool> idempotentRes = await repo.setCompletion(
        habitId: h1.id,
        date: jan02,
        isCompleted: true,
      );
      check(idempotentRes)
          .isA<Ok<bool>>()
          .has('value', (Ok<bool> r) => r.value)
          .isTrue;

      // Deleting h1 removes empty 2025_12 shard and scrubs h1 from 2026_01
      // while keeping h2's 2026_01 completion intact.
      check(await repo.deleteHabit(h1.id)).isA<Ok<void>>();
      check(storage.rawEntries.containsKey('dh_v1_completions_2025_12'))
          .isFalse;
      check(storage.rawEntries.containsKey('dh_v1_completions_2026_01')).isTrue;
      check(repo.snapshot.value.isCompleted(h1.id, jan02)).isFalse;
      check(repo.snapshot.value.isCompleted(h2.id, jan02)).isTrue;

      // Seed an orphan habitId into an existing shard -> load succeeds safely.
      storage.setRawEntry(
        'dh_v1_completions_2026_01',
        '{"schemaVersion":1,"updatedAtIso":"2026-01-15T12:00:00.000Z",'
            '"payload":{"month":"2026-01","days":{"2026-01-02":["${h2.id}",'
            '"hab_orphan_deleted"]}}}',
      );
      final LocalHabitRepository reloaded = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(reloaded.dispose);
      check(await reloaded.load()).isA<Ok<HabitStoreSnapshot>>();
      check(reloaded.snapshot.value.isCompleted(h2.id, jan02)).isTrue;
    });

    test('blocks all mutations on corrupted shard or oversized entry and '
        'preserves intact habits on resetCorruptedStorage', () async {
      final DateTime now = DateTime.utc(2026, 2, 10, 12, 0);
      final FakeLocalStorageService storage = FakeLocalStorageService(
        maxEntryBytes: 1024,
        clock: () => now,
      );
      final LocalHabitRepository seedRepo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(seedRepo.dispose);
      await seedRepo.load();
      final Habit intactHabit = (await seedRepo.createHabit(
        const HabitDraft(title: 'Intact'),
      ) as Ok<Habit>).value;

      // Inject an oversized completion shard (> 1024 bytes before jsonDecode).
      storage.setRawEntry('dh_v1_completions_2026_01', 'z' * 1200);

      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(repo.dispose);

      final Result<HabitStoreSnapshot> loadRes = await repo.load();
      check(loadRes)
          .isA<Error<HabitStoreSnapshot>>()
          .has('error', (Error<HabitStoreSnapshot> e) => e.error)
          .isA<AppException>()
          .has('code', (AppException ex) => ex.code)
          .equals(DomainErrorCode.storageCorrupted);

      void checkBlocked<T>(Result<T> res) {
        check(res)
            .isA<Error<T>>()
            .has('error', (Error<T> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageCorrupted);
      }

      // Every mutating repository method must be blocked while corrupted.
      checkBlocked(await repo.createHabit(const HabitDraft(title: 'New')));
      checkBlocked(
        await repo.updateHabit(
          habitId: intactHabit.id,
          draft: const HabitDraft(title: 'Edited'),
        ),
      );
      checkBlocked(await repo.archiveHabit(intactHabit.id));
      checkBlocked(await repo.unarchiveHabit(intactHabit.id));
      checkBlocked(await repo.deleteHabit(intactHabit.id));
      checkBlocked(await repo.reorderActiveHabits(<String>[intactHabit.id]));
      checkBlocked(
        await repo.toggleCompletion(
          habitId: intactHabit.id,
          date: const LocalDate(year: 2026, month: 2, day: 10),
        ),
      );
      checkBlocked(
        await repo.setCompletion(
          habitId: intactHabit.id,
          date: const LocalDate(year: 2026, month: 2, day: 10),
          isCompleted: true,
        ),
      );
      checkBlocked(
        await repo.updateSettings(
          const HabitSettings(lastKnownTimezone: 'UTC'),
        ),
      );

      // Confirmed reset quarantines only the corrupted shard and preserves intact habits.
      check(await repo.resetCorruptedStorage()).isA<Ok<HabitStoreSnapshot>>();
      check(repo.snapshot.value.health).isA<StorageHealthReady>();
      check(repo.snapshot.value.habits.length).equals(1);
      check(repo.snapshot.value.habits.first.id).equals(intactHabit.id);
      check(storage.rawEntries.containsKey('dh_v1_completions_2026_01'))
          .isFalse;
    });

    test('preserves id/sortOrder/createdAt on updateHabit, persists reorder across '
        'reload, enforces 200-habit cap, and rejects malformed catalog invariants', () async {
      final DateTime t0 = DateTime.utc(2026, 3, 1, 10, 0);
      DateTime clockNow = t0;
      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => clockNow,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => clockNow,
      );
      addTearDown(repo.dispose);
      await repo.load();

      final Habit first = (await repo.createHabit(
        const HabitDraft(
          title: 'First',
          reminder: HabitReminder(hour: 8, minute: 0),
        ),
      ) as Ok<Habit>).value;
      final Habit second = (await repo.createHabit(
        const HabitDraft(title: 'Second'),
      ) as Ok<Habit>).value;

      // Update first habit: clears reminder, preserves id/sortOrder/createdAt.
      clockNow = DateTime.utc(2026, 3, 2, 10, 0);
      final Result<Habit> updateRes = await repo.updateHabit(
        habitId: first.id,
        draft: HabitDraft(
          title: 'First updated',
          note: 'New cue',
          schedule: HabitSchedule.specificWeekdays(const <int>[5, 1, 3]),
          reminder: null,
        ),
      );
      final Habit updated = (updateRes as Ok<Habit>).value;
      check(updated.id).equals(first.id);
      check(updated.sortOrder).equals(first.sortOrder);
      check(updated.createdAt).equals(first.createdAt);
      check(updated.updatedAt).equals(clockNow);
      check(updated.reminder).isNull;
      check(updated.schedule.sortedWeekdays).deepEquals(<int>[1, 3, 5]);

      // Reorder and verify persistence across a fresh repository reload.
      check(await repo.reorderActiveHabits(<String>[second.id, first.id]))
          .isA<Ok<List<Habit>>>();

      final LocalHabitRepository reloaded = LocalHabitRepository(
        storage: storage,
        clock: () => clockNow,
      );
      addTearDown(reloaded.dispose);
      await reloaded.load();
      check(
        reloaded.snapshot.value.activeHabits.map((Habit h) => h.id).toList(),
      ).deepEquals(<String>[second.id, first.id]);
      check(reloaded.snapshot.value.activeHabits[0].sortOrder).equals(0);
      check(reloaded.snapshot.value.activeHabits[1].sortOrder).equals(1);

      // Enforce 200-habit total capacity cap.
      for (int i = 2; i < 200; i++) {
        final Result<Habit> res = await reloaded.createHabit(
          HabitDraft(title: 'Habit $i'),
        );
        check(res).isA<Ok<Habit>>();
      }
      final Result<Habit> overflowRes = await reloaded.createHabit(
        const HabitDraft(title: 'Habit 201'),
      );
      check(overflowRes)
          .isA<Error<Habit>>()
          .has('error', (Error<Habit> e) => e.error)
          .isA<AppException>()
          .has('code', (AppException ex) => ex.code)
          .equals(DomainErrorCode.storageCapacityExceeded);

      // Reject archived habit with null archivedAtIso on load.
      final FakeLocalStorageService badArchiveStorage = FakeLocalStorageService(
        initialRaw: const <String, String>{
          kHabitsStorageKey:
              '{"schemaVersion":1,"updatedAtIso":"2026-03-01T10:00:00.000Z",'
              '"payload":{"habits":[{"id":"hab_1","title":"Bad","note":"",'
              '"schedule":{"frequency":"daily",'
              '"weekdays":[]},"reminder":null,"sortOrder":0,'
              '"isArchived":true,"createdAtIso":"2026-03-01T10:00:00.000Z",'
              '"updatedAtIso":"2026-03-01T10:00:00.000Z",'
              '"archivedAtIso":null}]}}',
        },
        clock: () => clockNow,
      );
      final LocalHabitRepository badRepo = LocalHabitRepository(
        storage: badArchiveStorage,
        clock: () => clockNow,
      );
      addTearDown(badRepo.dispose);
      check(await badRepo.load())
          .isA<Error<HabitStoreSnapshot>>()
          .has('error', (Error<HabitStoreSnapshot> e) => e.error)
          .isA<AppException>()
          .has('code', (AppException ex) => ex.code)
          .equals(DomainErrorCode.storageCorrupted);
    });

    test(
      'loads legacy v1 JSON with String timeOfDay seamlessly, drops timeOfDay '
      'on write, and flags non-String timeOfDay as STORAGE_CORRUPTED',
      () async {
        final DateTime now = DateTime.utc(2026, 6, 15, 10, 0);
        final FakeLocalStorageService legacyStorage = FakeLocalStorageService(
          initialRaw: const <String, String>{
            kHabitsStorageKey:
                '{"schemaVersion":1,"updatedAtIso":"2026-06-01T10:00:00.000Z",'
                '"payload":{"habits":[{"id":"hab_legacy_1","title":"Take meds",'
                '"note":"With water","timeOfDay":"morning",'
                '"schedule":{"frequency":"daily","weekdays":[]},'
                '"reminder":{"hour":8,"minute":0},"sortOrder":0,'
                '"isArchived":false,'
                '"createdAtIso":"2026-06-01T08:00:00.000Z",'
                '"updatedAtIso":"2026-06-01T08:00:00.000Z",'
                '"archivedAtIso":null}]}}',
          },
          clock: () => now,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: legacyStorage,
          clock: () => now,
        );
        addTearDown(repo.dispose);

        final Result<HabitStoreSnapshot> loadResult = await repo.load();
        check(loadResult).isA<Ok<HabitStoreSnapshot>>();
        check(repo.snapshot.value.health).isA<StorageHealthReady>();
        check(repo.snapshot.value.activeHabits.length).equals(1);
        check(repo.snapshot.value.activeHabits.first.title).equals('Take meds');

        // Updating the habit rewrites dh_v1_habits without legacy timeOfDay.
        check(
          await repo.updateHabit(
            habitId: 'hab_legacy_1',
            draft: const HabitDraft(
              title: 'Take daily meds',
              note: 'With breakfast',
              reminder: HabitReminder(hour: 8, minute: 0),
            ),
          ),
        ).isA<Ok<Habit>>();
        final String persistedRaw =
            legacyStorage.rawEntries[kHabitsStorageKey]!;
        check(persistedRaw.contains('timeOfDay')).isFalse;

        // Non-String legacy timeOfDay triggers non-destructive STORAGE_CORRUPTED.
        final FakeLocalStorageService
        corruptLegacyStorage = FakeLocalStorageService(
          initialRaw: const <String, String>{
            kHabitsStorageKey:
                '{"schemaVersion":1,"updatedAtIso":"2026-06-01T10:00:00.000Z",'
                '"payload":{"habits":[{"id":"hab_legacy_bad","title":"Bad",'
                '"note":"","timeOfDay":42,'
                '"schedule":{"frequency":"daily","weekdays":[]},'
                '"reminder":null,"sortOrder":0,"isArchived":false,'
                '"createdAtIso":"2026-06-01T08:00:00.000Z",'
                '"updatedAtIso":"2026-06-01T08:00:00.000Z",'
                '"archivedAtIso":null}]}}',
          },
          clock: () => now,
        );
        final LocalHabitRepository badRepo = LocalHabitRepository(
          storage: corruptLegacyStorage,
          clock: () => now,
        );
        addTearDown(badRepo.dispose);

        final Result<HabitStoreSnapshot> corruptRes = await badRepo.load();
        check(corruptRes)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageCorrupted);
        check(badRepo.snapshot.value.health).isA<StorageHealthCorrupted>();
      },
    );

    test(
      'reload() picks up out-of-band storage writes without emitting '
      'StorageHealthLoading and preserves ready snapshot on transient IO error',
      () async {
        final DateTime now = DateTime(2026, 6, 15, 9, 0);
        const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
        final FakeLocalStorageService sharedStorage = FakeLocalStorageService(
          clock: () => now,
        );
        final LocalHabitRepository foregroundRepo = LocalHabitRepository(
          storage: sharedStorage,
          clock: () => now,
        );
        addTearDown(foregroundRepo.dispose);

        check(await foregroundRepo.load()).isA<Ok<HabitStoreSnapshot>>();
        final Habit habit = (await foregroundRepo.createHabit(
          const HabitDraft(
            title: 'Take morning meds',
            reminder: HabitReminder(hour: 8, minute: 0),
          ),
        ) as Ok<Habit>).value;
        check(foregroundRepo.snapshot.value.isCompleted(habit.id, today))
            .isFalse;

        // Track every health state emitted by foregroundRepo during reload().
        final List<StorageHealthState> observedHealth = <StorageHealthState>[];
        void listener() {
          observedHealth.add(foregroundRepo.snapshot.value.health);
        }

        foregroundRepo.snapshot.addListener(listener);
        addTearDown(() => foregroundRepo.snapshot.removeListener(listener));

        // Simulate a background isolate writing directly to shared storage.
        final LocalHabitRepository backgroundRepo = LocalHabitRepository(
          storage: sharedStorage,
          clock: () => now,
        );
        addTearDown(backgroundRepo.dispose);
        check(await backgroundRepo.load()).isA<Ok<HabitStoreSnapshot>>();
        check(
          await backgroundRepo.setCompletion(
            habitId: habit.id,
            date: today,
            isCompleted: true,
          ),
        ).isA<Ok<bool>>();

        // Foreground repo still holds stale in-memory state until reload().
        check(foregroundRepo.snapshot.value.isCompleted(habit.id, today))
            .isFalse;

        final Result<HabitStoreSnapshot> reloadResult = await foregroundRepo
            .reload();
        check(reloadResult).isA<Ok<HabitStoreSnapshot>>();
        check(foregroundRepo.snapshot.value.isCompleted(habit.id, today))
            .isTrue;
        check(foregroundRepo.snapshot.value.health).isA<StorageHealthReady>();
        check(
          observedHealth.any(
            (StorageHealthState h) => h is StorageHealthLoading,
          ),
        ).isFalse;
        check(observedHealth.length).equals(1);

        // Transient IO read error during reload() MUST return Error WITHOUT
        // clobbering the currently visible ready snapshot.
        sharedStorage.shouldFailReads = true;
        final Result<HabitStoreSnapshot> failedReload = await foregroundRepo
            .reload();
        check(failedReload)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageReadFailed);
        check(foregroundRepo.snapshot.value.health).isA<StorageHealthReady>();
        check(foregroundRepo.snapshot.value.loadError).isNull;
        check(foregroundRepo.snapshot.value.isCompleted(habit.id, today))
            .isTrue;
        // Listener was not spammed with a read-error or loading transition.
        check(observedHealth.length).equals(1);

        // Corruption introduced out-of-band is surfaced on reload().
        sharedStorage.shouldFailReads = false;
        sharedStorage.setRawEntry(kHabitsStorageKey, '{corrupt-out-of-band');
        final Result<HabitStoreSnapshot> corruptReload = await foregroundRepo
            .reload();
        check(corruptReload)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageCorrupted);
        check(foregroundRepo.snapshot.value.health)
            .isA<StorageHealthCorrupted>();

        // Transient IO error while NOT ready emits loadError as usual.
        final FakeLocalStorageService failingStorage = FakeLocalStorageService(
          shouldFailReads: true,
          clock: () => now,
        );
        final LocalHabitRepository unreadyRepo = LocalHabitRepository(
          storage: failingStorage,
          clock: () => now,
        );
        addTearDown(unreadyRepo.dispose);
        final Result<HabitStoreSnapshot> unreadyReload = await unreadyRepo
            .reload();
        check(unreadyReload).isA<Error<HabitStoreSnapshot>>();
        check(unreadyRepo.snapshot.value.loadError)
            .isNotNull()
            .has('code', (AppException e) => e.code)
            .equals(DomainErrorCode.storageReadFailed);
      },
    );

    test(
      'dispose() during in-flight load() or reload() is idempotent and never '
      'writes to a disposed ValueNotifier',
      () async {
        final DateTime now = DateTime.utc(2026, 6, 15, 9, 0);

        // 1. LocalHabitRepository disposed mid-flight during initial load().
        final Completer<void> loadGate = Completer<void>();
        final FakeLocalStorageService innerLoadStorage =
            FakeLocalStorageService(clock: () => now);
        final _GatedLocalStorageService gatedLoadStorage =
            _GatedLocalStorageService(
              inner: innerLoadStorage,
              onReadKey: (String key) async {
                if (key == kHabitsStorageKey && !loadGate.isCompleted) {
                  await loadGate.future;
                }
              },
            );
        final LocalHabitRepository loadRepo = LocalHabitRepository(
          storage: gatedLoadStorage,
          clock: () => now,
        );

        final Future<Result<HabitStoreSnapshot>> inFlightLoad = loadRepo.load();
        await Future<void>.delayed(Duration.zero);
        loadRepo.dispose();
        // Second dispose() must be an idempotent no-op.
        loadRepo.dispose();
        loadGate.complete();

        final Result<HabitStoreSnapshot> loadResult = await inFlightLoad;
        check(loadResult).isA<Ok<HabitStoreSnapshot>>();

        // Subsequent queued operations after dispose() fail cleanly without
        // touching the disposed ValueNotifier.
        final Result<HabitStoreSnapshot> postDisposeReload = await loadRepo
            .reload();
        check(postDisposeReload)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageReadFailed);

        // 2. Ready LocalHabitRepository disposed mid-flight during reload()
        //    (both succeeding read and read-failure paths).
        final FakeLocalStorageService innerReloadStorage =
            FakeLocalStorageService(clock: () => now);
        final _GatedLocalStorageService gatedReloadStorage =
            _GatedLocalStorageService(inner: innerReloadStorage);
        final LocalHabitRepository reloadRepo = LocalHabitRepository(
          storage: gatedReloadStorage,
          clock: () => now,
        );
        check(await reloadRepo.load()).isA<Ok<HabitStoreSnapshot>>();

        final Completer<void> reloadGate = Completer<void>();
        gatedReloadStorage.onReadKey = (String key) async {
          if (key == kHabitsStorageKey && !reloadGate.isCompleted) {
            await reloadGate.future;
          }
        };
        innerReloadStorage.shouldFailReads = true;

        final Future<Result<HabitStoreSnapshot>> inFlightReload = reloadRepo
            .reload();
        await Future<void>.delayed(Duration.zero);
        reloadRepo.dispose();
        reloadGate.complete();

        final Result<HabitStoreSnapshot> reloadResult = await inFlightReload;
        check(reloadResult)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageReadFailed);

        // 3. FakeHabitRepository disposed while reload()'s onReload awaits.
        final Completer<void> fakeReloadGate = Completer<void>();
        final FakeHabitRepository fakeRepo = FakeHabitRepository(
          clock: () => now,
        )..onReload = () => fakeReloadGate.future;
        final Future<Result<HabitStoreSnapshot>> fakeInFlight = fakeRepo
            .reload();
        await Future<void>.delayed(Duration.zero);
        fakeRepo.dispose();
        fakeRepo.dispose();
        fakeReloadGate.complete();

        final Result<HabitStoreSnapshot> fakeResult = await fakeInFlight;
        check(fakeResult)
            .isA<Error<HabitStoreSnapshot>>()
            .has('error', (Error<HabitStoreSnapshot> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.storageReadFailed);
      },
    );

    test(
      'persists icon & color across create, update, archive, restore, reorder, '
      'and lazy legacy v1 upgrade while isolating corrupted appearance keys',
      () async {
        final DateTime now = DateTime.utc(2026, 12, 4, 18, 0);
        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => now,
          initialRaw: <String, String>{
            kHabitsStorageKey: jsonEncode(<String, Object?>{
              'schemaVersion': kHabitSchemaVersion,
              'updatedAtIso': now.toIso8601String(),
              'payload': <String, Object?>{
                'habits': <Object?>[
                  <String, Object?>{
                    'id': 'hab_legacy',
                    'title': 'Legacy breakfast',
                    'note': 'Before icons existed',
                    'timeOfDay': 'morning',
                    'schedule': const <String, Object?>{
                      'frequency': 'daily',
                      'weekdays': <int>[],
                    },
                    'reminder': null,
                    'sortOrder': 0,
                    'isArchived': false,
                    'createdAtIso': now.toIso8601String(),
                    'updatedAtIso': now.toIso8601String(),
                    'archivedAtIso': null,
                  },
                ],
              },
            }),
          },
        );

        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        addTearDown(repo.dispose);

        // 1. Legacy v1 payload loads with canonical defaults.
        check(await repo.load()).isA<Ok<HabitStoreSnapshot>>();
        final Habit legacy = repo.snapshot.value.habitById('hab_legacy')!;
        check(legacy.icon).equals(HabitIcon.general);
        check(legacy.color).equals(HabitColor.pine);

        // 2. Create habit with custom icon & color.
        final Habit created = (await repo.createHabit(
          const HabitDraft(
            title: 'Evening walk',
            icon: HabitIcon.walk,
            color: HabitColor.ocean,
          ),
        ) as Ok<Habit>).value;
        check(created.icon).equals(HabitIcon.walk);
        check(created.color).equals(HabitColor.ocean);

        // 3. Re-saving legacy habit upgrades persisted JSON to 12 keys while
        //    staying on schemaVersion: 1 and dropping timeOfDay.
        final Habit upgraded = (await repo.updateHabit(
          habitId: 'hab_legacy',
          draft: const HabitDraft(
            title: 'Healthy breakfast',
            note: 'Oatmeal and fruit',
            icon: HabitIcon.diet,
            color: HabitColor.olive,
          ),
        ) as Ok<Habit>).value;
        check(upgraded.icon).equals(HabitIcon.diet);
        check(upgraded.color).equals(HabitColor.olive);

        final Map<String, Object?> persistedEnvelope = jsonDecode(
          storage.rawEntries[kHabitsStorageKey]!,
        ) as Map<String, Object?>;
        check(persistedEnvelope['schemaVersion']).equals(1);
        final List<Object?> persistedHabits =
            (persistedEnvelope['payload']! as Map<String, Object?>)['habits']!
                as List<Object?>;
        final Map<String, Object?> upgradedJson =
            persistedHabits.first! as Map<String, Object?>;
        check(upgradedJson['icon']).equals('diet');
        check(upgradedJson['color']).equals('olive');
        check(upgradedJson.containsKey('timeOfDay')).isFalse;

        // 4. Reorder, archive, and unarchive preserve icon & color.
        check(
          await repo.reorderActiveHabits(<String>[created.id, 'hab_legacy']),
        ).isA<Ok<List<Habit>>>();
        check(await repo.archiveHabit(created.id)).isA<Ok<Habit>>();
        check(await repo.unarchiveHabit(created.id)).isA<Ok<Habit>>();

        final LocalHabitRepository reloaded = LocalHabitRepository(
          storage: storage,
          clock: () => now,
        );
        addTearDown(reloaded.dispose);
        check(await reloaded.load()).isA<Ok<HabitStoreSnapshot>>();
        check(reloaded.snapshot.value.habitById('hab_legacy')!.icon)
            .equals(HabitIcon.diet);
        check(reloaded.snapshot.value.habitById('hab_legacy')!.color)
            .equals(HabitColor.olive);
        check(reloaded.snapshot.value.habitById(created.id)!.icon)
            .equals(HabitIcon.walk);
        check(reloaded.snapshot.value.habitById(created.id)!.color)
            .equals(HabitColor.ocean);

        // 5. FakeHabitRepository mirrors create & update icon/color behavior.
        final FakeHabitRepository fakeRepo = FakeHabitRepository(
          clock: () => now,
        );
        addTearDown(fakeRepo.dispose);
        final Habit fakeCreated = (await fakeRepo.createHabit(
          const HabitDraft(
            title: 'Meditate',
            icon: HabitIcon.mindfulness,
            color: HabitColor.plum,
          ),
        ) as Ok<Habit>).value;
        check(fakeCreated.icon).equals(HabitIcon.mindfulness);
        check(fakeCreated.color).equals(HabitColor.plum);
        final Habit fakeUpdated = (await fakeRepo.updateHabit(
          habitId: fakeCreated.id,
          draft: const HabitDraft(
            title: 'Meditate',
            icon: HabitIcon.sleep,
            color: HabitColor.indigo,
          ),
        ) as Ok<Habit>).value;
        check(fakeUpdated.icon).equals(HabitIcon.sleep);
        check(fakeUpdated.color).equals(HabitColor.indigo);

        // 6. Corrupted icon or color (unknown string, explicit null, or
        //    non-String) isolates storage fail-closed without overwriting raw
        //    persisted bytes.
        for (final (Object? iconVal, Object? colorVal)
            in const <(Object?, Object?)>[
              ('diet', 'rainbow'),
              (null, 'pine'),
              ('diet', 123),
            ]) {
          final String corruptRaw = jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'updatedAtIso': now.toIso8601String(),
            'payload': <String, Object?>{
              'habits': <Object?>[
                <String, Object?>{
                  'id': 'hab_bad',
                  'title': 'Bad appearance',
                  'note': '',
                  'icon': iconVal,
                  'color': colorVal,
                  'schedule': const <String, Object?>{
                    'frequency': 'daily',
                    'weekdays': <int>[],
                  },
                  'reminder': null,
                  'sortOrder': 0,
                  'isArchived': false,
                  'createdAtIso': now.toIso8601String(),
                  'updatedAtIso': now.toIso8601String(),
                  'archivedAtIso': null,
                },
              ],
            },
          });
          final FakeLocalStorageService corruptStorage =
              FakeLocalStorageService(
                clock: () => now,
                initialRaw: <String, String>{kHabitsStorageKey: corruptRaw},
              );
          final LocalHabitRepository corruptRepo = LocalHabitRepository(
            storage: corruptStorage,
            clock: () => now,
          );
          addTearDown(corruptRepo.dispose);

          final Result<HabitStoreSnapshot> corruptLoad = await corruptRepo
              .load();
          check(corruptLoad).isA<Error<HabitStoreSnapshot>>();
          check(corruptRepo.snapshot.value.health)
              .isA<StorageHealthCorrupted>();
          check(corruptStorage.rawEntries[kHabitsStorageKey])
              .equals(corruptRaw);
        }
      },
    );

    test(
      'persists dh_v1_skips with atomic mutual exclusivity, zero-loss upgrade, '
      'empty key deletion, zero-write date rollover, validation guards, '
      'scrubbing on archive/delete/unscheduled edit, and 200-habit capacity',
      () async {
        // 2026-06-15 is Monday (ISO weekday 1).
        DateTime currentClock = DateTime(2026, 6, 15, 9, 0);
        const LocalDate mon = LocalDate(year: 2026, month: 6, day: 15);
        const LocalDate sun = LocalDate(year: 2026, month: 6, day: 14);
        const LocalDate tue = LocalDate(year: 2026, month: 6, day: 16);

        final FakeLocalStorageService storage = FakeLocalStorageService(
          clock: () => currentClock,
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: storage,
          clock: () => currentClock,
        );
        addTearDown(repo.dispose);

        // Zero-loss upgrade: missing dh_v1_skips loads empty with zero disk write.
        check(await repo.load()).isA<Ok<HabitStoreSnapshot>>();
        check(repo.snapshot.value.skippedDate).isNull;
        check(repo.snapshot.value.skippedHabitIds).isEmpty;
        check(storage.rawEntries.containsKey(kSkipsStorageKey)).isFalse;

        final Habit daily = (await repo.createHabit(
          const HabitDraft(title: 'Morning walk'),
        ) as Ok<Habit>).value;
        final Habit monOnly = (await repo.createHabit(
          HabitDraft(
            title: 'Monday planning',
            schedule: HabitSchedule.specificWeekdays(const <int>[1]),
          ),
        ) as Ok<Habit>).value;
        final Habit tueOnly = (await repo.createHabit(
          HabitDraft(
            title: 'Tuesday gym',
            schedule: HabitSchedule.specificWeekdays(const <int>[2]),
          ),
        ) as Ok<Habit>).value;
        final Habit toArchive = (await repo.createHabit(
          const HabitDraft(title: 'Archive me'),
        ) as Ok<Habit>).value;
        final Habit toDelete = (await repo.createHabit(
          const HabitDraft(title: 'Delete me'),
        ) as Ok<Habit>).value;

        // Validation guards: past date, future date, unscheduled habit, archived habit.
        for (final LocalDate badDate in const <LocalDate>[sun, tue]) {
          final Result<HabitTodayStatus> res = await repo.setHabitDayStatus(
            habitId: daily.id,
            date: badDate,
            status: HabitTodayStatus.skipped,
          );
          check(res)
              .isA<Error<HabitTodayStatus>>()
              .has('error', (Error<HabitTodayStatus> e) => e.error)
              .isA<AppException>()
              .has('code', (AppException ex) => ex.code)
              .equals(DomainErrorCode.validationSkipDateNotToday);
        }
        final Result<HabitTodayStatus> unscheduledSkip = await repo
            .setHabitDayStatus(
              habitId: tueOnly.id,
              date: mon,
              status: HabitTodayStatus.skipped,
            );
        check(unscheduledSkip)
            .isA<Error<HabitTodayStatus>>()
            .has('error', (Error<HabitTodayStatus> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.habitUnscheduledSkipDisallowed);

        // Full cycle: pending -> skipped -> completed -> skipped -> pending.
        check(
          await repo.setHabitDayStatus(
            habitId: daily.id,
            date: mon,
            status: HabitTodayStatus.skipped,
          ),
        ).isA<Ok<HabitTodayStatus>>();
        check(repo.snapshot.value.statusOn(daily.id, mon))
            .equals(HabitTodayStatus.skipped);
        check(repo.snapshot.value.isSkippedOn(daily.id, mon)).isTrue;
        check(repo.snapshot.value.isCompleted(daily.id, mon)).isFalse;
        check(storage.rawEntries.containsKey(kSkipsStorageKey)).isTrue;
        check(storage.rawEntries.containsKey('dh_v1_completions_2026_06'))
            .isFalse;

        // Idempotent second skip returns Ok(skipped).
        check(
          await repo.setHabitDayStatus(
            habitId: daily.id,
            date: mon,
            status: HabitTodayStatus.skipped,
          ),
        ).isA<Ok<HabitTodayStatus>>();

        // setCompletion(..., isCompleted: true) atomically clears skip & deletes empty key.
        check(
          await repo.setCompletion(
            habitId: daily.id,
            date: mon,
            isCompleted: true,
          ),
        ).isA<Ok<bool>>();
        check(repo.snapshot.value.statusOn(daily.id, mon))
            .equals(HabitTodayStatus.completed);
        check(repo.snapshot.value.isSkippedOn(daily.id, mon)).isFalse;
        check(storage.rawEntries.containsKey(kSkipsStorageKey)).isFalse;
        check(storage.rawEntries.containsKey('dh_v1_completions_2026_06'))
            .isTrue;

        // completed -> skipped clears completion shard and writes dh_v1_skips.
        check(
          await repo.setHabitDayStatus(
            habitId: daily.id,
            date: mon,
            status: HabitTodayStatus.skipped,
          ),
        ).isA<Ok<HabitTodayStatus>>();
        check(repo.snapshot.value.statusOn(daily.id, mon))
            .equals(HabitTodayStatus.skipped);
        check(repo.snapshot.value.isCompleted(daily.id, mon)).isFalse;
        check(storage.rawEntries.containsKey(kSkipsStorageKey)).isTrue;
        check(storage.rawEntries.containsKey('dh_v1_completions_2026_06'))
            .isFalse;

        // skipped -> pending deletes empty dh_v1_skips.
        check(
          await repo.setHabitDayStatus(
            habitId: daily.id,
            date: mon,
            status: HabitTodayStatus.pending,
          ),
        ).isA<Ok<HabitTodayStatus>>();
        check(repo.snapshot.value.statusOn(daily.id, mon))
            .equals(HabitTodayStatus.pending);
        check(storage.rawEntries.containsKey(kSkipsStorageKey)).isFalse;

        // Scrubbing on archiveHabit, deleteHabit, and updateHabit (unscheduled today).
        for (final Habit h in <Habit>[monOnly, toArchive, toDelete]) {
          check(
            await repo.setHabitDayStatus(
              habitId: h.id,
              date: mon,
              status: HabitTodayStatus.skipped,
            ),
          ).isA<Ok<HabitTodayStatus>>();
        }
        check(repo.snapshot.value.skippedHabitIdsOn(mon))
            .deepEquals(<String>{monOnly.id, toArchive.id, toDelete.id});

        // Archiving scrubs toArchive; skipping archived habit is rejected.
        check(await repo.archiveHabit(toArchive.id)).isA<Ok<Habit>>();
        check(repo.snapshot.value.isSkippedOn(toArchive.id, mon)).isFalse;
        final Result<HabitTodayStatus> archivedSkip = await repo
            .setHabitDayStatus(
              habitId: toArchive.id,
              date: mon,
              status: HabitTodayStatus.skipped,
            );
        check(archivedSkip)
            .isA<Error<HabitTodayStatus>>()
            .has('error', (Error<HabitTodayStatus> e) => e.error)
            .isA<AppException>()
            .has('code', (AppException ex) => ex.code)
            .equals(DomainErrorCode.habitArchivedCompletionDisallowed);

        // Deleting scrubs toDelete.
        check(await repo.deleteHabit(toDelete.id)).isA<Ok<void>>();
        check(repo.snapshot.value.isSkippedOn(toDelete.id, mon)).isFalse;

        // Editing monOnly to Tuesday-only scrubs it from Monday skips.
        check(
          await repo.updateHabit(
            habitId: monOnly.id,
            draft: HabitDraft(
              title: monOnly.title,
              schedule: HabitSchedule.specificWeekdays(const <int>[2]),
            ),
          ),
        ).isA<Ok<Habit>>();
        check(repo.snapshot.value.isSkippedOn(monOnly.id, mon)).isFalse;
        check(storage.rawEntries.containsKey(kSkipsStorageKey)).isFalse;

        // Write failure on dh_v1_skips aborts without removing existing completion.
        check(
          await repo.setCompletion(
            habitId: daily.id,
            date: mon,
            isCompleted: true,
          ),
        ).isA<Ok<bool>>();
        storage.shouldFailWrites = true;
        final Result<HabitTodayStatus> failedSkip = await repo
            .setHabitDayStatus(
              habitId: daily.id,
              date: mon,
              status: HabitTodayStatus.skipped,
            );
        storage.shouldFailWrites = false;
        check(failedSkip).isA<Error<HabitTodayStatus>>();
        check(repo.snapshot.value.isCompleted(daily.id, mon)).isTrue;
        check(repo.snapshot.value.isSkippedOn(daily.id, mon)).isFalse;

        // Date rollover & backward clock skew auto-expiry (zero write on read).
        check(
          await repo.setHabitDayStatus(
            habitId: daily.id,
            date: mon,
            status: HabitTodayStatus.skipped,
          ),
        ).isA<Ok<HabitTodayStatus>>();
        final String rawBeforeRollover = storage.rawEntries[kSkipsStorageKey]!;

        // Advance to Tuesday; fresh repository reads empty skip set for Tuesday
        // without rewriting dh_v1_skips on disk.
        currentClock = DateTime(2026, 6, 16, 8, 0);
        final LocalHabitRepository nextDayRepo = LocalHabitRepository(
          storage: storage,
          clock: () => currentClock,
        );
        addTearDown(nextDayRepo.dispose);
        check(await nextDayRepo.load()).isA<Ok<HabitStoreSnapshot>>();
        check(nextDayRepo.snapshot.value.skippedHabitIdsOn(tue)).isEmpty;
        check(nextDayRepo.snapshot.value.isSkippedOn(daily.id, tue)).isFalse;
        check(storage.rawEntries[kSkipsStorageKey]).equals(rawBeforeRollover);

        // Next skip on Tuesday replaces Monday's stale IDs cleanly.
        check(
          await nextDayRepo.setHabitDayStatus(
            habitId: tueOnly.id,
            date: tue,
            status: HabitTodayStatus.skipped,
          ),
        ).isA<Ok<HabitTodayStatus>>();
        check(nextDayRepo.snapshot.value.skippedDate).equals(tue);
        check(nextDayRepo.snapshot.value.skippedHabitIdsOn(tue))
            .deepEquals(<String>{tueOnly.id});

        // Defensive read precedence on HabitStoreSnapshot: completed wins over skipped.
        final HabitStoreSnapshot overlapSnapshot = HabitStoreSnapshot(
          health: const StorageHealthReady(),
          habits: <Habit>[daily],
          completionsByDate: <LocalDate, Set<String>>{
            tue: <String>{daily.id},
          },
          settings: const HabitSettings.defaults(),
          skippedDate: tue,
          skippedHabitIds: <String>{daily.id, tueOnly.id},
        );
        check(overlapSnapshot.isSkippedOn(daily.id, tue)).isFalse;
        check(overlapSnapshot.statusOn(daily.id, tue))
            .equals(HabitTodayStatus.completed);
        check(overlapSnapshot.skippedHabitIdsOn(tue))
            .deepEquals(<String>{tueOnly.id});
      },
    );

    test('supports 200 skipped habit IDs well below 512 KiB and FakeHabitRepository '
        'mirrors skip validation, mutual exclusivity, and scrubbing', () async {
      final DateTime now = DateTime(2026, 6, 15, 9, 0);
      const LocalDate today = LocalDate(year: 2026, month: 6, day: 15);
      final FakeLocalStorageService storage = FakeLocalStorageService(
        clock: () => now,
      );
      final LocalHabitRepository repo = LocalHabitRepository(
        storage: storage,
        clock: () => now,
      );
      addTearDown(repo.dispose);
      check(await repo.load()).isA<Ok<HabitStoreSnapshot>>();

      for (int i = 0; i < 200; i++) {
        final Habit h = (await repo.createHabit(
          HabitDraft(title: 'Habit $i'),
        ) as Ok<Habit>).value;
        check(
          await repo.setHabitDayStatus(
            habitId: h.id,
            date: today,
            status: HabitTodayStatus.skipped,
          ),
        ).isA<Ok<HabitTodayStatus>>();
      }
      check(repo.snapshot.value.skippedHabitIdsOn(today).length).equals(200);
      final String encoded = storage.rawEntries[kSkipsStorageKey]!;
      check(utf8.encode(encoded).length).isLessThan(16 * 1024);

      // Verify FakeHabitRepository mirrors exact behavior.
      final FakeHabitRepository fake = FakeHabitRepository(
        initialHabits: <Habit>[
          repo.snapshot.value.habits.first,
          repo.snapshot.value.habits[1].copyWith(
            schedule: HabitSchedule.specificWeekdays(const <int>[2]),
          ),
        ],
        initialSkippedDate: today,
        initialSkippedHabitIds: <String>{repo.snapshot.value.habits.first.id},
        clock: () => now,
      );
      addTearDown(fake.dispose);
      final String firstId = repo.snapshot.value.habits.first.id;
      final String secondId = repo.snapshot.value.habits[1].id;
      check(fake.snapshot.value.isSkippedOn(firstId, today)).isTrue;
      check(
        await fake.setHabitDayStatus(
          habitId: secondId,
          date: today,
          status: HabitTodayStatus.skipped,
        ),
      ).isA<Error<HabitTodayStatus>>();
      check(
        await fake.setCompletion(
          habitId: firstId,
          date: today,
          isCompleted: true,
        ),
      ).isA<Ok<bool>>();
      check(fake.snapshot.value.isSkippedOn(firstId, today)).isFalse;
      check(
        await fake.setHabitDayStatus(
          habitId: firstId,
          date: today,
          status: HabitTodayStatus.skipped,
        ),
      ).isA<Ok<HabitTodayStatus>>();
      check(fake.snapshot.value.isCompleted(firstId, today)).isFalse;
      check(await fake.archiveHabit(firstId)).isA<Ok<Habit>>();
      check(fake.snapshot.value.isSkippedOn(firstId, today)).isFalse;
    });

    test(
      'persists and clears HabitSettings.endOfDayReminder, migrates legacy v1 '
      'settings cleanly, and rejects invalid reminder hours/minutes',
      () async {
        final DateTime now = DateTime.utc(2026, 6, 15, 9, 0);

        // 1. Legacy v1 settings omitting endOfDayReminder load with null.
        final FakeLocalStorageService legacyStorage = FakeLocalStorageService(
          clock: () => now,
          initialRaw: const <String, String>{
            kSettingsStorageKey:
                '{"schemaVersion":1,"updatedAtIso":"2026-06-15T08:00:00.000Z",'
                '"payload":{"lastKnownTimezone":"America/New_York",'
                '"notificationsPermissionPrompted":true}}',
          },
        );
        final LocalHabitRepository repo = LocalHabitRepository(
          storage: legacyStorage,
          clock: () => now,
        );
        addTearDown(repo.dispose);
        check(await repo.load()).isA<Ok<HabitStoreSnapshot>>();
        check(repo.snapshot.value.settings.endOfDayReminder).isNull;

        // copyWith preserves when omitted and clears when null is passed.
        const HabitSettings enabledSettings = HabitSettings(
          lastKnownTimezone: 'America/New_York',
          notificationsPermissionPrompted: true,
          endOfDayReminder: HabitReminder(hour: 20, minute: 30),
        );
        check(enabledSettings.copyWith(themeMode: AppThemeMode.dark))
            .has('endOfDayReminder', (HabitSettings s) => s.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 30));
        check(enabledSettings.copyWith(endOfDayReminder: null))
            .has('endOfDayReminder', (HabitSettings s) => s.endOfDayReminder)
            .isNull;

        // 2. Save enabled endOfDayReminder and reload in fresh repo.
        check(await repo.updateSettings(enabledSettings))
            .isA<Ok<HabitSettings>>()
            .has('value', (Ok<HabitSettings> r) => r.value.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 30));

        final LocalHabitRepository reloaded = LocalHabitRepository(
          storage: legacyStorage,
          clock: () => now,
        );
        addTearDown(reloaded.dispose);
        check(await reloaded.load()).isA<Ok<HabitStoreSnapshot>>();
        check(reloaded.snapshot.value.settings.endOfDayReminder)
            .equals(const HabitReminder(hour: 20, minute: 30));

        // 3. Clear back to null and verify persistence across reload.
        check(
          await reloaded.updateSettings(
            enabledSettings.copyWith(endOfDayReminder: null),
          ),
        ).isA<Ok<HabitSettings>>();
        final LocalHabitRepository reloadedCleared = LocalHabitRepository(
          storage: legacyStorage,
          clock: () => now,
        );
        addTearDown(reloadedCleared.dispose);
        check(await reloadedCleared.load()).isA<Ok<HabitStoreSnapshot>>();
        check(reloadedCleared.snapshot.value.settings.endOfDayReminder).isNull;

        // 4. Reject out-of-range hour/minute in both LocalHabitRepository and
        // FakeHabitRepository.
        final FakeHabitRepository fakeRepo = FakeHabitRepository(
          clock: () => now,
        );
        addTearDown(fakeRepo.dispose);

        for (final HabitReminder invalidReminder in const <HabitReminder>[
          HabitReminder(hour: -1, minute: 0),
          HabitReminder(hour: 24, minute: 0),
          HabitReminder(hour: 20, minute: -1),
          HabitReminder(hour: 20, minute: 60),
        ]) {
          final HabitSettings invalidSettings = HabitSettings(
            endOfDayReminder: invalidReminder,
          );
          check(await reloadedCleared.updateSettings(invalidSettings))
              .isA<Error<HabitSettings>>()
              .has('error', (Error<HabitSettings> e) => e.error)
              .isA<AppException>()
              .has('code', (AppException ex) => ex.code)
              .equals(DomainErrorCode.storageWriteFailed);

          check(await fakeRepo.updateSettings(invalidSettings))
              .isA<Error<HabitSettings>>()
              .has('error', (Error<HabitSettings> e) => e.error)
              .isA<AppException>()
              .has('code', (AppException ex) => ex.code)
              .equals(DomainErrorCode.storageWriteFailed);
        }
      },
    );
  });
}
