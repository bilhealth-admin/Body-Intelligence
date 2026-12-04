import 'dart:convert';

import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_controls.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_protocol.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/diary/wearable_diary_entry_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'watch-test-owner';
const _watch = 'd2f095d0-c018-4f4e-95e3-d5fb9a1aaae8';
const _pairId = '5bcc9519-0d01-458c-8c92-c564d5fdf9a4';
const _op = '1aaf0b6f-bd52-4b33-b12d-f73a1f87efbb';

void main() {
  final occurred = DateTime(2026, 12, 3, 23, 57);
  final day = const DiaryDayPolicy.calendar().resolve(occurredAt: occurred);
  final handshake = WearableDiaryRequest.parse(
    jsonEncode({
      'v': 1,
      'type': 'pair',
      'id': _pairId,
      'watchId': _watch,
      'occurredAtMs': occurred.millisecondsSinceEpoch,
    }),
  )!;
  final pair = WearableDiaryPair.create(
    owner: _owner,
    peer: 'native-peer',
    request: handshake,
  );
  final ticket = pair.issueDayTicket(day);
  final wire = <String, Object>{
    'v': 1,
    'type': 'water',
    'id': _op,
    'watchId': _watch,
    'epoch': pair.epoch,
    'dayKey': day.dayKey,
    'amountMl': 250,
    'occurredAtMs': occurred.millisecondsSinceEpoch,
    'dayTicket': ticket,
  };
  WearableDiaryRequest request([Map<String, Object> changes = const {}]) =>
      WearableDiaryRequest.parse(jsonEncode({...wire, ...changes}))!;
  AppDatabase database() {
    final result = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: _owner,
    );
    addTearDown(result.close);
    return result;
  }

  test('pairing copy covers the exact production locales', () {
    expect(
      wearableDiaryPairingCopy.keys.toSet(),
      BilLocalePolicy.productionTags,
    );
  });

  test('invalid dates, presets and malformed envelopes are refused', () {
    for (final changes in <Map<String, Object>>[
      {'amountMl': 251},
      {'dayKey': '2026-02-31'},
      {'v': 2},
      {'dayTicket': ''},
      {'epoch': 'invalid'},
      {'id': '../../../other'},
    ]) {
      expect(
        WearableDiaryRequest.parse(jsonEncode({...wire, ...changes})),
        isNull,
      );
    }
    expect(WearableDiaryRequest.parse('{broken'), isNull);
  });

  test('a restored pair accepts only its unmodified original day window', () {
    final restored = WearableDiaryPair.decode(pair.encode())!;
    expect(restored.acceptsDay(request()), isTrue);
    expect(restored.belongsTo('different-native-peer', request()), isFalse);
    expect(restored.acceptsDay(request({'dayKey': '2026-12-04'})), isFalse);
    expect(
      restored.acceptsDay(
        request({
          'occurredAtMs': day.nextBoundaryInstant.millisecondsSinceEpoch,
        }),
      ),
      isFalse,
    );
    expect(restored.acceptsDay(request({'dayTicket': '$ticket!'})), isFalse);
    final next = WearableDiaryPair.create(
      owner: _owner,
      peer: 'native-peer',
      request: handshake,
    );
    expect(next.acceptsDay(request()), isFalse);
  });

  test(
    'duplicate concurrent deliveries and lost acknowledgments store one water entry',
    () async {
      final db = database();
      final water = WaterRepository(db);
      final repository = WearableDiaryEntryRepository(db);
      final delivered = await Future.wait([
        repository.record(request(), ownerId: _owner, isCurrent: () => true),
        repository.record(request(), ownerId: _owner, isCurrent: () => true),
      ]);
      expect(delivered, [
        WearableDiaryEntryResult.stored,
        WearableDiaryEntryResult.stored,
      ]);
      expect(await water.totalForDay(day.localDisplayDate), 250);

      final replay = WearableDiaryEntryRepository(db);
      expect(
        await replay.record(request(), ownerId: _owner, isCurrent: () => true),
        WearableDiaryEntryResult.stored,
      );
      expect(
        await replay.record(
          request({'amountMl': 500}),
          ownerId: _owner,
          isCurrent: () => true,
        ),
        WearableDiaryEntryResult.idConflict,
      );
      final entries = await water.watchForDay(day.localDisplayDate).first;
      expect(entries, hasLength(1));
      expect(
        entries.single.occurredAt.millisecondsSinceEpoch,
        occurred.millisecondsSinceEpoch,
      );
      expect(await water.totalForDay(DateTime(2026, 12, 4, 12)), 0);
    },
  );

  test(
    'an account switch during the transaction rolls back water and receipt',
    () async {
      final db = database();
      final repository = WearableDiaryEntryRepository(db);
      var checks = 0;
      expect(
        await repository.record(
          request(),
          ownerId: _owner,
          isCurrent: () => ++checks < 5,
        ),
        WearableDiaryEntryResult.ownerChanged,
      );
      final water = WaterRepository(db);
      expect(await water.totalForDay(day.localDisplayDate), 0);
      expect(
        await repository.record(
          request(),
          ownerId: 'other-owner',
          isCurrent: () => true,
        ),
        WearableDiaryEntryResult.ownerChanged,
      );
      expect(
        await repository.record(
          request(),
          ownerId: _owner,
          isCurrent: () => true,
        ),
        WearableDiaryEntryResult.stored,
      );
      expect(await water.totalForDay(day.localDisplayDate), 250);
    },
  );

  test(
    'a closed diary stays unchanged when the watch delivers later',
    () async {
      final db = database();
      final diary = DailyLogRepository(db);
      await diary.startDay(day.localDisplayDate);
      await diary.closeDay(day.localDisplayDate);
      expect(
        await WearableDiaryEntryRepository(
          db,
        ).record(request(), ownerId: _owner, isCurrent: () => true),
        WearableDiaryEntryResult.diaryClosed,
      );
      expect(await WaterRepository(db).totalForDay(day.localDisplayDate), 0);
    },
  );
}
