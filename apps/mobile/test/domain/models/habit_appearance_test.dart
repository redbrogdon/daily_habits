import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:daily_habits/data/services/local_storage_service.dart';
import 'package:daily_habits/domain/models/habit.dart';
import 'package:daily_habits/domain/models/habit_appearance.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _legacyHabitJson({
  String id = 'hab_legacy_1',
  String title = 'Morning walk',
  String note = 'Around the block',
  bool includeIcon = false,
  bool includeColor = false,
  Object? iconValue,
  Object? colorValue,
  bool includeLegacyTimeOfDay = false,
}) {
  final Map<String, Object?> map = <String, Object?>{
    'id': id,
    'title': title,
    'note': note,
    'schedule': const <String, Object?>{
      'frequency': 'daily',
      'weekdays': <int>[],
    },
    'reminder': const <String, Object?>{'hour': 8, 'minute': 0},
    'sortOrder': 0,
    'isArchived': false,
    'createdAtIso': '2026-06-01T08:00:00.000Z',
    'updatedAtIso': '2026-06-01T08:00:00.000Z',
    'archivedAtIso': null,
  };
  if (includeIcon) {
    map['icon'] = iconValue;
  }
  if (includeColor) {
    map['color'] = colorValue;
  }
  if (includeLegacyTimeOfDay) {
    map['timeOfDay'] = 'morning';
  }
  return map;
}

