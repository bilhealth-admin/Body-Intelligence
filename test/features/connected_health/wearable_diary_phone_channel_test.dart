import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/nutrition_goal_schedule_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_phone.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_protocol.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('bil/wearable_diary');
const _peer = 'native-watch';
const _watch = 'd2f095d0-c018-4f4e-95e3-d5fb9a1aaae8';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'native inbox survives lost acknowledgments and rejects an old pair after account change',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final accounts = StreamController<WearableDiaryVisit?>.broadcast(
        sync: true,
      );
      final a = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'a',
      );
      final b = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'b',
      );
      WearableDiaryVisit visit = (owner: 'a', session: 'session-a');
      final inbox = <Map<String, String>>[];
      final replies = <Map<String, Object?>>[];
      final acknowledged = <String>[];

      void request(Map<String, Object> payload) {
        inbox.add({
          'peer': _peer,
          'body': jsonEncode({'v': 1, 'watchId': _watch, ...payload}),
        });
      }

      var acceptReply = false;
      var hasPaidAccess = true;
      final binary =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      binary.setMockMethodCallHandler(_channel, (call) async {
        switch (call.method) {
          case 'available':
            return true;
          case 'drain':
            return List.of(inbox);
          case 'reply':
            final argument = call.arguments as Map;
            expect(argument['peer'], _peer);
            replies.add(
              (jsonDecode(argument['body'] as String) as Map)
                  .cast<String, Object?>(),
            );
            return acceptReply;
          case 'acknowledge':
            final argument = call.arguments as Map;
            expect(argument['peer'], _peer);
            final id = argument['id'] as String;
            acknowledged.add(id);
            inbox.removeWhere(
              (item) => (jsonDecode(item['body']!) as Map)['id'] == id,
            );
            return true;
        }
        fail('Unexpected native action: ${call.method}');
      });
      final phone = WearableDiaryPhone(
        () => visit,
        () => visit.owner == 'a' ? a : b,
        (_) async => const DiaryDayPolicy.calendar(),
        visitChanges: accounts.stream,
        defaultGoal: () => const NutritionGoalTarget(
          calories: 2100,
          carbsPercent: 50,
          proteinPercent: 25,
          fatPercent: 25,
        ),
        verifiedAccess: (owner) => owner == 'a' && hasPaidAccess
            ? SubscriptionState(
                plan: CommercePlan.premium,
                entitlements: const {},
                authority: EntitlementAuthority.verifiedServer,
                isPurchasable: false,
                canRestorePurchases: false,
                currentPeriodEndsAt: DateTime.now().add(
                  const Duration(hours: 2),
                ),
              )
            : null,
      );
      addTearDown(() async {
        phone.dispose();
        binary.setMockMethodCallHandler(_channel, null);
        await accounts.close();
        await a.close();
        await b.close();
      });
      await phone.attachNativeTransport();

      expect(phone.openPairingWindow(), isTrue);
      const pairId = '5bcc9519-0d01-458c-8c92-c564d5fdf9a4';
      request({
        'type': 'pair',
        'id': pairId,
        'occurredAtMs': DateTime.now().millisecondsSinceEpoch,
      });
      await phone.drain();
      expect(replies.last['status'], 'paired');
      expect(acknowledged, isEmpty);
      final epoch = replies.last['epoch']! as String;

      acceptReply = true;
      await phone.drain();
      final paired = replies.last;
      expect(paired['status'], 'paired');
      expect(paired['epoch'], epoch);
      expect(paired.containsKey('nutrition'), isFalse);
      expect(paired.containsKey('quickCalorieV'), isFalse);
      expect(acknowledged, [pairId]);
      expect(inbox, isEmpty);

      const refresh = {'type': 'refresh', 'nutritionV': 1, 'quickCalorieV': 1};
      request({
        ...refresh,
        'id': '44a4f270-e986-4bc8-bee6-b6dfd5755279',
        'epoch': epoch,
      });
      await phone.drain();
      expect(replies.last['status'], 'ready');
      expect(replies.last['quickCalorieV'], 1);
      final metrics = replies.last['nutrition']! as Map;
      expect(metrics['remainingKcal'], 2100);
      expect(metrics['proteinGrams'], 0);

      hasPaidAccess = false;
      request({
        ...refresh,
        'id': '6c270ed7-334d-4eef-98f0-401946f245a1',
        'epoch': epoch,
      });
      await phone.drain();
      final freeMetrics = replies.last['nutrition']! as Map;
      expect(freeMetrics['remainingKcal'], 2100);
      expect(
        freeMetrics.keys,
        unorderedEquals(['expiresAtMs', 'remainingKcal']),
      );

      final dayKey = paired['dayKey']! as String;
      final capturedAt = DateTime.now().millisecondsSinceEpoch
          .clamp(
            paired['dayStartsAtMs']! as int,
            (paired['dayEndsAtMs']! as int) - 1,
          )
          .toInt();
      final water = <String, Object>{
        'type': 'water',
        'id': '1aaf0b6f-bd52-4b33-b12d-f73a1f87efbb',
        'epoch': paired['epoch']!,
        'dayTicket': paired['dayTicket']!,
        'dayKey': dayKey,
        'amountMl': 250,
        'occurredAtMs': capturedAt,
      };
      acceptReply = false;
      request(water);
      await phone.drain();
      expect(replies.last['status'], 'stored');
      expect(replies.last.containsKey('waterMl'), isFalse);
      expect(replies.last.containsKey('nutrition'), isFalse);
      expect(inbox, hasLength(1));
      expect(
        await WaterRepository(a).totalForDay(wearableCivilDate(dayKey)!),
        250,
      );

      acceptReply = true;
      await phone.drain();
      expect(replies.last['status'], 'stored');
      expect(acknowledged.last, water['id']);
      expect(
        await WaterRepository(a).totalForDay(wearableCivilDate(dayKey)!),
        250,
      );

      final calories = <String, Object>{
        'type': 'calories',
        'id': '291a0044-98fb-4159-b0f5-7ef23d7be621',
        'epoch': epoch,
        'dayTicket': paired['dayTicket']!,
        'dayKey': dayKey,
        'amountKcal': 450,
        'mealType': 'lunch',
        'occurredAtMs': capturedAt,
      };
      acceptReply = false;
      request(calories);
      await phone.drain();
      expect(
        replies.last.keys,
        unorderedEquals(['v', 'id', 'watchId', 'status']),
      );
      expect(replies.last['status'], 'stored');
      expect(inbox, hasLength(1));

      acceptReply = true;
      await phone.drain();
      final aLedger = await DailyLogRepository(
        a,
      ).readLedger(wearableCivilDate(dayKey)!);
      expect(aLedger.calories, 450);
      expect(aLedger.protein, isNull);
      expect(aLedger.carbohydrates, isNull);
      expect(aLedger.fat, isNull);
      expect(acknowledged.last, calories['id']);

      final day = wearableCivilDate(dayKey)!;
      final foodId = await a
          .into(a.foods)
          .insert(
            FoodsCompanion.insert(
              name: 'Plain oats',
              calories: 240,
              protein: 8,
              carbs: 40,
              fats: 5,
            ),
          );
      final previousDiaryDay = DateTime(day.year, day.month, day.day - 1);
      final source = await MealRepository(a).addReviewedFoodAtomically(
        date: previousDiaryDay,
        mealType: 'breakfast',
        foodId: foodId,
        quantity: 50,
        quantityInGrams: true,
      );
      expect(replies.last.containsKey('familiarFoods'), isFalse);
      request({
        'type': 'refresh',
        'familiarFoodV': 1,
        'id': 'cd9a7b70-8d63-4af7-b969-a986204e28d9',
        'epoch': epoch,
      });
      await phone.drain();
      final familiar = replies.last['familiarFoods']! as Map;
      final offers = familiar['items']! as List;
      expect(offers, hasLength(1));
      final choice = offers.single as Map;
      expect(choice['name'], 'Plain oats');
      expect(choice['quantity'], 50);
      expect(choice['caloriesKcal'], 120);
      expect(
        choice.keys,
        unorderedEquals([
          'name',
          'quantity',
          'unit',
          'caloriesKcal',
          'offerTicket',
        ]),
      );

      final food = <String, Object>{
        'type': 'food',
        'id': '363f5f27-2572-4f7d-870b-e91782bc0f46',
        'epoch': epoch,
        'dayTicket': replies.last['dayTicket']!,
        'dayKey': dayKey,
        'mealType': 'dinner',
        'offerTicket': choice['offerTicket']!,
        'occurredAtMs': capturedAt,
      };
      request({...food, 'id': water['id']!});
      await phone.drain();
      expect(replies.last['reason'], 'operation_conflict');

      acceptReply = false;
      request(food);
      await phone.drain();
      expect(replies.last['status'], 'stored');
      expect(replies.last.containsKey('familiarFoods'), isFalse);
      await MealRepository(a).deleteMealItem(source.id);
      acceptReply = true;
      await phone.drain();
      expect(replies.last['status'], 'stored');
      expect((await DailyLogRepository(a).readLedger(day)).calories, 570);

      request({...food, 'id': 'c9ac5449-3b23-4295-a421-d60805303cdd'});
      await phone.drain();
      expect(replies.last['reason'], 'food_changed');
      expect((await DailyLogRepository(a).readLedger(day)).calories, 570);

      visit = (owner: 'b', session: 'session-b');
      accounts.add(visit);
      request({...calories, 'id': '0526165c-e939-4dcb-b795-423223023287'});
      await phone.drain();
      expect(replies.last['status'], 'rejected');
      expect(replies.last['reason'], 'pairing_required');
      expect(replies.last.containsKey('dayTicket'), isFalse);
      expect(replies.last.containsKey('nutrition'), isFalse);
      expect(
        await WaterRepository(a).totalForDay(wearableCivilDate(dayKey)!),
        250,
      );
      expect(
        await WaterRepository(b).totalForDay(wearableCivilDate(dayKey)!),
        0,
      );
      expect(
        (await DailyLogRepository(
          b,
        ).readLedger(wearableCivilDate(dayKey)!)).calories,
        isNull,
      );
    },
  );
}
