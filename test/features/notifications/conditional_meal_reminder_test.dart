import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/conditional_meal_reminder_copy.dart';
import 'package:body_intelligence_log/app/services/progress_history_csv.dart';
import 'package:body_intelligence_log/app/services/progress_history_transfer.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/diary_meal_slots_repository.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_nutrition_snapshot_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/notifications/domain/conditional_meal_reminder.dart';
import 'package:body_intelligence_log/features/notifications/domain/notification_delivery_preferences.dart';
import 'package:body_intelligence_log/features/notifications/services/meal_reminder_preferences.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tz_data.initializeTimeZones);

  test('all supported languages have the conditional settings copy', () {
    for (final tag in BilLocalePolicy.productionTags) {
      for (final field in ConditionalMealReminderText.values) {
        expect(field.resolve(tag), isNotEmpty, reason: tag);
        if (tag != 'en') {
          expect(field.resolve(tag), isNot(field.resolve('en')), reason: tag);
        }
      }
    }
  });

  MealReminderRule breakfast(int hour, [int minute = 0]) => MealReminderRule(
    slot: MealReminderSlot.breakfast,
    hour: hour,
    minute: minute,
    enabled: true,
  );

  test('uses the saved diary day and excludes a logged or retired slot', () {
    final zone = tz.getLocation('Asia/Amman');
    final plan = planMealReminders(
      now: tz.TZDateTime(zone, 2026, 12, 3, 0, 30),
      phoneZone: zone,
      diaryPolicy: DiaryDayPolicy.custom(zoneId: zone.name, cutoffMinutes: 240),
      delivery: const NotificationDeliveryPreferences(),
      rules: [breakfast(2)],
      loggedOrRetired: const {(dayKey: '2026-12-02', mealSlotId: 'breakfast')},
    );
    expect(plan.first.eligibility.dayKey, '2026-12-03');
    expect(plan.first.deliveryAt.day, 4);
    expect(plan.map((row) => row.eligibility).toSet(), hasLength(plan.length));
  });

  test(
    'defers within the intended diary day and skips expired or overnight eligibility',
    () {
      final zone = tz.getLocation('Asia/Amman');
      final now = tz.TZDateTime(zone, 2026, 12, 3, 6, 5);
      const preference = NotificationDeliveryPreferences(
        quietHoursEnabled: true,
      );
      final early = planMealReminders(
        now: now,
        phoneZone: zone,
        diaryPolicy: const DiaryDayPolicy.calendar(),
        delivery: preference,
        rules: [breakfast(6, 30)],
        loggedOrRetired: const {},
      );
      expect(early.first.deliveryAt, tz.TZDateTime(zone, 2026, 12, 3, 7));
      final expired = planMealReminders(
        now: tz.TZDateTime(zone, 2026, 12, 3, 7, 1),
        phoneZone: zone,
        diaryPolicy: const DiaryDayPolicy.calendar(),
        delivery: preference,
        rules: [breakfast(6)],
        loggedOrRetired: const {},
      );
      expect(expired.first.eligibility.dayKey, '2026-12-04');
      final late = planMealReminders(
        now: now,
        phoneZone: zone,
        diaryPolicy: const DiaryDayPolicy.calendar(),
        delivery: preference,
        rules: [breakfast(23)],
        loggedOrRetired: const {},
      );
      expect(late, isEmpty);
    },
  );

  test(
    'never repeats a fall-back slot and handles the spring gap in local wall time',
    () {
      final zone = tz.getLocation('America/New_York');
      List<MealReminderOccurrence> plan(DateTime now, MealReminderRule rule) =>
          planMealReminders(
            now: now,
            phoneZone: zone,
            diaryPolicy: const DiaryDayPolicy.calendar(),
            delivery: const NotificationDeliveryPreferences(),
            rules: [rule],
            loggedOrRetired: const {},
          );
      final spring = plan(tz.TZDateTime(zone, 2026, 3, 8), breakfast(2, 30));
      expect(spring.first.deliveryAt, tz.TZDateTime(zone, 2026, 3, 8, 3));
      expect(spring[1].deliveryAt, tz.TZDateTime(zone, 2026, 3, 9, 2, 30));
      final fall = plan(tz.TZDateTime(zone, 2026, 11, 1), breakfast(1, 30));
      expect(
        fall.where((one) => one.eligibility.dayKey == '2026-11-01'),
        hasLength(1),
      );
      final traveled = planMealReminders(
        now: DateTime.utc(2026, 11, 1, 12),
        phoneZone: tz.getLocation('Asia/Amman'),
        diaryPolicy: const DiaryDayPolicy.calendar(),
        delivery: const NotificationDeliveryPreferences(),
        rules: [breakfast(16)],
        loggedOrRetired: const {
          (dayKey: '2026-11-01', mealSlotId: 'breakfast'),
        },
      );
      expect(traveled.first.eligibility.dayKey, '2026-11-02');
    },
  );

  test(
    'only a committed non-deleted food satisfies an owner diary slot',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'reminders-test',
      );
      final other = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'other-test',
      );
      addTearDown(other.close);
      addTearDown(db.close);
      final repo = MealRepository(db);
      const key = '2026-12-03';
      final day = DateTime(2026, 12, 3, 12);
      final meal = await repo.createMeal(
        date: day,
        name: 'Afternoon',
        type: 'lunch',
        occurredAt: DateTime.utc(2026, 12, 4, 3),
      );
      final slots = StreamIterator(repo.watchRecordedMealSlots({key}));
      addTearDown(slots.cancel);
      expect(await slots.moveNext(), isTrue);
      expect(slots.current, isEmpty);
      final food = await FoodRepository(db).addFood(
        name: 'Sample food',
        category: 'custom',
        servingSize: 100,
        servingUnit: 'g',
        calories: 120,
        carbs: 12,
        protein: 3,
        fats: 4,
      );
      await repo.addMealItem(mealId: meal, foodId: food, quantity: 1);
      expect(await slots.moveNext(), isTrue);
      expect(slots.current, {(dayKey: key, mealSlotId: 'lunch')});
      expect(await repo.watchRecordedMealSlots({'2026-12-04'}).first, isEmpty);
      expect(
        await MealRepository(other).watchRecordedMealSlots({key}).first,
        isEmpty,
      );
      await (db.delete(
        db.mealItems,
      )..where((row) => row.mealId.equals(meal))).go();
      expect(await slots.moveNext(), isTrue);
      expect(slots.current, isEmpty);
      await slots.cancel();
    },
  );

  test(
    'owner preferences preserve slot identity and do not write after retirement',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'rules-test',
      );
      addTearDown(db.close);
      final preferences = PreferencesRepository(db);
      final store = MealReminderPreferences(preferences);
      expect(
        MealReminderPreferences.decode(null).every((rule) => !rule.enabled),
        isTrue,
      );
      await store.save(breakfast(8, 45), isCurrent: () => true);
      await expectLater(
        store.save(breakfast(7), isCurrent: () => false),
        throwsStateError,
      );
      final rules = MealReminderPreferences.decode(
        await preferences.get(MealReminderPreferences.key),
      );
      expect(rules.first.slot, MealReminderSlot.breakfast);
      expect(rules.first.hour, 8);
      expect(rules.first.minute, 45);
      expect(rules.first.enabled, isTrue);
      expect(rules.skip(1).every((rule) => !rule.enabled), isTrue);
    },
  );

  test('portable import and undo revalidate the committed meal slot', () async {
    const dayKey = '2026-12-03';
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'reminder-import-fixture',
    );
    addTearDown(db.close);
    final watchedSlots = StreamIterator(
      MealRepository(db).watchRecordedMealSlots({dayKey}),
    );
    addTearDown(watchedSlots.cancel);
    expect(await watchedSlots.moveNext(), isTrue);
    expect(watchedSlots.current, isEmpty);

    final document = ProgressHistoryCsv.decode(
      utf8.encode(
        'summarySchema,mealUuid,dayKey,mealDateUtc,mealType,itemCount,'
        'caloriesKcal,proteinG,carbohydratesG,fatG\n'
        'bil-meal-summary-v1,975c089a-d08e-452d-8078-ffdc8637ee4d,'
        '$dayKey,2026-12-02T23:45:00Z,breakfast,1,230,21,24,6\n',
      ),
    );
    final transfer = ProgressHistoryTransfer(db, isCurrent: () => true);
    final preview = await transfer.preview(document);
    expect(
      await MealRepository(db).watchRecordedMealSlots({dayKey}).first,
      isEmpty,
    );
    expect((await transfer.commit(preview)).imported, 1);
    expect(await watchedSlots.moveNext(), isTrue);
    expect(watchedSlots.current, {(dayKey: dayKey, mealSlotId: 'breakfast')});
    final undo = (await transfer.pendingUndo())!;
    expect((await transfer.undo(undo.id)).removed, 1);
    expect(await watchedSlots.moveNext(), isTrue);
    expect(watchedSlots.current, isEmpty);
  });

  test(
    'a renamed custom slot keeps its reminder and committed-food eligibility',
    () async {
      const dayKey = '2026-12-03';
      final day = DateTime(2026, 12, 3);
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'custom-meal-reminder',
      );
      addTearDown(db.close);
      final preferences = PreferencesRepository(db);
      final slots = DiaryMealSlotsRepository(preferences);
      await slots.add('Before training', isCurrent: () => true);
      final id = (await slots.get()).last.id;
      final rule = MealReminderRule(
        slot: MealReminderSlot.forId(id)!,
        hour: 10,
        minute: 15,
        enabled: true,
      );
      await MealReminderPreferences(
        preferences,
      ).save(rule, isCurrent: () => true);
      await slots.rename(id, 'After training', isCurrent: () => true);
      final rules = MealReminderPreferences.decode(
        await preferences.get(MealReminderPreferences.key),
      );
      expect(rules.where((value) => value.enabled).single.mealSlotId, id);
      final zone = tz.getLocation('Asia/Amman');
      List<MealReminderOccurrence> plan(
        Set<MealReminderEligibility> recorded,
      ) => planMealReminders(
        now: tz.TZDateTime(zone, 2026, 12, 3, 8),
        phoneZone: zone,
        diaryPolicy: const DiaryDayPolicy.calendar(),
        delivery: const NotificationDeliveryPreferences(),
        rules: rules,
        loggedOrRetired: recorded,
      );
      final mealRepository = MealRepository(db);
      final recorded = StreamIterator(
        mealRepository.watchRecordedMealSlots({dayKey}),
      );
      addTearDown(recorded.cancel);
      expect(await recorded.moveNext(), isTrue);
      expect(plan(recorded.current).first.eligibility, (
        dayKey: dayKey,
        mealSlotId: id,
      ));
      final food = await FoodRepository(db).addFood(
        name: 'Training food',
        category: 'test',
        calories: 100,
        protein: 4,
        carbs: 12,
        fats: 2,
        servingSize: 100,
        servingUnit: 'g',
      );
      final item = await mealRepository.addReviewedFoodAtomically(
        date: day,
        mealType: id,
        foodId: food,
        quantity: 100,
        quantityInGrams: true,
      );
      expect(await recorded.moveNext(), isTrue);
      expect(plan(recorded.current).first.eligibility.dayKey, '2026-12-04');
      await mealRepository.deleteMealItem(item.id);
      expect(await recorded.moveNext(), isTrue);
      expect(plan(recorded.current).first.eligibility.dayKey, dayKey);
      await slots.setArchived(id, true, isCurrent: () => true);
      expect(
        MealReminderPreferences.forActiveSlots(
          await slots.get(),
          rules,
        ).where((rule) => rule.mealSlotId == id),
        isEmpty,
      );
    },
  );

  test(
    'peer meal restore and tombstone invalidate the receiving slot',
    () async {
      const owner = 'reminder-restore-fixture';
      const dayKey = '2026-12-03';
      final sender = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      final receiver = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      for (final db in [sender, receiver]) {
        addTearDown(db.close);
        await LocalDataAccountBoundary(db).bindAuthenticatedOwner(owner);
      }
      final source = CloudNutritionSnapshotCodec(
        sender,
        ownerId: owner,
        ownerIsCurrent: () => true,
      );
      final target = CloudNutritionSnapshotCodec(
        receiver,
        ownerId: owner,
        ownerIsCurrent: () => true,
      );
      final watchedSlots = StreamIterator(
        MealRepository(receiver).watchRecordedMealSlots({dayKey}),
      );
      addTearDown(watchedSlots.cancel);
      expect(await watchedSlots.moveNext(), isTrue);
      expect(watchedSlots.current, isEmpty);

      final sourceMeals = MealRepository(sender);
      final food = await FoodRepository(sender).addFood(
        name: 'Synthetic food',
        category: 'custom',
        servingSize: 100,
        servingUnit: 'g',
        calories: 120,
        carbs: 12,
        protein: 3,
        fats: 4,
      );
      final mealId = await sourceMeals.createMeal(
        date: DateTime(2026, 12, 3),
        name: 'Renamed breakfast',
        type: 'breakfast',
        occurredAt: DateTime.utc(2026, 12, 4, 2),
      );
      await sourceMeals.addMealItem(mealId: mealId, foodId: food, quantity: 1);
      Future<CloudNutritionSnapshot> mealSnapshot() async =>
          (await source.capture(
            scopes: {'nutrition'},
          )).singleWhere((row) => row.type == 'meal');
      await target.apply(await mealSnapshot());
      expect(await watchedSlots.moveNext(), isTrue);
      expect(watchedSlots.current, {(dayKey: dayKey, mealSlotId: 'breakfast')});
      await sourceMeals.deleteMealCascade(mealId);
      final deleted = await mealSnapshot();
      expect(deleted.deleted, isTrue);
      await target.apply(deleted);
      expect(await watchedSlots.moveNext(), isTrue);
      expect(watchedSlots.current, isEmpty);
    },
  );
}