void main() {
  group('HabitIcon & HabitColor enums', () {
    test(
      'define 12 unique lowercase HabitIcon storageKeys with strict parsing',
      () {
        check(HabitIcon.values.length).equals(12);
        check(HabitIcon.defaultValue).equals(HabitIcon.general);

        final Set<String> keys = <String>{};
        for (final HabitIcon icon in HabitIcon.values) {
          check(icon.storageKey).isNotEmpty;
          check(icon.storageKey).equals(icon.storageKey.toLowerCase());
          check(keys.add(icon.storageKey)).isTrue;
          check(HabitIcon.tryFromStorageKey(icon.storageKey)).equals(icon);
          check(HabitIcon.fromStorageKey(icon.storageKey)).equals(icon);
        }

        for (final String bad in const <String>[
          '',
          'General',
          'DIET',
          ' diet',
          'diet ',
          'star',
          'icon_999',
        ]) {
          check(HabitIcon.tryFromStorageKey(bad)).isNull;
          check(() => HabitIcon.fromStorageKey(bad)).throws<FormatException>();
        }
      },
    );

    test(
      'define 10 unique lowercase HabitColor storageKeys with strict parsing',
      () {
        check(HabitColor.values.length).equals(10);
        check(HabitColor.defaultValue).equals(HabitColor.pine);

        final Set<String> keys = <String>{};
        for (final HabitColor color in HabitColor.values) {
          check(color.storageKey).isNotEmpty;
          check(color.storageKey).equals(color.storageKey.toLowerCase());
          check(keys.add(color.storageKey)).isTrue;
          check(HabitColor.tryFromStorageKey(color.storageKey)).equals(color);
          check(HabitColor.fromStorageKey(color.storageKey)).equals(color);
        }

        for (final String bad in const <String>[
          '',
          'Pine',
          'OCEAN',
          ' pine',
          'pine ',
          'rainbow',
          '#2A5D52',
        ]) {
          check(HabitColor.tryFromStorageKey(bad)).isNull;
          check(() => HabitColor.fromStorageKey(bad)).throws<FormatException>();
        }
      },
    );
  });

  group('Habit appearance JSON serialization & equality', () {
    test('toJson always emits all 12 canonical keys and omits timeOfDay', () {
      final Habit habit = Habit(
        id: 'hab_1',
        title: 'Take medication',
        note: 'With breakfast',
        icon: HabitIcon.medication,
        color: HabitColor.rose,
        schedule: const HabitSchedule.daily(),
        reminder: const HabitReminder(hour: 8, minute: 30),
        sortOrder: 0,
        isArchived: false,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
        archivedAt: null,
      );

      final Map<String, Object?> encoded = habit.toJson();
      check(encoded.keys.toSet()).deepEquals(<String>{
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
      check(encoded['icon']).equals('medication');
      check(encoded['color']).equals('rose');
      check(encoded.containsKey('timeOfDay')).isFalse;

      final Habit roundTripped = Habit.fromJson(encoded);
      check(roundTripped).equals(habit);
    });

    test('decodes legacy v1 payloads omitting icon, color, or both (including '
        'legacy timeOfDay) to canonical defaults', () {
      final Habit neitherKey = Habit.fromJson(_legacyHabitJson());
      check(neitherKey.icon).equals(HabitIcon.general);
      check(neitherKey.color).equals(HabitColor.pine);

      final Habit iconOnly = Habit.fromJson(
        _legacyHabitJson(includeIcon: true, iconValue: 'walk'),
      );
      check(iconOnly.icon).equals(HabitIcon.walk);
      check(iconOnly.color).equals(HabitColor.pine);

      final Habit colorOnly = Habit.fromJson(
        _legacyHabitJson(includeColor: true, colorValue: 'ocean'),
      );
      check(colorOnly.icon).equals(HabitIcon.general);
      check(colorOnly.color).equals(HabitColor.ocean);

      final Habit legacyWithTimeOfDay = Habit.fromJson(
        _legacyHabitJson(includeLegacyTimeOfDay: true),
      );
      check(legacyWithTimeOfDay.icon).equals(HabitIcon.general);
      check(legacyWithTimeOfDay.color).equals(HabitColor.pine);
      check(legacyWithTimeOfDay.toJson().containsKey('timeOfDay')).isFalse;
    });

    test('rejects explicit null, non-String, wrong-case, padded, or unknown '
        'icon/color values with FormatException', () {
      final List<Object?> invalidValues = <Object?>[
        null,
        123,
        true,
        <Object?>['diet'],
        <String, Object?>{'key': 'diet'},
        '',
        'Pine',
        'Diet',
        ' diet',
        'pine ',
        'rainbow',
        'icon_999',
      ];

      for (final Object? bad in invalidValues) {
        check(
          () => Habit.fromJson(
            _legacyHabitJson(includeIcon: true, iconValue: bad),
          ),
        ).throws<FormatException>();
        check(
          () => Habit.fromJson(
            _legacyHabitJson(includeColor: true, colorValue: bad),
          ),
        ).throws<FormatException>();
      }
    });

    test('equality, hashCode, and copyWith distinguish icon and color', () {
      final Habit base = Habit(
        id: 'hab_eq',
        title: 'Read 10 pages',
        note: '',
        icon: HabitIcon.reading,
        color: HabitColor.indigo,
        schedule: const HabitSchedule.daily(),
        reminder: null,
        sortOrder: 0,
        isArchived: false,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
        updatedAt: DateTime.utc(2026, 6, 1, 8, 0),
        archivedAt: null,
      );

      final Habit same = base.copyWith();
      check(same).equals(base);
      check(same.hashCode).equals(base.hashCode);

      final Habit differentIcon = base.copyWith(icon: HabitIcon.sleep);
      check(differentIcon.icon).equals(HabitIcon.sleep);
      check(differentIcon.color).equals(HabitColor.indigo);
      check(differentIcon == base).isFalse;

      final Habit differentColor = base.copyWith(color: HabitColor.amber);
      check(differentColor.icon).equals(HabitIcon.reading);
      check(differentColor.color).equals(HabitColor.amber);
      check(differentColor == base).isFalse;
    });

    test('worst-case 200 habits with longest appearance keys stay well under '
        '512 KiB storage safety cap', () {
      final DateTime now = DateTime.utc(2026, 12, 4, 18, 0);
      final List<Map<String, Object?>> habitsJson =
          List<Map<String, Object?>>.generate(200, (int i) {
            return Habit(
              id: 'hab_m4k2p8q1_${i.toString().padLeft(4, '0')}',
              title: 'T' * 80,
              note: 'N' * 240,
              icon: HabitIcon.mindfulness,
              color: HabitColor.terracotta,
              schedule: HabitSchedule.specificWeekdays(const <int>[
                1,
                2,
                3,
                4,
                5,
                6,
                7,
              ]),
              reminder: const HabitReminder(hour: 21, minute: 45),
              sortOrder: i,
              isArchived: false,
              createdAt: now,
              updatedAt: now,
              archivedAt: null,
            ).toJson();
          });

      final String encoded = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'updatedAtIso': now.toIso8601String(),
        'payload': <String, Object?>{'habits': habitsJson},
      });
      final int byteLength = utf8.encode(encoded).length;
      // Worst-case 200 max-length habits (~128 KiB) stay ~4x under the 512 KiB
      // storage safety cap.
      check(byteLength).isLessThan(kDefaultMaxStorageEntryBytes ~/ 2);
    });
  });
}
