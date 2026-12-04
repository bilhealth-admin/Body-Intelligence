import '../../../../data/database/app_database.dart';
import '../../../../data/repositories/daily_log_repository.dart';
import '../../../../data/repositories/meal_repository.dart';
import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/water_repository.dart';
import 'wearable_diary_protocol.dart';

enum WearableDiaryEntryResult {
  stored,
  ownerChanged,
  idConflict,
  diaryClosed,
  foodChanged,
}

final class _WearableDiaryOwnerChanged implements Exception {
  const _WearableDiaryOwnerChanged();
}

final class WearableDiaryEntryRepository {
  WearableDiaryEntryRepository(this._database);

  final AppDatabase _database;

  /// Commit the diary entry and operation receipt in the same transaction.
  Future<WearableDiaryEntryResult> record(
    WearableDiaryRequest request, {
    required String ownerId,
    required bool Function() isCurrent,
    WearableFoodOffer? food,
  }) async {
    void requireCurrentVisit() {
      if (_database.localOwnerId != ownerId || !isCurrent()) {
        throw const _WearableDiaryOwnerChanged();
      }
    }

    const writeActions = {
      WearableDiaryAction.water,
      WearableDiaryAction.calories,
      WearableDiaryAction.food,
    };
    if (!writeActions.contains(request.action) ||
        ((request.action == WearableDiaryAction.food) != (food != null))) {
      throw ArgumentError.value(request.action, 'action');
    }
    final date = wearableCivilDate(request.dayKey)!;
    final receipts = PreferencesRepository(_database);
    String key(WearableDiaryAction action) =>
        'wearable.diary.${action.name}.v1.${request.id}';
    final receiptKey = key(request.action);
    final fingerprint = request.fingerprint;
    try {
      return await _database.transaction(() async {
        requireCurrentVisit();
        String? previous = await receipts.get(receiptKey);
        for (final action in writeActions) {
          if (previous != null) break;
          if (action != request.action) {
            previous = await receipts.get(key(action));
          }
        }
        requireCurrentVisit();
        if (previous != null) {
          return previous == fingerprint
              ? WearableDiaryEntryResult.stored
              : WearableDiaryEntryResult.idConflict;
        }
        final log = await DailyLogRepository(_database).getForDay(date);
        requireCurrentVisit();
        if (log?.lifecycleState == 'closed' || log?.closedAt != null) {
          return WearableDiaryEntryResult.diaryClosed;
        }
        if (request.action == WearableDiaryAction.water) {
          await WaterRepository(_database).add(
            occurredAt: request.instant!,
            diaryDate: date,
            amountMl: request.amountMl!,
          );
        } else if (food != null) {
          final copied = await MealRepository(_database)
              .repeatFamiliarDiaryPortion(
                sourceItemId: food.itemId,
                expectedStamp: food.stamp,
                date: date,
                occurredAt: request.instant!.toLocal(),
                destinationMealType: request.mealType!,
              );
          requireCurrentVisit();
          if (!copied) return WearableDiaryEntryResult.foodChanged;
        } else {
          await MealRepository(_database).addQuickMacroEntry(
            date: date,
            mealType: request.mealType!,
            calories: request.amountKcal!.toDouble(),
            protein: 0,
            carbohydrates: 0,
            fat: 0,
            caloriesKnown: true,
            proteinKnown: false,
            carbohydratesKnown: false,
            fatKnown: false,
            occurredAt: request.instant!.toLocal(),
          );
        }
        requireCurrentVisit();
        await receipts.set(receiptKey, fingerprint);
        requireCurrentVisit();
        return WearableDiaryEntryResult.stored;
      });
    } on _WearableDiaryOwnerChanged {
      return WearableDiaryEntryResult.ownerChanged;
    }
  }
}
