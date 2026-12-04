import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/goal_history_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PreferencesRepository preferences;

  setUp(() {
    db = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'report-goal-history-owner',
    );
    preferences = PreferencesRepository(db);
  });
  tearDown(() => db.close());

  Future<List<GoalChange>> allChanges() => GoalHistoryRepository(db)
      .watch(
        first: DateTime(2024),
        last: DateTime.now().add(const Duration(days: 1)),
      )
      .first;

  test(
    'an accepted CAS records one coherent change and no-op stays silent',
    () async {
      await preferences.setMany({
        'goal.calories': '1800',
        'goal.proteinGrams': '70',
      });
      expect(
        await preferences.mutateIfUnchanged(
          expected: {'goal.calories': '1800', 'goal.proteinGrams': '70'},
          set: {'goal.calories': '1900'},
          remove: ['goal.proteinGrams'],
        ),
        isTrue,
      );
      await preferences.set('goal.calories', '1900.0');
      final changes = await allChanges();
      expect(changes, hasLength(2));
      final edit = changes.singleWhere((event) => event.before.isNotEmpty);
      expect(edit.before, {'goal.calories': 1800, 'goal.proteinGrams': 70});
      expect(edit.after, {'goal.calories': 1900});
      expect(edit.dayKey, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    },
  );

  test(
    'rollback and failed CAS leave neither preference nor history',
    () async {
      await preferences.set('goal.fiber', '20');
      await expectLater(
        db.transaction(() async {
          await preferences.setManyInCurrentTransaction({'goal.fiber': '28'});
          throw StateError('simulated rejection');
        }),
        throwsStateError,
      );
      expect(
        await preferences.mutateIfUnchanged(
          expected: {'goal.fiber': '28'},
          set: {'goal.fiber': '29'},
        ),
        isFalse,
      );
      expect(await preferences.get('goal.fiber'), '20');
      expect(await allChanges(), hasLength(1));
    },
  );

  test('a reset backup is dated evidence for the preimage only', () async {
    const before = {'goal.fiber': '28'};
    await db
        .into(db.preferences)
        .insert(PreferencesCompanion.insert(key: 'goal.fiber', value: '26'));
    expect(await allChanges(), isEmpty);
    final millis = DateTime.utc(2024, 2, 29, 23).microsecondsSinceEpoch;
    await preferences.set(
      'goal.backup.v1.$millis',
      jsonEncode({
        'version': 1,
        'reason': 'explicit_restore',
        'values': before,
      }),
    );
    final archived = (await allChanges()).single;
    expect(archived.dayKey, '2024-02-29');
    expect(archived.kind, GoalChangeKind.archivedReset);
    expect(archived.utcOnlyDate, isTrue);
    expect(archived.before, {'goal.fiber': 28});
    expect(archived.after, isEmpty);

    final backup = 'goal.backup.v1.${DateTime.now().microsecondsSinceEpoch}';
    await preferences.mutateIfUnchanged(
      expected: {'goal.fiber': '26'},
      set: {
        backup: jsonEncode({
          'version': 1,
          'reason': 'explicit_restore',
          'values': {'goal.fiber': '26'},
        }),
      },
      remove: ['goal.fiber'],
    );
    final changes = await allChanges();
    expect(changes, hasLength(2));
    expect(
      changes.where((e) => e.kind == GoalChangeKind.archivedReset),
      hasLength(1),
    );
  });

  test(
    'report window is civil and history is private to the database owner',
    () async {
      await db.transaction(
        () =>
            GoalHistoryRepository(
              db,
              clock: () => DateTime.utc(2024, 2, 29, 23),
            ).record(
              GoalChangeKind.weight,
              const {'weightKg': 91},
              const {'weightKg': 88},
            ),
      );
      final other = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'other-report-owner',
      );
      addTearDown(other.close);
      final event = (await allChanges()).single;
      final raw = await preferences.get(event.id);
      await PreferencesRepository(other).set(event.id, raw!);
      final from = DateTime(2024, 2, 29);
      expect(
        await GoalHistoryRepository(other).watch(first: from, last: from).first,
        isEmpty,
      );
      expect(
        await GoalHistoryRepository(db).watch(first: from, last: from).first,
        hasLength(1),
      );
      expect(
        await GoalHistoryRepository(
          db,
        ).watch(first: DateTime(2024, 3), last: DateTime(2024, 3, 31)).first,
        isEmpty,
      );
    },
  );
}
