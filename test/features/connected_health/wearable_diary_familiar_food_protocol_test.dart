import 'dart:convert';

import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a food choice is scoped to the exact paired epoch, day and capture deadline',
    () {
      final now = DateTime(2026, 12, 3, 22);
      final day = const DiaryDayPolicy.calendar().resolve(occurredAt: now);
      const watch = '324c3221-f171-4ee1-b330-54d759319568';
      WearableDiaryRequest? parse(Map<String, Object> fields) =>
          WearableDiaryRequest.parse(
            jsonEncode({'v': 1, 'watchId': watch, ...fields}),
          );
      final approved = parse({
        'type': 'pair',
        'id': '324c3221-f171-4ee1-b330-54d759319567',
        'occurredAtMs': now.millisecondsSinceEpoch,
        'familiarFoodV': 1,
      })!;
      final pair = WearableDiaryPair.create(
        owner: 'a',
        peer: 'watch-one',
        request: approved,
      );
      final other = WearableDiaryPair.create(
        owner: 'b',
        peer: 'watch-two',
        request: approved,
      );
      final expires = now.add(const Duration(minutes: 2));
      final stamp = 'a' * 64;
      final offer = pair.issueFoodOffer(
        day: day,
        itemId: 17,
        stamp: stamp,
        expires: expires,
      );
      final fields = <String, Object>{
        'type': 'food',
        'id': '324c3221-f171-4ee1-b330-54d759319569',
        'epoch': pair.epoch,
        'dayTicket': pair.issueDayTicket(day),
        'dayKey': day.dayKey,
        'occurredAtMs': now.millisecondsSinceEpoch,
        'mealType': 'dinner',
        'offerTicket': offer,
      };
      final request = parse(fields)!;
      expect(pair.acceptsDay(request), isTrue);
      expect(pair.foodOfferFor(request), (itemId: 17, stamp: stamp));
      expect(other.foodOfferFor(request), isNull);
      expect(
        pair.foodOfferFor(parse({...fields, 'offerTicket': 'forged.offer'})!),
        isNull,
      );
      expect(
        pair.foodOfferFor(parse({...fields, 'dayKey': '2026-12-04'})!),
        isNull,
      );
      expect(
        pair.foodOfferFor(
          parse({...fields, 'occurredAtMs': expires.millisecondsSinceEpoch})!,
        ),
        isNull,
      );
      expect(parse({...fields, 'familiarFoodV': 1}), isNull);
      expect(parse({...fields, 'amountMl': 250}), isNull);
      expect(parse({...fields, 'amountKcal': 100}), isNull);
    },
  );
}
