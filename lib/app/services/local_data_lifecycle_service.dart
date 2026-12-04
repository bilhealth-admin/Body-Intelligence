import 'dart:convert';

import '../../data/database/app_database.dart';
import '../../data/database/database_scope.dart';
import '../../data/database/date_keys.dart';
import '../../data/database/meal_food_evidence.dart';
import '../../data/repositories/daily_log_repository.dart';
import '../../features/daily_log/domain/diary_meal_slot.dart';
import '../../features/nutrition/domain/unified_food.dart';
import '../analytics/bil_local_launch_qa_store.dart';
import 'portable_workout_record.dart';

class LocalDataLifecycleService {
  const LocalDataLifecycleService(this.database);

  final AppDatabase database;

  Future<String> exportJson({required String displayUnits}) async {
    final profile = await database
        .select(database.userProfile)
        .getSingleOrNull();
    final tables = <String, Future<List<dynamic>>>{
      'goals': database.select(database.goals).get(),
      'planSettings': database.select(database.planSettings).get(),
      'weights': database.select(database.weightEntries).get(),
      'bodyMeasurements': database
          .select(database.bodyMeasurementEntries)
          .get(),
      'dailyLogs': database.select(database.dailyLogs).get(),
      'foods': database.select(database.foods).get(),
      'favorites': database.select(database.favorites).get(),
      'recentFoods': database.select(database.recentFoods).get(),
      'meals': database.select(database.meals).get(),
      'mealItems': database.select(database.mealItems).get(),
      'waterEntries': database.select(database.waterEntries).get(),
      'lifeContext': database.select(database.lifeContextEntries).get(),
      'decisionMemory': database.select(database.decisionMemories).get(),
      'decisionOutcomeTransitions': database
          .select(database.decisionOutcomeTransitions)
          .get(),
      'personalExperiments': database
          .select(database.personalExperiments)
          .get(),
      'challenges': database.select(database.challenges).get(),
      'preferences':
          (database.select(database.preferences)..where(
                (row) => row.key.isNotValue(BilLocalLaunchQaStore.storageKey),
              ))
              .get(),
    };
    final resolved = <String, Object?>{};
    for (final entry in tables.entries) {
      final rows = await entry.value;
      resolved[entry.key] = [
        for (final row in rows)
          if (row is WeightEntry)
            row.toJson()..remove('progressPhotoPath')
          else
            (row as dynamic).toJson() as Map<String, dynamic>,
      ];
    }
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'BIL local export v3',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'schemaVersion': database.schemaVersion,
      'canonicalUnits': const {
        'weight': 'kg',
        'height': 'cm',
        'water': 'ml',
        'nutrientMass': 'g or mg as identified by field',
      },
      'selectedDisplayUnits': displayUnits,
      'profile': profile?.toJson(),
      ...resolved,
    });
  }

  /// Produces the three portable CSV datasets promised by the export screen.
  /// Item values come from local evidence. Closed nutrition rows carry the
  /// authoritative day net separately from the meal-item observations.
  Future<Map<String, String>> exportCsvFiles({
    DateTime? from,
    DateTime? to,
  }) => database.transaction(() async {
    final range = LocalExportDateRange(from: from, to: to);
    final ownerKey = LocalDatabaseScope.keyForOwner(database.localOwnerId);
    final weights = (await database.select(database.weightEntries).get())
        .where((row) => row.deletedAt == null && range.contains(row.date))
        .toList(growable: false);
    final meals = (await database.select(database.meals).get())
        .where(
          (row) => row.deletedAt == null && range.containsDayKey(row.dayKey),
        )
        .toList(growable: false);
    final mealIds = meals.map((row) => row.id).toSet();
    final mealItems = (await database.select(database.mealItems).get())
        .where((row) => row.deletedAt == null && mealIds.contains(row.mealId))
        .toList(growable: false);
    final dailyLogs = (await database.select(database.dailyLogs).get())
        .where((row) => range.containsDayKey(row.dayKey))
        .toList(growable: false);

    return {
      'BIL-progress.csv': _csvForRows(
        weights
            .map(
              (row) => {
                'recordType': 'weight',
                'date': row.date,
                'weightKg': row.weight,
                'measurementContext': row.measurementContext,
                'note': row.note,
              },
            )
            .toList(),
        const ['recordType', 'date', 'weightKg', 'measurementContext', 'note'],
      ),
      'BIL-meal-nutrition.csv': _csvForRows(
        [
          ...meals.map(
            (row) => {
              'recordType': 'meal',
              'date': row.date,
              'mealId': row.id,
              'mealType': row.type,
              'mealName': row.name,
            },
          ),
          for (final row in mealItems) _mealItemCsvRow(row, ownerKey),
          ...await _closedDayNutritionCsvRows(dailyLogs),
        ],
        const [
          'recordType',
          'date',
          'mealId',
          'mealType',
          'mealName',
          'foodId',
          'quantity',
          'calories',
          'proteinG',
          'carbohydratesG',
          'fatG',
          'fiberG',
          'sodiumMg',
          'sugarG',
          'potassiumMg',
          'calciumMg',
          'ironMg',
          'magnesiumMg',
          'phosphorusMg',
          'vitaminCMg',
          'saturatedFatG',
          'polyunsaturatedFatG',
          'monounsaturatedFatG',
          'transFatG',
          'cholesterolMg',
          'vitaminAMcgRae',
          'quantityUnit',
          'foodName',
          'foodEvidenceJson',
          'nutrientEvidenceMask',
          'foodSource',
          'foodVerified',
          'loggedAt',
          'printedLabelNutritionJson',
          'carbohydrateBasis',
          'carbohydratesExcludingFiberG',
          'printedPolyolsG',
          'netCarbohydratesG',
          'netCarbohydrateSource',
        ],
      ),
      'BIL-exercise.csv': _csvForRows(
        dailyLogs
            .map(
              (row) => {
                'recordType': 'dailyExerciseNote',
                'date': row.date,
                'exerciseNotes': row.exerciseNotes,
                'steps': row.steps,
              },
            )
            .toList(),
        const ['recordType', 'date', 'exerciseNotes', 'steps'],
      ),
    };
  });

  Future<List<Map<String, Object?>>> _closedDayNutritionCsvRows(
    List<DailyLog> logs,
  ) async {
    final repository = DailyLogRepository(database);
    final rows = <Map<String, Object?>>[];
    for (final log in logs) {
      if (log.lifecycleState != 'closed' ||
          log.finalPrintedLabelNetJson == null) {
        continue;
      }
      final date = DateTime.tryParse(log.dayKey);
      if (date == null || dayKeyFor(date) != log.dayKey) continue;
      final ledger = await repository.readLedger(date);
      rows.add({
        'recordType': 'closedDayNutrition',
        'date': log.dayKey,
        'netCarbohydratesG': ledger.netCarbohydrates,
        'netCarbohydrateSource': 'closedDaySnapshot',
      });
    }
    return rows;
  }

  Map<String, Object?> _mealItemCsvRow(MealItem row, String ownerKey) {
    final evidence = MealFoodEvidence.read(row, ownerKey: ownerKey);
    final net = evidence.netCarbohydrateObservation();
    return {
      'recordType': 'mealItem',
      'mealId': row.mealId,
      'foodId': row.foodId,
      'quantity': row.quantity,
      'calories': evidence.fullValue(FoodNutrient.calories),
      'proteinG': evidence.fullValue(FoodNutrient.protein),
      'carbohydratesG': evidence.fullValue(FoodNutrient.carbohydrates),
      'fatG': evidence.fullValue(FoodNutrient.fat),
      'fiberG': evidence.fullValue(FoodNutrient.fiber),
      'sodiumMg': evidence.fullValue(FoodNutrient.sodium),
      'sugarG': evidence.fullValue(FoodNutrient.sugar),
      'potassiumMg': evidence.fullValue(FoodNutrient.potassium),
      'calciumMg': evidence.fullValue(FoodNutrient.calcium),
      'ironMg': evidence.fullValue(FoodNutrient.iron),
      'magnesiumMg': evidence.fullValue(FoodNutrient.magnesium),
      'phosphorusMg': evidence.fullValue(FoodNutrient.phosphorus),
      'vitaminCMg': evidence.fullValue(FoodNutrient.vitaminC),
      'saturatedFatG': evidence.fullValue(FoodNutrient.saturatedFat),
      'polyunsaturatedFatG': evidence.fullValue(
        FoodNutrient.polyunsaturatedFat,
      ),
      'monounsaturatedFatG': evidence.fullValue(
        FoodNutrient.monounsaturatedFat,
      ),
      'transFatG': evidence.fullValue(FoodNutrient.transFat),
      'cholesterolMg': evidence.fullValue(FoodNutrient.cholesterol),
      'vitaminAMcgRae': evidence.fullValue(FoodNutrient.vitaminA),
      'quantityUnit': row.servingUnitSnapshot,
      'foodName': evidence.foodName,
      'foodEvidenceJson': row.foodEvidenceJson,
      'nutrientEvidenceMask': row.nutrientEvidenceMask,
      'foodSource': row.foodSourceSnapshot,
      'foodVerified': row.foodVerifiedSnapshot,
      'loggedAt': row.createdAt,
      'printedLabelNutritionJson': row.printedLabelNutritionJson,
      'carbohydrateBasis':
          evidence.confirmedPrintedLabel?.carbohydrateBasis?.name,
      'carbohydratesExcludingFiberG': evidence.carbohydratesExcludingFiber,
      'printedPolyolsG': evidence.printedPolyolsGrams,
      'netCarbohydratesG': net?.grams,
      'netCarbohydrateSource': net?.source.name,
    };
  }

  /// Versions an owner-selected meal summary for data transfer. This is a
  /// record of what BIL knew for the meal, not a food/catalog evidence export.
  Future<String> exportPortableMealSummariesCsv({
    DateTime? from,
    DateTime? to,
  }) => database.transaction(() async {
    final range = LocalExportDateRange(from: from, to: to);
    final firstDay = range.from == null ? null : dayKeyFor(range.from!);
    final lastDay = range.to == null ? null : dayKeyFor(range.to!);
    final ownerKey = LocalDatabaseScope.keyForOwner(database.localOwnerId);
    final meals =
        (await database.select(database.meals).get())
            .where(
              (meal) =>
                  meal.deletedAt == null &&
                  !isCustomDiaryMealSlotId(meal.type) &&
                  (firstDay == null || meal.dayKey.compareTo(firstDay) >= 0) &&
                  (lastDay == null || meal.dayKey.compareTo(lastDay) <= 0),
            )
            .toList()
          ..sort((a, b) {
            final day = a.dayKey.compareTo(b.dayKey);
            return day == 0 ? a.uuid.compareTo(b.uuid) : day;
          });
    final mealIds = meals.map((meal) => meal.id).toSet();
    final recorded = <int, List<MealFoodEvidence>>{};
    if (mealIds.isNotEmpty) {
      for (final item in await database.select(database.mealItems).get()) {
        if (!mealIds.contains(item.mealId) || item.deletedAt != null) continue;
        (recorded[item.mealId] ??= []).add(
          MealFoodEvidence.read(item, ownerKey: ownerKey),
        );
      }
    }
    return _csvForRows(
      [
        for (final meal in meals)
          if (recorded[meal.id] case final items?)
            {
              'summarySchema': 'bil-meal-summary-v1',
              'mealUuid': meal.uuid,
              'dayKey': meal.dayKey,
              'mealDateUtc': meal.date,
              'mealType':
                  const {
                    'breakfast',
                    'lunch',
                    'dinner',
                    'snack',
                  }.contains(meal.type)
                  ? meal.type
                  : 'other',
              'itemCount': items.length,
              'caloriesKcal': _completeMealTotal(items, FoodNutrient.calories),
              'proteinG': _completeMealTotal(items, FoodNutrient.protein),
              'carbohydratesG': _completeMealTotal(
                items,
                FoodNutrient.carbohydrates,
              ),
              'fatG': _completeMealTotal(items, FoodNutrient.fat),
            },
      ],
      const [
        'summarySchema',
        'mealUuid',
        'dayKey',
        'mealDateUtc',
        'mealType',
        'itemCount',
        'caloriesKcal',
        'proteinG',
        'carbohydratesG',
        'fatG',
      ],
    );
  });

  /// Additive opt-in format. Legacy exercise CSV headers and manual-note
  /// semantics remain unchanged; structured occurrences retain their own day.
  Future<String> exportPortableWorkoutsCsv({DateTime? from, DateTime? to}) =>
      database.transaction(() async {
        final range = LocalExportDateRange(from: from, to: to);
        final logs =
            (await database.select(database.dailyLogs).get())
                .where((log) => range.containsDayKey(log.dayKey))
                .toList()
              ..sort((a, b) => a.dayKey.compareTo(b.dayKey));
        return _csvForRows([
          for (final log in logs)
            for (final record in PortableWorkoutRecord.fromNotes(
              dailyLogUuid: log.uuid,
              dayKey: log.dayKey,
              notes: log.exerciseNotes,
            ))
              record.cells,
        ], PortableWorkoutRecord.columns);
      });

  /// Any missing item value means the meal total is unknown. A reported
  /// zero stays zero only when every active item supports that total.
  static double? _completeMealTotal(
    List<MealFoodEvidence> items,
    FoodNutrient nutrient,
  ) {
    var total = 0.0;
    for (final item in items) {
      final value = item.fullValue(nutrient);
      if (value == null || !value.isFinite || value < 0) return null;
      total += value;
    }
    return total.isFinite ? total : null;
  }

  String _csvForRows(List<Map<String, dynamic>> rows, List<String> ordered) {
    String escape(Object? value) {
      final text = value == null
          ? ''
          : value is DateTime
          ? value.toUtc().toIso8601String()
          : '$value';
      return '"${text.replaceAll('"', '""')}"';
    }

    return <String>[
      ordered.map(escape).join(','),
      for (final row in rows)
        ordered.map((header) => escape(row[header])).join(','),
    ].join('\r\n');
  }

  Future<void> clearAll() => database.transaction(() async {
    await database.delete(database.decisionOutcomeTransitions).go();
    await database.delete(database.decisionMemories).go();
    await database.delete(database.lifeContextEntries).go();
    await database.delete(database.personalExperiments).go();
    await database.delete(database.challenges).go();
    await database.delete(database.mealItems).go();
    await database.delete(database.meals).go();
    await database.delete(database.favorites).go();
    await database.delete(database.recentFoods).go();
    await database.delete(database.waterEntries).go();
    await database.delete(database.planSettings).go();
    await database.delete(database.goals).go();
    await database.delete(database.weightEntries).go();
    await database.delete(database.bodyMeasurementEntries).go();
    await database.delete(database.dailyLogs).go();
    await database.delete(database.userProfile).go();
    await database.delete(database.foods).go();
    await database.delete(database.preferences).go();
  });
}

/// Inclusive local-calendar range for owner-requested portable exports.
class LocalExportDateRange {
  LocalExportDateRange({DateTime? from, DateTime? to})
    : from = from == null ? null : DateTime(from.year, from.month, from.day),
      to = to == null
          ? null
          : DateTime(to.year, to.month, to.day, 23, 59, 59, 999) {
    if (this.from != null && this.to != null && this.from!.isAfter(this.to!)) {
      throw ArgumentError('Export start date must not be after end date.');
    }
  }

  final DateTime? from;
  final DateTime? to;

  bool contains(DateTime value) =>
      (from == null || !value.isBefore(from!)) &&
      (to == null || !value.isAfter(to!));

  /// Diary exports select persisted civil days without reassigning event times.
  bool containsDayKey(String value) =>
      (from == null || value.compareTo(dayKeyFor(from!)) >= 0) &&
      (to == null || value.compareTo(dayKeyFor(to!)) <= 0);
}
