import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/diary_meal_slots_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_meal_slot.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'meal-slot-backup-owner';
const _layoutKey = 'diary.mealSlots.v1';
const _first = DiaryCustomMealSlotDefinition(
  id: 'meal_11111111111141118111111111111111',
  name: 'Training meal',
  archived: false,
  legacySlotsBefore: 1,
);
const _archived = DiaryCustomMealSlotDefinition(
  id: 'meal_22222222222242228222222222222222',
  name: 'وجبة مؤرشفة',
  archived: true,
  legacySlotsBefore: 1,
);
const _last = DiaryCustomMealSlotDefinition(
  id: 'meal_33333333333343338333333333333333',
  name: 'Late meal',
  archived: false,
  legacySlotsBefore: 4,
);

void main() {
  test('captures and restores custom layout without legacy settings', () async {
    final source = _database();
    final destination = _database();
    final sourcePrefs = PreferencesRepository(source);
    final destinationPrefs = PreferencesRepository(destination);
    await sourcePrefs.set(
      _layoutKey,
      jsonEncode([
        {'id': 'breakfast'},
        {'id': _first.id, 'name': _first.name},
        {'id': _archived.id, 'name': _archived.name, 'archived': true},
        {'id': 'lunch'},
        {'id': 'dinner'},
        {'id': 'snack'},
        {'id': _last.id, 'name': _last.name},
      ]),
    );
    await sourcePrefs.set('diary.mealName.0', 'Source breakfast');
    await destinationPrefs.set('diary.mealName.0', 'Destination breakfast');
    await destinationPrefs.set('diary.mealName.1', '');
    await destinationPrefs.set(
      _layoutKey,
      jsonEncode([
        {'id': 'dinner', 'archived': true},
        {'id': 'breakfast'},
        {'id': 'snack'},
        {'id': 'lunch'},
      ]),
    );
    final transfer = await _capture(source);
    expect(transfer, equals([_first, _archived, _last]));
    await _apply(destination, transfer, expectedLocal: []);
    final destinationSlots = await DiaryMealSlotsRepository(
      destinationPrefs,
    ).get();
    expect(destinationSlots.map((slot) => slot.id), [
      'dinner',
      _first.id,
      _archived.id,
      'breakfast',
      'snack',
      'lunch',
      _last.id,
    ]);
    expect(destinationSlots.first.archived, isTrue);
    expect(destinationSlots[2].archived, isTrue);
    expect(destinationSlots[3].name, 'Destination breakfast');
    expect(destinationSlots[5].name, '');
    expect(await _capture(destination), equals(transfer));
    final layout = await destinationPrefs.get(_layoutKey);
    await _apply(destination, transfer, expectedLocal: []);
    expect(await destinationPrefs.get(_layoutKey), layout);
  });

  test('rejects a stale preimage and never removes an omitted slot', () async {
    final database = _database();
    await _apply(database, [_first], expectedLocal: []);
    final remote = DiaryCustomMealSlotDefinition(
      id: _first.id,
      name: 'Remote name',
      archived: true,
      legacySlotsBefore: 3,
    );
    await expectLater(
      _apply(database, [remote], expectedLocal: []),
      throwsStateError,
    );
    await expectLater(
      _apply(database, [_last], expectedLocal: [_first]),
      throwsStateError,
    );
    expect(await _capture(database), equals([_first]));
    await _apply(database, [remote, _last], expectedLocal: [_first]);
    expect(await _capture(database), equals([remote, _last]));
  });

  test('rejects duplicate IDs and noncanonical order', () async {
    final database = _database();
    for (final malformed in [
      [_first, _first],
      [_last, _first],
    ]) {
      await expectLater(
        _apply(database, malformed, expectedLocal: []),
        throwsFormatException,
      );
    }
    expect(await _capture(database), isEmpty);
  });

  test('rejects wrong ownership and rolls back on retirement', () async {
    final other = _database(owner: 'different-owner');
    await expectLater(
      _apply(other, [_first], expectedLocal: []),
      throwsStateError,
    );
    await expectLater(_capture(other), throwsStateError);
    final owned = _database();
    var active = true;
    final prefs = _RetiringPreferences(owned, () => active = false);
    final slots = DiaryMealSlotsRepository(prefs);
    await expectLater(
      owned.transaction(
        () => slots.applyCustomSlotsInCurrentTransaction(
          ownerId: _owner,
          ownerIsCurrent: () => active,
          definitions: [_first],
          expectedLocal: [],
        ),
      ),
      throwsStateError,
    );
    expect(await _capture(owned), isEmpty);
    expect(await PreferencesRepository(other).get(_layoutKey), isNull);
  });

  test('does not archive the last active custom slot', () async {
    final database = _database();
    await PreferencesRepository(database).set(
      _layoutKey,
      jsonEncode([
        for (final id in legacyDiaryMealSlotIds) {'id': id, 'archived': true},
        {'id': _last.id, 'name': _last.name},
      ]),
    );
    final incoming = DiaryCustomMealSlotDefinition(
      id: _last.id,
      name: _last.name,
      archived: true,
      legacySlotsBefore: _last.legacySlotsBefore,
    );
    await expectLater(
      _apply(database, [incoming], expectedLocal: [_last]),
      throwsStateError,
    );
    expect(await _capture(database), equals([_last]));
  });
}

AppDatabase _database({String owner = _owner}) {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: owner,
  );
  addTearDown(database.close);
  return database;
}

Future<List<DiaryCustomMealSlotDefinition>> _capture(AppDatabase database) {
  final repository = DiaryMealSlotsRepository(PreferencesRepository(database));
  return database.transaction(
    () => repository.captureCustomSlotsInCurrentTransaction(
      ownerId: _owner,
      ownerIsCurrent: () => true,
    ),
  );
}

Future<void> _apply(
  AppDatabase database,
  List<DiaryCustomMealSlotDefinition> definitions, {
  required List<DiaryCustomMealSlotDefinition> expectedLocal,
}) {
  final repository = DiaryMealSlotsRepository(PreferencesRepository(database));
  return database.transaction(
    () => repository.applyCustomSlotsInCurrentTransaction(
      ownerId: _owner,
      ownerIsCurrent: () => true,
      definitions: definitions,
      expectedLocal: expectedLocal,
    ),
  );
}

final class _RetiringPreferences extends PreferencesRepository {
  _RetiringPreferences(super.database, this.retireOwner);

  final void Function() retireOwner;

  @override
  Future<void> setManyInCurrentTransaction(Map<String, String> values) async {
    await super.setManyInCurrentTransaction(values);
    retireOwner();
  }
}
