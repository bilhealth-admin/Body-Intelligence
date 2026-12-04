import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/app/services/local_recovery_service.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/stored_printed_label_nutrition.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/data/repositories/user_profile_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late AppDatabase database;
  late Directory recoveryDirectory;

  setUp(() async {
    database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'fixture-recovery-owner-a',
    );
    recoveryDirectory = await Directory.systemTemp.createTemp(
      'bil-recovery-test-',
    );
  });

  tearDown(() async {
    await database.close();
    if (recoveryDirectory.existsSync()) {
      await recoveryDirectory.delete(recursive: true);
    }
  });

  Future<void> seedUser() async {
    await UserProfileRepository(database).save(
      gender: 'male',
      age: 34,
      height: 181,
      currentWeight: 94,
      targetWeight: 85,
      activityLevel: 'moderate',
      exercises: true,
    );
    await PreferencesRepository(database).set('displayName', 'Kadem');
    await PreferencesRepository(database).set('forceOnboarding', 'false');
  }

  const newColumns = [
    ('daily_logs', 'final_printed_label_net_json'),
    ('foods', 'printed_label_nutrition_json'),
    ('meal_items', 'printed_label_nutrition_json'),
  ];

  File archive() {
    final scope = database.localStorageScope;
    return File(
      path.join(
        recoveryDirectory.path,
        'recovery',
        'bil_local_recovery_v1_$scope.sqlite',
      ),
    );
  }

  LocalRecoveryService recoveryService() => LocalRecoveryService(
    database,
    directoryResolver: () async => recoveryDirectory,
  );

  void editArchive(void Function(Database archive) edit) {
    final sqlite = sqlite3.open(archive().path);
    try {
      edit(sqlite);
    } finally {
      sqlite.close();
    }
  }

  void changeArchiveToV23(Database sqlite) {
    for (final (table, column) in newColumns) {
      sqlite.execute('ALTER TABLE $table DROP COLUMN $column');
    }
    sqlite.execute('ALTER TABLE bil_recovery_metadata DROP COLUMN owner_scope');
    sqlite.execute('UPDATE bil_recovery_metadata SET schema_version = 23');
    sqlite.execute('PRAGMA user_version = 23');
  }

  Future<({String food, String item, String closedDay})> seedMeal() async {
    final date = DateTime(2026, 11, 27, 12, 14);
    const day = '2026-11-27';
    final label = ConfirmedPrintedLabelNutrition(
      printedBasis: ProductLabelBasis.per100Grams,
      netCarbohydratesGrams: 4.5,
      preparationState: 'as sold',
    );
    final foodLabel = StoredPrintedLabelNutrition.encodeFood(
      label,
      quantity: 100,
      unit: 'g',
      revision: 7,
    )!;
    final itemLabel = label.encodeForStorage();
    final foodId = await database
        .into(database.foods)
        .insert(
          FoodsCompanion.insert(
            name: 'Fixture label food',
            calories: 130,
            protein: 5,
            carbs: 20,
            fats: 3,
            isCustom: const Value(true),
            revision: const Value(7),
            printedLabelNutritionJson: Value(foodLabel),
          ),
        );
    final mealId = await database
        .into(database.meals)
        .insert(MealsCompanion.insert(date: date, dayKey: day));
    await database
        .into(database.mealItems)
        .insert(
          MealItemsCompanion.insert(
            mealId: mealId,
            foodId: foodId,
            quantity: const Value(50),
            foodSourceSnapshot: const Value('fixture-local'),
            printedLabelNutritionJson: Value(itemLabel),
          ),
        );
    final logId = await database
        .into(database.dailyLogs)
        .insert(
          DailyLogsCompanion.insert(
            date: date,
            dayKey: day,
            lifecycleState: const Value('closed'),
            closedAt: Value(date),
            finalFiber: const Value(4.2),
          ),
        );
    final log = await database.select(database.dailyLogs).getSingle();
    final closedDay = StoredPrintedLabelNutrition.freezeDayNet(
      log,
      database.localStorageScope,
      2.25,
    );
    await (database.update(database.dailyLogs)
          ..where((row) => row.id.equals(logId)))
        .write(DailyLogsCompanion(finalPrintedLabelNetJson: Value(closedDay)));
    return (food: foodLabel, item: itemLabel, closedDay: closedDay);
  }

  test(
    'v24 restores v23 SQLite rows and defaults only the new fields',
    () async {
      await seedMeal();
      final preferences = PreferencesRepository(database);
      await preferences.set(
        LocalDataAccountBoundary.ownerPreferenceKey,
        database.localOwnerId!,
      );
      final service = recoveryService();
      await service.resetWithRecovery();
      editArchive(changeArchiveToV23);

      expect(await service.hasValidSnapshot(), isTrue);
      await service.restore();
      final food = await database.select(database.foods).getSingle();
      final item = await database.select(database.mealItems).getSingle();
      final log = await database.select(database.dailyLogs).getSingle();
      expect(food.name, 'Fixture label food');
      expect(food.revision, 7);
      expect(item.foodId, food.id);
      expect(item.quantity, 50);
      expect(item.foodSourceSnapshot, 'fixture-local');
      expect(log.lifecycleState, 'closed');
      expect(log.finalFiber, 4.2);
      expect(food.printedLabelNutritionJson, isNull);
      expect(item.printedLabelNutritionJson, isNull);
      expect(log.finalPrintedLabelNetJson, isNull);
      expect(
        await preferences.get(LocalDataAccountBoundary.ownerPreferenceKey),
        database.localOwnerId,
      );
    },
  );

  test(
    'v24 restore preserves new data regardless of physical column order',
    () async {
      final labels = await seedMeal();
      final service = recoveryService();
      await service.resetWithRecovery();

      // An upgraded v24 database appends the columns physically, unlike a fresh
      // Drift database, which declares them among existing fields.
      editArchive((sqlite) {
        final data = [
          ('daily_logs', 'final_printed_label_net_json', labels.closedDay),
          ('foods', 'printed_label_nutrition_json', labels.food),
          ('meal_items', 'printed_label_nutrition_json', labels.item),
        ];
        for (final (table, column, value) in data) {
          sqlite.execute('ALTER TABLE $table DROP COLUMN $column');
          sqlite.execute('ALTER TABLE $table ADD COLUMN $column TEXT');
          sqlite.execute('UPDATE $table SET $column = ?', [value]);
        }
      });

      expect(await service.hasValidSnapshot(), isTrue);
      await service.restore();
      final food = await database.select(database.foods).getSingle();
      final item = await database.select(database.mealItems).getSingle();
      final log = await database.select(database.dailyLogs).getSingle();
      expect(food.printedLabelNutritionJson, labels.food);
      expect(item.printedLabelNutritionJson, labels.item);
      expect(log.finalPrintedLabelNetJson, labels.closedDay);
      expect(food.revision, 7);
      expect(
        StoredPrintedLabelNutrition.readClosedDayNet(
          log,
          database.localStorageScope,
        ),
        2.25,
      );

      final exporter = LocalDataLifecycleService(database);
      final json =
          jsonDecode(await exporter.exportJson(displayUnits: 'metric')) as Map;
      expect(json['foods'].single['printedLabelNutritionJson'], labels.food);
      expect(
        json['mealItems'].single['printedLabelNutritionJson'],
        labels.item,
      );
      expect(
        json['dailyLogs'].single['finalPrintedLabelNetJson'],
        labels.closedDay,
      );
      final csv = (await exporter.exportCsvFiles())['BIL-meal-nutrition.csv']!;
      expect(
        csv.split('\r\n').first,
        endsWith(
          '"loggedAt","printedLabelNutritionJson","carbohydrateBasis",'
          '"carbohydratesExcludingFiberG","printedPolyolsG",'
          '"netCarbohydratesG","netCarbohydrateSource"',
        ),
      );
      expect(csv, contains(labels.item.replaceAll('"', '""')));
    },
  );

  for (final (name, damage) in <(String, void Function(Database))>[
    (
      'future schema',
      (sqlite) {
        sqlite.execute('UPDATE bil_recovery_metadata SET schema_version = 25');
        sqlite.execute('PRAGMA user_version = 25');
      },
    ),
    (
      'version mismatch',
      (sqlite) {
        sqlite.execute('PRAGMA user_version = 23');
      },
    ),
    (
      'missing common v23 field',
      (sqlite) {
        changeArchiveToV23(sqlite);
        sqlite.execute(
          'ALTER TABLE meal_items DROP COLUMN food_source_snapshot',
        );
      },
    ),
    (
      'another v24 archive scope',
      (sqlite) {
        sqlite.execute(
          "UPDATE bil_recovery_metadata SET owner_scope = 'different-scope'",
        );
      },
    ),
    (
      'another v23 bound owner',
      (sqlite) {
        changeArchiveToV23(sqlite);
        sqlite.execute(
          'INSERT INTO preferences (key, value, updated_at) VALUES (?, ?, ?)',
          [
            LocalDataAccountBoundary.ownerPreferenceKey,
            'fixture-recovery-owner-b',
            1764240000,
          ],
        );
      },
    ),
  ]) {
    test('rejects $name without changing current owner data', () async {
      await seedUser();
      await seedMeal();
      final service = recoveryService();
      await service.createSnapshot();
      editArchive(damage);
      final preferences = PreferencesRepository(database);
      await preferences.set('displayName', 'Current local profile');

      expect(await service.hasValidSnapshot(), isFalse);
      await expectLater(
        service.restore(),
        throwsA(isA<RecoverySnapshotException>()),
      );
      expect(await preferences.get('displayName'), 'Current local profile');
      expect(await database.select(database.mealItems).get(), hasLength(1));
    });
  }

  test(
    'reset creates a valid snapshot and restore returns local data',
    () async {
      await seedUser();
      await database
          .into(database.bodyMeasurementEntries)
          .insert(
            BodyMeasurementEntriesCompanion.insert(
              dayKey: '2026-11-27',
              waistCm: const Value(82.5),
            ),
          );
      final service = recoveryService();

      await service.resetWithRecovery();
      expect(await database.select(database.userProfile).get(), isEmpty);
      expect(
        await database.select(database.bodyMeasurementEntries).get(),
        isEmpty,
      );
      expect(await service.hasValidSnapshot(), isTrue);

      await service.restore();
      final profile = await database.select(database.userProfile).getSingle();
      expect(profile.currentWeight, 94);
      final measurement = await database
          .select(database.bodyMeasurementEntries)
          .getSingle();
      expect(measurement.dayKey, '2026-11-27');
      expect(measurement.waistCm, 82.5);
      expect(await PreferencesRepository(database).get('displayName'), 'Kadem');
      expect(
        await PreferencesRepository(database).get('forceOnboarding'),
        'false',
      );
    },
  );

  test('snapshot failure never clears existing local data', () async {
    await seedUser();
    final service = LocalRecoveryService(
      database,
      directoryResolver: () async => throw FileSystemException('blocked'),
    );

    await expectLater(service.resetWithRecovery(), throwsA(isA<Exception>()));
    expect(await database.select(database.userProfile).get(), hasLength(1));
  });

  test('invalid snapshot is rejected without changing current data', () async {
    await seedUser();
    final file = archive();
    await file.parent.create();
    await file.writeAsString('not a database');
    final service = recoveryService();

    expect(await service.hasValidSnapshot(), isFalse);
    await expectLater(service.restore(), throwsA(isA<Exception>()));
    expect(await database.select(database.userProfile).get(), hasLength(1));
  });
}
