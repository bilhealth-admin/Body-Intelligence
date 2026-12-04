import 'package:body_intelligence_log/features/cloud_platform/providers/cloud_restore_providers.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_consent_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/providers/cloud_restore_conflict_provider.dart';
import 'dart:io';
import 'dart:convert';

import 'package:body_intelligence_log/data/repositories/diary_meal_slots_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_custom_diary_slots_transport.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/diary_day_sync_intents.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_nutrition_evidence.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/database/meal_food_evidence.dart';
import 'package:body_intelligence_log/data/database/printed_label_clear_intents.dart';
import 'package:body_intelligence_log/data/database/stored_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_platform_ports.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_v2_engine.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_v2_journal.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_v2_transport.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/local_data_account_boundary.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_conflict_service.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_nutrition_snapshot_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/presentation/cloud_restore_conflict_controls.dart';
import 'package:body_intelligence_log/features/cloud_platform/providers/cloud_manual_sync_status_provider.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_manual_sync_service.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/cloud_nutrition_fixture.dart';

/// Deterministic model tests complement the separate REAL PostgreSQL/AES cycle.
/// This transport is intentionally not evidence of SQL, RLS or native crypto.
void main() {
  late _ModelServer server;
  late AppDatabase a, b;
  late PreferencesRepository pa, pb;
  late CloudRestoreV2Engine ea, eb;
  var active = true;
  setUp(() async {
    server = _ModelServer();
    a = AppDatabase.forTesting(NativeDatabase.memory(), localOwnerId: 'owner');
    b = AppDatabase.forTesting(NativeDatabase.memory(), localOwnerId: 'owner');
    await LocalDataAccountBoundary(a).bindAuthenticatedOwner('owner');
    await LocalDataAccountBoundary(b).bindAuthenticatedOwner('owner');
    pa = PreferencesRepository(a);
    pb = PreferencesRepository(b);
    active = true;
    ea = _engine(a, server, 'device-a');
    eb = _engine(b, server, 'device-b', current: () => active);
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  group('custom diary exchange', () {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    late _CustomDiaryModel model;
    late CloudRestoreV2Engine left, right;
    late DiaryMealSlotsRepository leftSlots, rightSlots;
    const channel = MethodChannel('bil/system_crypto');
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      final binding =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      binding.setMockMethodCallHandler(channel, (call) async {
        final args = (call.arguments! as Map).cast<String, Object?>();
        final testKey = args['key']! as Uint8List;
        if (call.method == 'encryptAes256Gcm') {
          final clear = args['plaintext']! as Uint8List;
          final tag = Hmac(sha256, testKey).convert(clear).bytes.take(16);
          return {
            'nonce': Uint8List(12),
            'protected': Uint8List.fromList([...clear, ...tag]),
          };
        }
        final sealed = args['protected']! as Uint8List;
        final clear = sealed.sublist(0, sealed.length - 16);
        final tag = Hmac(sha256, testKey).convert(clear).bytes.take(16);
        if (base64Encode(tag.toList()) !=
            base64Encode(sealed.sublist(clear.length))) {
          throw PlatformException(code: 'test_wrong_crypto_key');
        }
        return clear;
      });
      addTearDown(() => binding.setMockMethodCallHandler(channel, null));
      model = _CustomDiaryModel();
      CloudRestoreV2Engine engine(AppDatabase db, String device) =>
          CloudRestoreV2Engine(
            database: db,
            ownerId: 'owner',
            deviceId: device,
            keyId: sha256.convert(key).toString(),
            cipher: const _TransparentTestCipher(),
            transport: model,
            ownerIsCurrent: () => active,
            nutritionSidecarKey: key,
            pageSize: 1,
          );
      left = engine(a, 'device-a');
      right = engine(b, 'device-b');
      leftSlots = DiaryMealSlotsRepository(pa);
      rightSlots = DiaryMealSlotsRepository(pb);
    });

    test(
      'persists a meal received before its renamed archived layout',
      () async {
        expect(
          await leftSlots.add('Training snack', isCurrent: () => true),
          isTrue,
        );
        final slot = (await leftSlots.get()).last.id;
        final food = await _addSidecarFixture(a);
        final today = DateTime(2026, 12, 3);
        final logged = await MealRepository(a).addReviewedFoodAtomically(
          date: today,
          mealType: slot,
          foodId: food,
          quantity: 90,
          quantityInGrams: true,
        );
        final sent = await left.run(const {'nutrition'});
        expect(sent.completed, isTrue, reason: sent.reason);
        expect(
          await leftSlots.rename(slot, 'Recovery food', isCurrent: () => true),
          isTrue,
        );
        expect(
          await leftSlots.setArchived(slot, true, isCurrent: () => true),
          isTrue,
        );
        expect((await left.run(const {'nutrition'})).completed, isTrue);
        final downloaded = await right.run(const {'nutrition'});
        expect(downloaded.completed, isTrue, reason: downloaded.reason);
        expect(model.firstRecordKindsFor('device-b'), [
          'slot_meal',
          'slot_layout',
        ]);
        final restored = (await rightSlots.get()).last;
        expect(restored.id, slot);
        expect(restored.name, 'Recovery food');
        expect(restored.archived, isTrue);
        final meal = (await MealRepository(
          b,
        ).watchMealsForDate(today).first).single;
        expect(meal.meal.type, slot);
        expect(meal.items.single.uuid, logged.uuid);
        expect(meal.items.single.quantity, 90);
        expect(model.seen.where((op) => op['record_type'] == 'meal'), isEmpty);
        expect((await right.run(const {'nutrition'})).pushed, 0);
      },
    );

    test(
      'review preserves the independently added slot on each device',
      () async {
        await leftSlots.add('Left independent', isCurrent: () => true);
        await rightSlots.add('Right independent', isCurrent: () => true);
        expect((await left.run(const {'nutrition'})).completed, isTrue);
        expect((await right.run(const {'nutrition'})).conflicts, 1);
        final review = CloudRestoreConflictService(() async => right);
        final choice = (await review.read()).single;
        expect(choice.isCustomLayout, isTrue);
        expect(choice.canUseCloud && choice.canKeepLocal, isTrue);
        final merged = await review.resolve(choice, keepLocal: true);
        expect(merged.completed, isTrue, reason: merged.reason);
        expect((await left.run(const {'nutrition'})).completed, isTrue);
        for (final slots in [leftSlots, rightSlots]) {
          expect(
            (await slots.get()).where((s) => !s.isLegacy).map((s) => s.name),
            ['Right independent', 'Left independent'],
          );
        }
      },
    );

    test(
      'rate and payload limits leave a large local layout pending',
      () async {
        model.maximumRecordBytes = 1024;
        for (var i = 0; i < 5; i++) {
          await leftSlots.add(
            'Local slot $i ${'A' * 60}',
            isCurrent: () => true,
          );
        }
        final result = await left.run(const {'nutrition'});
        expect(result.reason, 'custom_diary_record_too_large');
        expect(result.completed, isFalse);
        expect(model.customSeen, isEmpty);
        expect(
          (await leftSlots.get()).where((slot) => !slot.isLegacy),
          hasLength(5),
        );
      },
    );

    test(
      'a mismatched key cannot acknowledge a pending encrypted operation',
      () async {
        await leftSlots.add('Local unpublished slot', isCurrent: () => true);
        model.rejectKeyVersion = true;
        final result = await left.run(const {'nutrition'});
        expect(result.reason, 'custom_diary_key_version_mismatch');
        expect(result.pending, 1);
        expect(result.pushed, 0);
        expect(model.customRecords, isEmpty);

        model.rejectKeyVersion = false;
        expect((await left.run(const {'nutrition'})).completed, isTrue);
        expect(model.customRecords.values.single['server_revision'], 1);
      },
    );

    test(
      'retry replays the original encrypted packet after a lost reply',
      () async {
        await leftSlots.add('One slot', isCurrent: () => true);
        model.dropFirstCustomWrite = true;
        expect((await left.run(const {'nutrition'})).completed, isFalse);
        final first = model.customSeen.single;
        final retried = await left.run(const {'nutrition'});
        expect(retried.completed, isTrue, reason: retried.reason);
        expect(model.customSeen, [first, first]);
        expect(model.customRecords.values.single['server_revision'], 1);
      },
    );
  });

  for (final keepLocal in [true, false]) {
    test(
      'printed label review resolves the exact set (keepLocal=$keepLocal)',
      () async {
        final peer = await _seedPrintedLabelReview(a, b, server);
        final service = CloudRestoreConflictService(() async => peer);
        final choice = (await service.read()).single;
        expect(choice.isPrintedLabel, isTrue);
        expect(choice.canKeepLocal && choice.canUseCloud, isTrue);
        expect(choice.local?.data['name'], 'Sidecar fixture package');
        final before = await b.select(b.foods).getSingle();
        final baseOperations = server.seen.length;
        final result = await service.resolve(choice, keepLocal: keepLocal);
        expect(result.completed, isTrue, reason: result.reason);
        final after = await b.select(b.foods).getSingle();
        expect(after.uuid, before.uuid);
        expect(after.revision, before.revision);
        expect(after.carbs, before.carbs);
        expect(after.fiber, before.fiber);
        expect(
          StoredPrintedLabelNutrition.readFood(after)?.marketDeclaration,
          keepLocal ? 'Reviewed device label' : 'Sidecar fixture market',
        );
        final preserved =
            (await b
                    .customSelect(
                      'SELECT preimage FROM bil_local_restore_recovery_v2 WHERE record_key = ?',
                      variables: [Variable(choice.row.key)],
                    )
                    .get())
                .single
                .read<String>('preimage');
        expect(preserved, contains('Reviewed device label'));
        if (keepLocal) {
          expect(server.seen, hasLength(baseOperations));
          expect(server.sidecars.seen.last['expected_revision'], 1);
          expect(server.sidecars.seen.last['mutation'], 'set');
          expect(server.sidecars.records.values.single['server_revision'], 2);
        } else {
          expect(server.sidecars.accepted, 1);
        }
        expect(await service.read(), isEmpty);
      },
    );
  }

  test(
    'printed label review rejects a changed sidecar without updating the food',
    () async {
      final peer = await _seedPrintedLabelReview(a, b, server);
      final service = CloudRestoreConflictService(() async => peer);
      final choice = (await service.read()).single;
      final remote = server.sidecars.records.entries.single;
      server.sidecars.records[remote.key] = {
        ...remote.value,
        'server_revision': 2,
        'change_sequence': ++server.sidecars.sequence,
      };
      await expectLater(
        service.resolve(choice, keepLocal: false),
        throwsStateError,
      );
      expect(server.sidecars.accepted, 1);
      expect((await service.read()).single.token, isNot(choice.token));
      expect(
        StoredPrintedLabelNutrition.readFood(
          await b.select(b.foods).getSingle(),
        )?.marketDeclaration,
        'Reviewed device label',
      );
    },
  );

  test('printed label review rejects a newer accepted cloud base', () async {
    final peer = await _seedPrintedLabelReview(a, b, server);
    final service = CloudRestoreConflictService(() async => peer);
    final choice = (await service.read()).single;
    server.dropBaseLabelAttachments();
    await expectLater(
      service.resolve(choice, keepLocal: false),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('Cloud food or meal changed'),
        ),
      ),
    );
    expect(server.sidecars.accepted, 1);
    expect(
      StoredPrintedLabelNutrition.readFood(
        await b.select(b.foods).getSingle(),
      )?.marketDeclaration,
      'Reviewed device label',
    );
  });

  test(
    'printed label review retires a pending choice after its base changes',
    () async {
      final peer = await _seedPrintedLabelReview(a, b, server);
      final service = CloudRestoreConflictService(() async => peer);
      final choice = (await service.read()).single;
      await peer.resolveConflict(
        choice.row.key,
        keepLocal: true,
        expectedToken: choice.token,
      );
      final food = await b.select(b.foods).getSingle();
      await FoodRepository(b).updateCustomFood(
        id: food.id,
        name: food.name,
        category: 'test',
        calories: food.calories,
        protein: food.protein,
        carbs: food.carbs,
        fats: food.fats,
        fiber: food.fiber,
        servingSize: 200,
        servingUnit: food.servingUnit,
      );
      final result = await peer.run({'nutrition'});
      expect(result.reason, isNull);
      expect(result.conflicts, 1);
      expect(result.pending, 0);
      expect(server.sidecars.seen, hasLength(1));
      expect((await service.read()).single.canUseCloud, isFalse);
      expect((await b.select(b.foods).getSingle()).servingSize, 200);
    },
  );

  test(
    'printed label review cannot write across the captured foreground lease',
    () async {
      final peer = await _seedPrintedLabelReview(
        a,
        b,
        server,
        current: () => active,
      );
      final service = CloudRestoreConflictService(() async => peer);
      final choice = (await service.read()).single;
      final baseCalls = server.calls;
      active = false;
      await expectLater(
        service.resolve(choice, keepLocal: true),
        throwsA(anything),
      );
      expect(server.calls, baseCalls);
      expect(server.sidecars.accepted, 1);
      expect(
        StoredPrintedLabelNutrition.readFood(
          await b.select(b.foods).getSingle(),
        )?.marketDeclaration,
        'Reviewed device label',
      );
    },
  );

  test(
    'printed label review requires a new decision after a racing CAS',
    () async {
      final peer = await _seedPrintedLabelReview(a, b, server);
      final service = CloudRestoreConflictService(() async => peer);
      final choice = (await service.read()).single;
      final baseOperations = server.seen.length;
      server.concurrentFirstSidecarWrite = true;
      final result = await service.resolve(choice, keepLocal: true);
      expect(result.completed, isFalse);
      expect(result.conflicts, 1);
      expect(server.seen, hasLength(baseOperations));
      expect(server.sidecars.accepted, 2);
      expect(server.sidecars.seen.last['expected_revision'], 1);
      expect(server.sidecars.seen, hasLength(3));
      expect((await service.read()).single.token, isNot(choice.token));
    },
  );

  test(
    'printed label review cannot resurrect a missing local target',
    () async {
      final peer = await _seedPrintedLabelReview(a, b, server);
      final service = CloudRestoreConflictService(() async => peer);
      final oldChoice = (await service.read()).single;
      await b.delete(b.foods).go();
      final unavailable = (await service.read()).single;
      expect(unavailable.canKeepLocal, isFalse);
      expect(unavailable.canUseCloud, isFalse);
      await expectLater(
        service.resolve(oldChoice, keepLocal: false),
        throwsStateError,
      );
      await expectLater(
        service.resolve(unavailable, keepLocal: true),
        throwsStateError,
      );
      expect(await b.select(b.foods).get(), isEmpty);
      expect(server.sidecars.accepted, 1);
    },
  );

  test(
    'ordinary nutrition sync restores a closed day and its exact reopen',
    () async {
      final date = DateTime(2026, 10, 31);
      final first = DailyLogRepository(a);
      final second = DailyLogRepository(b);
      await first.save(date: date, notes: 'private local note');
      await second.save(date: date, notes: 'peer note', steps: 1234);
      await MealRepository(a).addReviewedFoodAtomically(
        date: date,
        mealType: 'lunch',
        foodId: await _addSidecarFixture(a),
        quantity: 50,
        quantityInGrams: true,
      );
      await first.closeDay(date);
      final original = (await first.getForDay(date))!;
      final sender = _engine(a, server, 'primary-day', withSidecars: true);
      final peer = _engine(b, server, 'peer-day', withSidecars: true);
      expect((await sender.run({'nutrition'})).completed, isTrue);
      expect(await DiaryDaySyncIntents(a).pending(), isEmpty);
      final record = server.sidecars.records.entries.singleWhere(
        (item) => item.value['record_type'] == 'closed_day',
      );
      final payload = record.value['payload']! as Map;
      final wire = jsonDecode(payload['clear'] as String) as Map;
      expect(wire['meal_fingerprints'], hasLength(1));
      expect(jsonEncode(wire), isNot(contains('private local note')));
      expect(record.value['record_id'], matches(r'^[0-9a-f]{64}$'));
      expect((await peer.run({'nutrition'})).completed, isTrue);
      final restored = (await second.getForDay(date))!;
      expect(restored.lifecycleState, 'closed');
      expect(restored.calories, original.calories);
      expect(restored.finalFiber, original.finalFiber);
      expect(restored.notes, 'peer note');
      expect(restored.steps, 1234);
      expect(restored.uuid, isNot(original.uuid));
      expect(await DiaryDaySyncIntents(b).pending(), isEmpty);

      await second.reopenDay(date);
      final reopen = (await DiaryDaySyncIntents(b).pending()).single;
      expect(reopen.previousCloseTransitionId, wire['transition_id']);
      expect((await peer.run({'nutrition'})).completed, isTrue);
      expect((await sender.run({'nutrition'})).completed, isTrue);
      expect((await first.getForDay(date))!.lifecycleState, 'open');
      expect((await first.getForDay(date))!.notes, 'private local note');
      expect(server.sidecars.records[record.key]!['server_revision'], 2);
      expect(server.sidecars.records[record.key]!['mutation'], 'reopen');
    },
  );

  test('missing sidecar RPC leaves explicit close and reopen local', () async {
    final date = DateTime(2026, 11, 1);
    final daily = DailyLogRepository(a);
    final intents = DiaryDaySyncIntents(a);
    final engine = _engine(a, server, 'unsupported-day', withSidecars: true);
    server.sidecarsAvailable = false;
    await daily.save(date: date);

    await daily.closeDay(date);
    final close = (await intents.pending()).single;
    final closed = await engine.run({'nutrition'});
    expect(closed.completed, isFalse);
    expect(closed.completedAt, isNull);
    expect(closed.reason, CloudRestoreV2Report.closedDayServerUnsupported);
    expect(await intents.pending(), [close]);

    await daily.reopenDay(date);
    final reopen = (await intents.pending()).single;
    expect(reopen.mutation, 'reopen');
    final reopened = await engine.run({'nutrition'});
    expect(reopened.completed, isFalse);
    expect(reopened.completedAt, isNull);
    expect(reopened.reason, CloudRestoreV2Report.closedDayServerUnsupported);
    expect(await intents.pending(), [reopen]);
    expect((await daily.getForDay(date))!.lifecycleState, 'open');
    expect(server.sidecars.calls, 0);
    expect(
      await engine.journal.entries('nutrition_closed_day_sidecars'),
      isEmpty,
    );

    server.inspectBeforeSidecar = () async {
      server.granted = false;
    };
    final revoked = await engine.run({'nutrition'});
    expect(revoked.reason, 'consent_missing');
    expect(await intents.pending(), [reopen]);
  });

  test(
    'only other pending restore work takes priority over local days',
    () async {
      final date = DateTime(2026, 11, 1);
      final daily = DailyLogRepository(a);
      final engine = _engine(a, server, 'staged-day', withSidecars: true);
      server.sidecarsAvailable = false;
      await daily.save(date: date);
      await daily.closeDay(date);

      // A previous capable server may have left a durable, unacknowledged row.
      await engine.journal.initialize();
      await engine.journal.save(
        RestoreJournalEntry(
          scope: 'nutrition_closed_day_sidecars',
          type: 'closed_day',
          id: 'staged-day',
        )..pending = {'operation_id': 'staged-close'},
      );
      final dayOnly = await engine.run({'nutrition'});
      expect(dayOnly.pending, 1);
      expect(dayOnly.reason, CloudRestoreV2Report.closedDayServerUnsupported);

      await engine.journal.save(
        RestoreJournalEntry(
          scope: 'nutrition_printed_label_sidecars',
          type: 'food_label',
          id: 'staged-label',
        )..pending = {'operation_id': 'staged-label'},
      );
      final alsoLabel = await engine.run({'nutrition'});
      expect(alsoLabel.pending, 2);
      expect(alsoLabel.reason, 'pending_local_changes');
      expect(server.sidecars.calls, 0);
    },
  );

  test(
    'label-only capability still uploads labels with a local-only day',
    () async {
      final date = DateTime(2026, 11, 1);
      final daily = DailyLogRepository(a);
      server.sidecarKinds = const {'food_label', 'meal_item_label'};
      await _addSidecarFixture(a);
      await daily.save(date: date);
      await daily.closeDay(date);
      final sender = _engine(
        a,
        server,
        'label-only-sender',
        withSidecars: true,
      );

      final result = await sender.run({'nutrition'});

      expect(result.reason, CloudRestoreV2Report.closedDayServerUnsupported);
      expect(result.completed, isFalse);
      expect(result.pushed, greaterThan(0));
      expect(
        server.sidecars.records.values.single['record_type'],
        'food_label',
      );
      expect((await DiaryDaySyncIntents(a).pending()).single.mutation, 'close');

      server.dropBaseLabelAttachments();
      final peer = _engine(b, server, 'label-only-peer', withSidecars: true);
      expect((await peer.run({'nutrition'})).completed, isTrue);
      expect(
        StoredPrintedLabelNutrition.readFood(
          await b.select(b.foods).getSingle(),
        )?.polyolsGrams,
        2,
      );
    },
  );

  test(
    'legacy, acknowledged, stale and foreign days complete normally',
    () async {
      final daily = DailyLogRepository(a);
      final intents = DiaryDaySyncIntents(a);
      final legacy = DateTime(2026, 11, 1);
      final acknowledged = DateTime(2026, 11, 2);
      final stale = DateTime(2026, 11, 3);
      final foreign = DateTime(2026, 11, 4);
      final engine = _engine(a, server, 'old-day-history', withSidecars: true);
      server.sidecarsAvailable = false;

      await daily.save(date: legacy);
      final oldDay = (await daily.getForDay(legacy))!;
      await (a.update(
        a.dailyLogs,
      )..where((row) => row.uuid.equals(oldDay.uuid))).write(
        DailyLogsCompanion(
          lifecycleState: const Value('closed'),
          closedAt: Value(legacy),
        ),
      );
      await daily.save(date: acknowledged);
      await daily.closeDay(acknowledged);
      await intents.acknowledge((await intents.pending()).single);

      await daily.save(date: stale);
      await daily.closeDay(stale);
      final staleIntent = (await intents.pending()).single;
      await (a.update(
        a.dailyLogs,
      )..where((row) => row.uuid.equals(staleIntent.dayUuid))).write(
        const DailyLogsCompanion(
          lifecycleState: Value('open'),
          closedAt: Value(null),
        ),
      );
      await daily.save(date: foreign);
      await daily.closeDay(foreign);
      final foreignIntent = (await intents.pending()).single;
      await a.customStatement(
        'UPDATE bil_local_diary_day_sync_intents_v1 '
        'SET owner_id = ? WHERE transition_id = ?',
        ['other-owner', foreignIntent.transitionId],
      );

      expect(await intents.pending(), isEmpty);
      final result = await engine.run({'nutrition'});
      expect(result.completed, isTrue);
      expect(result.completedAt, isNotNull);
      expect(server.sidecars.calls, 0);
      expect((await daily.getForDay(legacy))!.lifecycleState, 'closed');
    },
  );

  test(
    'lost close receipt acknowledges only that intent before newer reopen',
    () async {
      final date = DateTime(2026, 11, 1);
      final daily = DailyLogRepository(a);
      await daily.save(date: date);
      await daily.closeDay(date);
      final sender = _engine(a, server, 'lost-receipt-day', withSidecars: true);
      server.dropFirstSidecarWriteResponse = true;
      final interrupted = await sender.run({'nutrition'});
      expect(interrupted.completed, isFalse);
      expect(interrupted.pending, 1);
      final frozen = server.sidecars.seen.single;
      final firstIntent = (await DiaryDaySyncIntents(a).pending()).single;
      await daily.reopenDay(date);
      final newer = (await DiaryDaySyncIntents(a).pending()).single;
      expect(newer.previousCloseTransitionId, firstIntent.transitionId);

      final resumed = _engine(
        a,
        server,
        'lost-receipt-day',
        withSidecars: true,
      );
      expect((await resumed.run({'nutrition'})).completed, isTrue);
      expect(server.sidecars.seen, hasLength(3));
      expect(server.sidecars.seen[1], frozen);
      final reopened = server.sidecars.seen[2];
      expect(reopened['operation_id'], isNot(frozen['operation_id']));
      expect(reopened['mutation'], 'reopen');
      expect(await DiaryDaySyncIntents(a).pending(), isEmpty);
      expect(server.sidecars.records.values.single['server_revision'], 2);
      final peer = _engine(b, server, 'new-peer-day', withSidecars: true);
      expect((await peer.run({'nutrition'})).completed, isTrue);
      expect(await DailyLogRepository(b).getForDay(date), isNull);
      expect((await daily.getForDay(date))!.lifecycleState, 'open');
    },
  );

  test(
    'closed-day envelope stays pending if accepted meal roster differs',
    () async {
      final date = DateTime(2026, 11, 2);
      final daily = DailyLogRepository(a);
      await daily.save(date: date);
      await daily.closeDay(date);
      final sender = _engine(a, server, 'roster-day', withSidecars: true);
      expect((await sender.run({'nutrition'})).completed, isTrue);
      final remote = server.sidecars.records.entries.single;
      final payload = remote.value['payload']! as Map;
      final body = jsonDecode(payload['clear'] as String) as Map;
      body['meal_fingerprints'] = ['a' * 64];
      server.sidecars.records[remote.key] = {
        ...remote.value,
        'payload': {...payload, 'clear': jsonEncode(body)},
      };
      final peer = _engine(b, server, 'mismatch-day', withSidecars: true);
      final outcome = await peer.run({'nutrition'});
      expect(outcome.completed, isFalse);
      expect(outcome.reason, 'closed_day_meals_pending');
      expect(await DailyLogRepository(b).getForDay(date), isNull);
      expect(await peer.journal.cursor('nutrition_printed_label_sidecars'), 1);
      expect(
        (await peer.run({'nutrition'})).reason,
        'closed_day_meals_pending',
      );
    },
  );

  test(
    'authenticated closed-day coordinates must reproduce the opaque ID',
    () async {
      final date = DateTime(2026, 11, 3);
      final daily = DailyLogRepository(a);
      await daily.save(date: date);
      await daily.closeDay(date);
      final sender = _engine(a, server, 'owner-bound-day', withSidecars: true);
      expect((await sender.run({'nutrition'})).completed, isTrue);
      final remote = server.sidecars.records.entries.single;
      final payload = remote.value['payload']! as Map;
      final body = jsonDecode(payload['clear'] as String) as Map;
      body['day_key'] = '2026-11-04';
      server.sidecars.records[remote.key] = {
        ...remote.value,
        'payload': {...payload, 'clear': jsonEncode(body)},
      };
      final peer = _engine(b, server, 'different-day', withSidecars: true);
      expect(
        (await peer.run({'nutrition'})).reason,
        'closed_day_identity_mismatch',
      );
      expect(await b.select(b.dailyLogs).get(), isEmpty);
      expect(await peer.journal.cursor('nutrition_printed_label_sidecars'), 0);
    },
  );

  test(
    'reviewed cloud close replaces only a conflicting local diary lifecycle',
    () async {
      final date = DateTime(2026, 11, 5);
      final source = DailyLogRepository(a);
      final device = DailyLogRepository(b);
      await source.save(date: date, notes: 'source private note');
      await device.save(date: date, notes: 'keep device note');
      await source.closeDay(date);
      await device.closeDay(date);
      final sender = _engine(
        a,
        server,
        'cloud-closed-choice',
        withSidecars: true,
      );
      final peer = _engine(
        b,
        server,
        'local-closed-choice',
        withSidecars: true,
      );
      expect((await sender.run({'nutrition'})).completed, isTrue);
      final blocked = await peer.run({'nutrition'});
      expect(blocked.conflicts, 1);
      final service = CloudRestoreConflictService(() async => peer);
      final choice = (await service.read()).single;
      expect(choice.remote.type, 'closed_day');
      expect(choice.remote.data['lifecycleState'], 'closed');
      expect(choice.canKeepLocal, isTrue);

      final selected = await service.resolve(choice, keepLocal: false);
      expect(selected.completed, isTrue);
      expect(await service.read(), isEmpty);
      expect((await device.getForDay(date))!.notes, 'keep device note');
      expect(await DiaryDaySyncIntents(b).pending(), isEmpty);
      expect(server.sidecars.accepted, 1);
      final cloud = server.sidecars.records.values.single;
      final body =
          jsonDecode((cloud['payload']! as Map)['clear'] as String) as Map;
      await device.reopenDay(date);
      expect(
        (await DiaryDaySyncIntents(
          b,
        ).pending()).single.previousCloseTransitionId,
        body['transition_id'],
      );
      expect(
        await b
            .customSelect('SELECT preimage FROM bil_local_restore_recovery_v2')
            .get(),
        hasLength(1),
      );
    },
  );

  test(
    'keeping a local reopen binds the new action to the reviewed cloud close',
    () async {
      final date = DateTime(2026, 11, 6);
      final source = DailyLogRepository(a);
      final device = DailyLogRepository(b);
      await source.save(date: date);
      await device.save(date: date, notes: 'device note');
      await source.closeDay(date);
      await device.closeDay(date);
      await device.reopenDay(date);
      final sender = _engine(
        a,
        server,
        'cloud-known-close',
        withSidecars: true,
      );
      final peer = _engine(b, server, 'keep-open-choice', withSidecars: true);
      expect((await sender.run({'nutrition'})).completed, isTrue);
      expect((await peer.run({'nutrition'})).conflicts, 1);
      final service = CloudRestoreConflictService(() async => peer);
      final choice = (await service.read()).single;
      expect(choice.local?.data['lifecycleState'], 'open');
      expect(choice.canKeepLocal, isTrue);
      final selected = await service.resolve(choice, keepLocal: true);
      expect(selected.completed, isTrue);
      expect(server.sidecars.records.values.single['mutation'], 'reopen');
      expect(server.sidecars.records.values.single['server_revision'], 2);
      expect((await sender.run({'nutrition'})).completed, isTrue);
      expect((await source.getForDay(date))!.lifecycleState, 'open');
      expect((await device.getForDay(date))!.notes, 'device note');
    },
  );

  test(
    'reviewed cloud day changes invalidate a stale conflict choice',
    () async {
      final date = DateTime(2026, 11, 7);
      final source = DailyLogRepository(a);
      final device = DailyLogRepository(b);
      await source.save(date: date);
      await device.save(date: date);
      await source.closeDay(date);
      await device.closeDay(date);
      final sender = _engine(
        a,
        server,
        'updated-cloud-choice',
        withSidecars: true,
      );
      final peer = _engine(b, server, 'stale-local-review', withSidecars: true);
      expect((await sender.run({'nutrition'})).completed, isTrue);
      expect((await peer.run({'nutrition'})).conflicts, 1);
      final service = CloudRestoreConflictService(() async => peer);
      final oldChoice = (await service.read()).single;
      await source.reopenDay(date);
      expect((await sender.run({'nutrition'})).completed, isTrue);

      await expectLater(
        service.resolve(oldChoice, keepLocal: false),
        throwsStateError,
      );
      expect((await device.getForDay(date))!.lifecycleState, 'closed');
      final newChoice = (await service.read()).single;
      expect(newChoice.remote.data['lifecycleState'], 'open');
      expect(newChoice.token, isNot(oldChoice.token));
      expect(
        (await service.resolve(newChoice, keepLocal: false)).completed,
        isTrue,
      );
      expect((await device.getForDay(date))!.lifecycleState, 'open');
    },
  );

  test(
    'existing restore journal upgrades without losing a pending operation',
    () async {
      await a.customStatement('''
      CREATE TABLE bil_local_restore_v2 (
        owner_id TEXT NOT NULL, record_key TEXT NOT NULL,
        scope TEXT NOT NULL, record_type TEXT NOT NULL, record_id TEXT NOT NULL,
        server_revision INTEGER NOT NULL DEFAULT 0,
        baseline TEXT, pending TEXT, pending_snapshot TEXT, conflict TEXT,
        recovery TEXT, PRIMARY KEY(owner_id, record_key))''');
      const key = 'nutrition:food:fixture';
      const pending = {'operation_id': 'fixture-legacy-operation'};
      await a.customStatement(
        'INSERT INTO bil_local_restore_v2 '
        '(owner_id,record_key,scope,record_type,record_id,server_revision,baseline,pending) '
        'VALUES(?,?,?,?,?,?,?,?)',
        [
          'owner',
          key,
          'nutrition',
          'food',
          'fixture',
          4,
          'fixture-base',
          jsonEncode(pending),
        ],
      );
      await ea.journal.initialize();
      final upgraded = (await ea.journal.entry(key))!;
      expect(upgraded.revision, 4);
      expect(upgraded.baseline, 'fixture-base');
      expect(upgraded.pending, pending);
      expect(upgraded.printedLabelBaseline, isNull);
      expect(upgraded.pendingPrintedLabel, isNull);

      upgraded.printedLabelBaseline = 'fixture-attachment-fingerprint';
      upgraded.pendingPrintedLabel = {'schema': 'fixture-attachment'};
      await ea.journal.save(upgraded);
      final reopened = _engine(a, server, 'device-a');
      await reopened.journal.initialize();
      final stored = (await reopened.journal.entry(key))!;
      expect(stored.pending, pending);
      expect(stored.printedLabelBaseline, 'fixture-attachment-fingerprint');
      expect(stored.pendingPrintedLabel, upgraded.pendingPrintedLabel);
    },
  );

  test(
    'new nutrition peers restore exact printed facts without altering base wire',
    () async {
      final label = ConfirmedPrintedLabelNutrition(
        printedBasis: ProductLabelBasis.per100Grams,
        carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
        declaredCarbohydratesGrams: 20,
        netCarbohydratesGrams: 0,
        polyolsGrams: 2,
        marketDeclaration: 'Fixture market',
      );
      final foodId = await FoodRepository(a).addFood(
        name: 'Synthetic reviewed package',
        category: 'test',
        calories: 110,
        protein: 4,
        carbs: 23,
        fiber: 3,
        fats: 1,
        servingSize: 100,
        servingUnit: 'g',
        isCustom: true,
        printedLabelNutrition: label,
      );
      final item = await MealRepository(a).addReviewedFoodAtomically(
        date: DateTime(2026, 10, 31),
        mealType: 'lunch',
        foodId: foodId,
        quantity: 50,
        quantityInGrams: true,
      );

      server.loseResponse = true;
      final first = await ea.run({'nutrition'});
      expect(first.pending, 2);
      final sent = [...server.seen];
      expect(sent, hasLength(2));
      for (final operation in sent) {
        expect(operation.containsKey('printed_label_attachment'), isFalse);
        final clear =
            jsonDecode((operation['payload']! as Map)['clear'] as String)
                as Map;
        expect(clear['printed_label_attachment'], isA<Map>());
        expect(
          jsonEncode(clear['snapshot']),
          isNot(contains('printedLabelNutritionJson')),
        );
      }
      final restarted = _engine(a, server, 'device-a', pageSize: 100);
      expect((await restarted.run({'nutrition'})).completed, isTrue);
      expect(server.seen.skip(2), sent);
      expect(server.accepted, 2);

      expect((await eb.run({'nutrition'})).completed, isTrue);
      final restoredFood = await b.select(b.foods).getSingle();
      expect(
        StoredPrintedLabelNutrition.readFood(restoredFood)?.marketDeclaration,
        'Fixture market',
      );
      final restored = await b.select(b.mealItems).getSingle();
      expect(restored.uuid, item.uuid);
      final evidence = MealFoodEvidence.read(
        restored,
        ownerKey: LocalDatabaseScope.keyForOwner('owner'),
      );
      expect(evidence.value(TrackedNutrient.carbohydrates), 11.5);
      expect(evidence.carbohydratesExcludingFiber, 10);
      expect(evidence.printedPolyolsGrams, 1);
      expect(evidence.netCarbohydrates, 0);
      expect((await eb.run({'nutrition'})).pushed, 0);
      expect(server.accepted, 2);

      // An older peer can write the base envelope without the additive facts.
      // A current device that still knows them preserves and re-offers them.
      final legacyKey = server.records.keys.singleWhere(
        (key) => key.contains(':meal:'),
      );
      final legacy = server.records[legacyKey]!;
      final payload = legacy['payload']! as Map;
      final clear = jsonDecode(payload['clear'] as String) as Map;
      clear.remove('printed_label_attachment');
      server.records[legacyKey] = {
        ...legacy,
        'payload': {...payload, 'clear': jsonEncode(clear)},
        'server_revision': (legacy['server_revision']! as int) + 1,
        'change_sequence': ++server.sequence,
      };
      final legacyRead = await eb.run({'nutrition'});
      expect(legacyRead.conflicts, 0);
      final stillLocal = await b.select(b.mealItems).getSingle();
      expect(StoredPrintedLabelNutrition.readMeal(stillLocal)?.polyolsGrams, 2);
      expect((await eb.run({'nutrition'})).completed, isTrue);
      expect(server.records[legacyKey]!['server_revision'], 3);
      final reoffered = server.records[legacyKey]!['payload']! as Map;
      expect(
        (jsonDecode(reoffered['clear'] as String)
            as Map)['printed_label_attachment'],
        isA<Map>(),
      );
    },
  );

  test(
    'a fresh peer restores printed facts after an older peer rewrites the base',
    () async {
      final foodId = await _addSidecarFixture(a);
      await MealRepository(a).addReviewedFoodAtomically(
        date: DateTime(2026, 10, 31),
        mealType: 'lunch',
        foodId: foodId,
        quantity: 50,
        quantityInGrams: true,
      );
      final primary = _engine(
        a,
        server,
        'older-mixed-device-a',
        withSidecars: true,
      );
      server.dropFirstSidecarWriteResponse = true;
      final interrupted = await primary.run({'nutrition'});
      expect(interrupted.completed, isFalse);
      expect(interrupted.pending, 2);
      final frozen = [...server.sidecars.seen];
      expect(frozen, hasLength(2));
      final resumed = await primary.run({'nutrition'});
      expect(resumed.completed, isTrue, reason: resumed.reason);
      expect(server.sidecars.accepted, 2);
      expect(
        server.sidecars.seen.skip(2).map(jsonEncode),
        unorderedEquals(frozen.map(jsonEncode)),
      );
      final ids = server.sidecars.records.values.map((row) => row['record_id']);
      expect(ids.toSet(), hasLength(2));
      for (final id in ids) {
        expect(id, matches(r'^[0-9a-f]{64}$'));
      }

      server.dropBaseLabelAttachments();
      final peer = _engine(
        b,
        server,
        'older-mixed-device-b',
        withSidecars: true,
      );
      final report = await peer.run({'nutrition'});
      expect(report.completed, isTrue, reason: report.reason);
      expect(report.pushed, 0);
      expect(server.sidecars.accepted, 2);
      expect(
        StoredPrintedLabelNutrition.readFood(
          await b.select(b.foods).getSingle(),
        )?.marketDeclaration,
        'Sidecar fixture market',
      );
      final item = await b.select(b.mealItems).getSingle();
      expect(StoredPrintedLabelNutrition.readMeal(item)?.polyolsGrams, 2);
    },
  );

  test('a sidecar copied to a different owner fails closed', () async {
    await _addSidecarFixture(a);
    final source = _engine(a, server, 'sidecar-sender', withSidecars: true);
    expect((await source.run({'nutrition'})).completed, isTrue);
    server.dropBaseLabelAttachments();
    final record = server.sidecars.records.values.single;
    final payload = record['payload']! as Map;
    final clear = jsonDecode(payload['clear'] as String) as Map;
    clear['owner_id'] = 'different-owner';
    final recordKey = server.sidecars.records.keys.single;
    server.sidecars.records[recordKey] = {
      ...record,
      'payload': {...payload, 'clear': jsonEncode(clear)},
    };
    final peer = _engine(b, server, 'sidecar-receiver', withSidecars: true);
    final report = await peer.run({'nutrition'});
    expect(report.reason, 'printed_label_sidecar_binding_mismatch');
    expect(report.completed, isFalse);
    expect(
      StoredPrintedLabelNutrition.readFood(await b.select(b.foods).getSingle()),
      isNull,
    );
  });

  test(
    'a concurrent identical label converges using the accepted base attachment',
    () async {
      await _addSidecarFixture(a);
      server.concurrentFirstSidecarWrite = true;
      final device = _engine(a, server, 'concurrent-label', withSidecars: true);
      final result = await device.run({'nutrition'});
      expect(result.completed, isTrue, reason: result.reason);
      expect(result.conflicts, 0);
      expect(server.sidecars.accepted, 1);
      expect(server.sidecars.seen, hasLength(2));
      expect(server.sidecars.seen.last['expected_revision'], 0);
    },
  );

  test(
    'an old printed label cannot overwrite a later accepted food revision',
    () async {
      await _addSidecarFixture(a);
      final primary = _engine(a, server, 'sidecar-sender', withSidecars: true);
      expect((await primary.run({'nutrition'})).completed, isTrue);
      server.dropBaseLabelAttachments();
      final legacy = _engine(b, server, 'legacy-food-editor');
      expect((await legacy.run({'nutrition'})).completed, isTrue);
      final old = await b.select(b.foods).getSingle();
      await FoodRepository(b).updateCustomFood(
        id: old.id,
        name: 'Different accepted food',
        category: 'test',
        calories: 110,
        protein: 4,
        carbs: 23,
        fiber: 3,
        fats: 1,
        servingSize: 120,
        servingUnit: 'g',
      );
      expect((await legacy.run({'nutrition'})).completed, isTrue);
      final fresh = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'owner',
      );
      addTearDown(fresh.close);
      await LocalDataAccountBoundary(fresh).bindAuthenticatedOwner('owner');
      final peer = _engine(
        fresh,
        server,
        'sidecar-receiver',
        withSidecars: true,
      );
      final report = await peer.run({'nutrition'});
      expect(report.completed, isTrue, reason: report.reason);
      final food = await fresh.select(fresh.foods).getSingle();
      expect(food.name, 'Different accepted food');
      expect(StoredPrintedLabelNutrition.readFood(food), isNull);
      expect(server.sidecars.accepted, 1);
    },
  );

  test(
    'a deployment without sidecars uses the existing encrypted attachment',
    () async {
      await _addSidecarFixture(a);
      server.sidecarsAvailable = false;
      final source = _engine(
        a,
        server,
        'legacy-rpc-sender',
        withSidecars: true,
      );
      final target = _engine(
        b,
        server,
        'legacy-rpc-receiver',
        withSidecars: true,
      );
      expect((await source.run({'nutrition'})).completed, isTrue);
      expect((await target.run({'nutrition'})).completed, isTrue);
      expect(server.sidecars.calls, 0);
      expect(
        StoredPrintedLabelNutrition.readFood(
          await b.select(b.foods).getSingle(),
        ),
        isNotNull,
      );
    },
  );

  test(
    'a fresh peer restores an item annotation after a legacy quantity edit',
    () async {
      final foodId = await _addSidecarFixture(a);
      await MealRepository(a).addReviewedFoodAtomically(
        date: DateTime(2026, 10, 31),
        mealType: 'lunch',
        foodId: foodId,
        quantity: 50,
        quantityInGrams: true,
      );
      final source = _engine(a, server, 'sidecar-sender', withSidecars: true);
      expect((await source.run({'nutrition'})).completed, isTrue);
      server.dropBaseLabelAttachments();

      final legacy = _engine(b, server, 'legacy-quantity-editor');
      expect((await legacy.run({'nutrition'})).completed, isTrue);
      final oldItem = await b.select(b.mealItems).getSingle();
      expect(StoredPrintedLabelNutrition.readMeal(oldItem), isNull);
      await MealRepository(b).updateMealItem(id: oldItem.id, quantity: 75);
      expect((await legacy.run({'nutrition'})).completed, isTrue);

      final fresh = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'owner',
      );
      addTearDown(fresh.close);
      await LocalDataAccountBoundary(fresh).bindAuthenticatedOwner('owner');
      final peer = _engine(
        fresh,
        server,
        'sidecar-receiver',
        withSidecars: true,
      );
      final report = await peer.run({'nutrition'});
      expect(report.completed, isTrue, reason: report.reason);
      final restored = await fresh.select(fresh.mealItems).getSingle();
      expect(restored.quantity, 75);
      expect(StoredPrintedLabelNutrition.readMeal(restored)?.polyolsGrams, 2);
      expect(server.sidecars.accepted, 2);
    },
  );

  test(
    'explicit printed label clear survives a lost response and restores without clearing history',
    () async {
      final foodId = await _addSidecarFixture(a);
      await MealRepository(a).addReviewedFoodAtomically(
        date: DateTime(2026, 10, 31),
        mealType: 'lunch',
        foodId: foodId,
        quantity: 50,
        quantityInGrams: true,
      );
      final primary = _engine(
        a,
        server,
        'clear-author-device',
        withSidecars: true,
      );
      expect((await primary.run({'nutrition'})).completed, isTrue);
      await FoodRepository(a).updateCustomFood(
        id: foodId,
        name: 'Sidecar fixture package',
        category: 'test',
        calories: 110,
        protein: 4,
        carbs: 23,
        fiber: 3,
        fats: 1,
        servingSize: 100,
        servingUnit: 'g',
        printedLabelNutrition: const Value(null),
      );
      final retained = (await PrintedLabelClearIntents(a).pending()).single;
      server.dropFirstSidecarWriteResponse = true;
      final interrupted = await primary.run({'nutrition'});
      expect(interrupted.completed, isFalse);
      expect(await PrintedLabelClearIntents(a).pending(), [retained]);
      final sent = server.sidecars.seen.last;
      expect(sent['mutation'], 'clear');
      expect(jsonEncode(sent), isNot(contains(retained.token)));

      final resumed = await primary.run({'nutrition'});
      expect(resumed.completed, isTrue, reason: resumed.reason);
      expect(server.sidecars.seen.last, sent);
      expect(await PrintedLabelClearIntents(a).pending(), isEmpty);

      server.dropBaseLabelAttachments();
      final fresh = _engine(
        b,
        server,
        'fresh-clear-reader',
        withSidecars: true,
      );
      final restored = await fresh.run({'nutrition'});
      expect(restored.completed, isTrue, reason: restored.reason);
      expect(
        StoredPrintedLabelNutrition.readFood(
          await b.select(b.foods).getSingle(),
        ),
        isNull,
      );
      expect(
        StoredPrintedLabelNutrition.readMeal(
          await b.select(b.mealItems).getSingle(),
        )?.polyolsGrams,
        2,
      );

      final recordKey = server.records.keys.singleWhere(
        (key) => key.contains(':food:'),
      );
      final record = server.records[recordKey]!;
      final payload = record['payload']! as Map;
      final oldInline = Map<String, Object?>.from(
        jsonDecode(payload['clear'] as String) as Map,
      );
      final snapshot = CloudNutritionSnapshot.fromJson(
        Map<String, Object?>.from(oldInline['snapshot']! as Map),
      );
      oldInline['printed_label_attachment'] = CloudPrintedLabelAttachment.build(
        snapshot: snapshot,
        ownerId: 'owner',
        foods: {snapshot.id: _sidecarFixtureLabel()},
      )!.toJson();
      server.records[recordKey] = {
        ...record,
        'payload': {...payload, 'clear': jsonEncode(oldInline)},
        'server_revision': (record['server_revision']! as int) + 1,
        'change_sequence': ++server.sequence,
      };
      var checkedBeforeSidecar = false;
      server.inspectBeforeSidecar = () async {
        checkedBeforeSidecar = true;
        expect(
          StoredPrintedLabelNutrition.readFood(
            await b.select(b.foods).getSingle(),
          ),
          isNull,
        );
      };
      final afterOldInline = await fresh.run({'nutrition'});
      expect(afterOldInline.completed, isTrue, reason: afterOldInline.reason);
      expect(checkedBeforeSidecar, isTrue);
    },
  );

  for (final size in [10, 100]) {
    test(
      'actual SQLite restore scans grow linearly for $size meal aggregates',
      () async {
        final counter = _RestoreAggregateCounter();
        final destination = AppDatabase.forTesting(
          NativeDatabase.memory().interceptWith(counter),
          localOwnerId: 'owner',
        );
        addTearDown(destination.close);
        await LocalDataAccountBoundary(
          destination,
        ).bindAuthenticatedOwner('owner');
        final food = await FoodRepository(a).addFood(
          name: 'Synthetic linear-scan fixture',
          category: 'test',
          calories: 100,
          protein: 10,
          carbs: 10,
          fats: 2,
          isCustom: true,
          source: 'TEST scan bound',
          servingSize: 100,
          servingUnit: 'g',
        );
        final repository = MealRepository(a);
        for (var i = 0; i < size; i++) {
          final meal = await repository.createMeal(
            date: DateTime.utc(2026, 10, 13).add(Duration(days: i)),
            name: 'Synthetic lunch $i',
            type: 'lunch',
          );
          await repository.addMealItem(
            mealId: meal,
            foodId: food,
            quantity: 50,
          );
        }
        CloudRestoreV2Engine engine(AppDatabase db, String device) =>
            CloudRestoreV2Engine(
              database: db,
              ownerId: 'owner',
              deviceId: device,
              keyId: 'test-key',
              cipher: const _TransparentTestCipher(),
              transport: server,
              ownerIsCurrent: () => true,
              pageSize: 100,
            );
        expect(
          (await engine(a, 'source-performance').run({'nutrition'})).completed,
          isTrue,
        );
        counter.rows = 0;
        counter.selects = 0;
        final clock = Stopwatch()..start();
        final restored = await engine(
          destination,
          'target-performance',
        ).run({'nutrition'});
        clock.stop();
        expect(restored.completed, isTrue);
        final materialized = counter.rows;
        final selects = counter.selects;
        expect(
          await destination.select(destination.meals).get(),
          hasLength(size),
        );
        expect(
          await destination.select(destination.mealItems).get(),
          hasLength(size),
        );
        stdout.writeln(
          'SQLite performance fixture: meals=$size materialized_aggregate_rows=$materialized aggregate_selects=$selects milliseconds=${clock.elapsedMilliseconds}',
        );
        expect(
          materialized,
          lessThanOrEqualTo(size * 12 + 50),
          reason:
              'Verification of one remote aggregate must not repeatedly materialize the whole diary. This row-count bound is independent of machine speed.',
        );
      },
    );
  }

  test(
    'independent SQLite goals restore preserves raw old percentages and zero',
    () async {
      await pa.setMany({
        'goal.calories': '1000',
        'goal.carbsPercent': '45',
        'goal.proteinPercent': '20',
        'goal.fatPercent': '35',
        'goal.carbsGrams': '112.5',
        'goal.fatGrams': '38.888888888888886',
        'goal.fiber': '0',
        'goal.vitaminA': '10',
        'goal.lock.protein': 'true',
        'goal.lockMode.protein': 'grams',
        'goal.macroLastEdited': 'protein',
        'goal.origin.goal.calories': 'manual',
      });
      expect((await ea.run({'goals'})).completed, isTrue);
      expect(await pb.get('goal.calories'), isNull);
      expect((await eb.run({'goals'})).completed, isTrue);
      for (final key in [
        'goal.calories',
        'goal.fatGrams',
        'goal.fiber',
        'goal.vitaminA',
        'goal.lock.protein',
        'goal.lockMode.protein',
        'goal.macroLastEdited',
      ]) {
        expect(await pb.get(key), await pa.get(key));
      }
      expect(await pb.get('goal.vitaminAMcg'), isNull);
      expect((await eb.run({'goals'})).pushed, 0);
    },
  );

  test(
    'item-only deletion survives V2 fresh restore with active parent and untouched control',
    () async {
      final fixture = await seedCloudNutritionFixture(a, ownerId: 'owner');
      final source = MealRepository(a);
      final day = DateTime(2026, 10, 12);
      final before = await source.watchMealsForDate(day).first;
      final target = before.singleWhere(
        (meal) => meal.meal.uuid == fixture.mealUuid,
      );
      final control = before.singleWhere(
        (meal) => meal.meal.uuid == fixture.recipeMealUuid,
      );
      final removedItem = target.items.single;
      final controlItem = control.items.single;
      Map<String, dynamic> portableItem(MealItem item) => item.toJson()
        ..remove('id')
        ..remove('mealId')
        ..remove('foodId')
        ..remove('syncStatus');
      Map<TrackedNutrient, double?> displayTotals(MealWithItems meal) {
        final evidence = DailyLogNutritionEvidence.forItems(
          meal.items,
          ownerKey: meal.ownerKey,
        );
        return {
          for (final nutrient in [
            TrackedNutrient.calories,
            TrackedNutrient.protein,
            TrackedNutrient.carbohydrates,
            TrackedNutrient.fat,
          ])
            nutrient: evidence.total(nutrient, emptyAsZero: true),
        };
      }

      final controlTotals = displayTotals(control);
      expect(controlTotals[TrackedNutrient.calories], greaterThan(0));
      expect((await ea.run({'nutrition'})).completed, isTrue);

      await source.deleteMealItem(removedItem.id);
      final local = (await source.watchMealsForDate(day).first).singleWhere(
        (meal) => meal.meal.uuid == target.meal.uuid,
      );
      expect(local.meal.deletedAt, isNull);
      expect(local.items, isEmpty);
      expect(displayTotals(local).values, everyElement(0));
      final snapshot = (await ea.codec.capture(
        scopes: {'nutrition'},
      )).singleWhere((record) => record.id == target.meal.uuid);
      expect(snapshot.deleted, isFalse);
      final exportedItem = (snapshot.data['items']! as List).single as Map;
      expect(exportedItem['uuid'], removedItem.uuid);
      expect(exportedItem['deletedAt'], isNotNull);

      final upload = await ea.run({'nutrition'});
      expect(upload.completed, isTrue, reason: upload.reason);
      expect(
        server.records['nutrition:meal:${target.meal.uuid}']!['deleted'],
        isFalse,
      );
      // The independent target starts empty and receives only V2 transport
      // records, with the existing ordinary-owner/consent fixture gates.
      expect(await b.select(b.meals).get(), isEmpty);
      expect(await b.select(b.mealItems).get(), isEmpty);
      final restore = await eb.run({'nutrition'});
      expect(restore.completed, isTrue, reason: restore.reason);
      expect(restore.pushed, 0);
      final restored = await MealRepository(b).watchMealsForDate(day).first;
      expect(restored, hasLength(before.length));
      final empty = restored.singleWhere(
        (meal) => meal.meal.uuid == target.meal.uuid,
      );
      expect(empty.meal.deletedAt, isNull);
      expect(empty.items, isEmpty);
      expect(displayTotals(empty).values, everyElement(0));
      final retained = (await b.select(b.mealItems).get()).singleWhere(
        (item) => item.uuid == removedItem.uuid,
      );
      expect(retained.deletedAt, isNotNull);
      final localDeleted = (await a.select(a.mealItems).get()).singleWhere(
        (item) => item.uuid == removedItem.uuid,
      );
      expect(portableItem(retained), portableItem(localDeleted));
      final restoredControl = restored.singleWhere(
        (meal) => meal.meal.uuid == control.meal.uuid,
      );
      expect(
        portableItem(restoredControl.items.single),
        portableItem(controlItem),
      );
      expect(displayTotals(restoredControl), controlTotals);
      final csv = (await LocalDataLifecycleService(
        b,
      ).exportCsvFiles())['BIL-meal-nutrition.csv']!;
      expect(
        RegExp(r'^"meal",', multiLine: true).allMatches(csv),
        hasLength(2),
      );
      expect(
        RegExp(r'^"mealItem",', multiLine: true).allMatches(csv),
        hasLength(1),
      );
      expect(await b.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    },
  );

  test(
    'paginated tombstone before stale meal survives interruption and restart',
    () async {
      final fixture = await seedCloudNutritionFixture(a, ownerId: 'owner');
      expect((await ea.run({'nutrition'})).completed, isTrue);
      final beforeItems = await a.select(a.mealItems).get();
      final oldAggregates = {
        for (final entry in server.records.entries)
          if (entry.value['record_type'] == 'meal' ||
              entry.value['record_type'] == 'recipe')
            entry.key: Map<String, Object?>.of(entry.value),
      };
      final food = (await a.select(a.foods).get()).singleWhere(
        (row) => row.uuid == fixture.foodUuid,
      );
      await FoodRepository(a).deleteCustomFood(food.id);
      expect((await ea.run({'nutrition'})).completed, isTrue);
      // A still-valid meal revision can carry a historical food definition.
      // Its independent food tombstone arrives on the preceding server page.
      for (final entry in oldAggregates.entries) {
        server.records[entry.key] = entry.value;
      }
      final tombstoneKey = 'nutrition:food:${fixture.foodUuid}';
      expect(server.records[tombstoneKey]!['deleted'], true);
      var sequence = 1;
      server.records[tombstoneKey]!['change_sequence'] = sequence++;
      for (final entry in server.records.entries) {
        if (entry.key != tombstoneKey) {
          entry.value['change_sequence'] = sequence++;
        }
      }
      server.sequence = sequence;
      server.failAtCall = server.calls + 2;
      expect((await eb.run({'nutrition'})).completed, isFalse);
      expect(await b.select(b.foods).get(), isEmpty);
      expect(
        (await eb.codec.capture(scopes: {'nutrition'})).single.deleted,
        true,
      );
      expect(
        (await eb.journal.entries('nutrition')).single.baseline,
        isNotNull,
      );
      server.failAtCall = null;
      final restart = _engine(b, server, 'device-b');
      final restored = await restart.run({'nutrition'});
      expect(restored.completed, isTrue, reason: restored.reason);
      expect(
        restored.pushed,
        0,
        reason: 'A dependency cannot become a new local catalog edit',
      );
      expect(await FoodRepository(b).findById(fixture.foodUuid), isNull);
      final restoredFood = (await b.select(b.foods).get()).singleWhere(
        (row) => row.uuid == fixture.foodUuid,
      );
      expect(restoredFood.deletedAt, isNotNull);
      final afterItems = await b.select(b.mealItems).get();
      expect(afterItems, hasLength(beforeItems.length));
      for (final before in beforeItems) {
        final after = afterItems.singleWhere((row) => row.uuid == before.uuid);
        expect(after.foodEvidenceJson, before.foodEvidenceJson);
        expect(after.quantity, before.quantity);
        expect(after.servingSizeSnapshot, before.servingSizeSnapshot);
        expect(after.servingUnitSnapshot, before.servingUnitSnapshot);
        for (final nutrient in FoodNutrient.values) {
          expect(
            MealFoodEvidence.read(after).fullValue(nutrient),
            MealFoodEvidence.read(before).fullValue(nutrient),
            reason: nutrient.name,
          );
        }
      }
      expect(await b.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
      expect((await restart.run({'nutrition'})).pushed, 0);
      expect(await restart.conflicts({'nutrition'}), isEmpty);
    },
  );

  test('no new consent means no capture, encryption or transport', () async {
    await pa.set('goal.calories', '1000');
    expect((await ea.run({})).completed, isTrue);
    expect(server.calls, 0);
    server.granted = false;
    expect((await ea.run({'goals'})).reason, 'consent_missing');
    expect(server.records, isEmpty);
  });

  test('missing V2 capability does not upload using V1', () async {
    await pa.set('goal.calories', '1000');
    server.version = 1;
    expect((await ea.run({'goals'})).reason, 'server_unsupported');
    expect(server.calls, 0);
    expect(await pa.get('goal.calories'), '1000');
  });

  test(
    'two devices competing keep whole local goal set until explicit choice',
    () async {
      await pa.setMany({'goal.calories': '1000', 'goal.proteinGrams': '50'});
      await ea.run({'goals'});
      await eb.run({'goals'});
      await pa.setMany({'goal.calories': '2000', 'goal.proteinGrams': '100'});
      await pb.setMany({'goal.calories': '1500', 'goal.proteinGrams': '75'});
      expect((await ea.run({'goals'})).completed, isTrue);
      final conflict = await eb.run({'goals'});
      expect(conflict.conflicts, 1);
      expect(conflict.completed, isFalse);
      expect(await pb.get('goal.calories'), '1500');
      expect(await pb.get('goal.proteinGrams'), '75');
      final row = (await eb.conflicts({'goals'})).single;
      await eb.resolveConflict(row.key, keepLocal: true);
      expect((await eb.run({'goals'})).completed, isTrue);
      expect((await ea.run({'goals'})).completed, isTrue);
      expect(await pa.get('goal.calories'), '1500');
      expect(await pa.get('goal.proteinGrams'), '75');
      expect((await eb.journal.entry(row.key))!.recovery, isNotNull);
    },
  );

  test(
    'accepting cloud conflict saves local preimage then atomically replaces goal set',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      await pb.setMany({'goal.calories': '2000', 'goal.lock.protein': 'true'});
      await eb.run({'goals'});
      final row = (await eb.conflicts({'goals'})).single;
      await eb.resolveConflict(row.key, keepLocal: false);
      expect(await pb.get('goal.calories'), '1000');
      expect(await pb.get('goal.lock.protein'), isNull);
      expect((await eb.journal.entry(row.key))!.recovery!['local'], isNotEmpty);
    },
  );

  test(
    'lost accepted response retries same operation and ciphertext after restart',
    () async {
      await pa.set('goal.calories', '1000');
      server.loseResponse = true;
      expect((await ea.run({'goals'})).completed, isFalse);
      final pending = (await ea.journal.entries('goals')).single.pending;
      final restart = _engine(a, server, 'device-a');
      expect((await restart.run({'goals'})).completed, isTrue);
      expect(server.accepted, 1);
      expect(server.seen.last, pending);
    },
  );

  test(
    'restart after a lost meal receipt keeps a late edit on the assigned diary day',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'bil-meal-receipt-restart-',
      );
      final file = File('${directory.path}/meal-receipt.sqlite');
      var origin = AppDatabase.forTesting(
        NativeDatabase(file),
        localOwnerId: 'owner',
      );
      try {
        await LocalDataAccountBoundary(origin).bindAuthenticatedOwner('owner');
        final initial = _engine(origin, server, 'device-a', pageSize: 100);

        final diaryDay = DateTime(2026, 10, 31);
        final occurrence = DateTime(2026, 11, 1, 1, 15);
        final meals = MealRepository(origin);
        final mealId = await meals.createMeal(
          date: diaryDay,
          occurredAt: occurrence,
          name: 'Late dinner',
          type: 'dinner',
        );
        final foodId = await FoodRepository(origin).addFood(
          name: 'Test rice',
          category: 'Grains',
          servingSize: 100,
          servingUnit: 'g',
          calories: 130,
          protein: 2.5,
          carbs: 28,
          fats: 0.5,
        );
        await meals.addMealItem(
          mealId: mealId,
          foodId: foodId,
          quantity: 100,
          quantityInGrams: true,
        );
        final item = await origin.select(origin.mealItems).getSingle();
        server.beforeReturn = () =>
            meals.updateMealItem(id: item.id, quantity: 160);
        server.loseResponse = true;

        final interrupted = await initial.run({'nutrition'});
        expect(interrupted.reason, 'transport_or_storage_unavailable');
        expect(interrupted.pending, 2);
        expect(server.accepted, 2);
        final originalMealOperation = server.seen.singleWhere(
          (operation) => operation['record_type'] == 'meal',
        );
        expect(
          await origin.select(origin.mealItems).getSingle(),
          isA<MealItem>().having((row) => row.quantity, 'quantity', 160),
        );

        await origin.close();
        origin = AppDatabase.forTesting(
          NativeDatabase(file),
          localOwnerId: 'owner',
        );
        await LocalDataAccountBoundary(origin).bindAuthenticatedOwner('owner');
        final restarted = _engine(origin, server, 'device-a', pageSize: 100);
        final resumed = await restarted.run({'nutrition'});
        expect(resumed.conflicts, 0);
        expect(resumed.pending, 1);
        expect(resumed.completedAt, isNull);
        final firstReplay = server.seen.where(
          (operation) =>
              operation['operation_id'] ==
              originalMealOperation['operation_id'],
        );
        expect(firstReplay, [originalMealOperation, originalMealOperation]);
        expect(server.accepted, 2);
        expect(
          (await origin.select(origin.mealItems).getSingle()).quantity,
          160,
        );

        expect((await restarted.run({'nutrition'})).completed, isTrue);
        expect(server.accepted, 3);
        final editOperation = server.seen.last;
        expect(editOperation['record_type'], 'meal');
        expect(editOperation['record_id'], originalMealOperation['record_id']);
        expect(
          editOperation['operation_id'],
          isNot(originalMealOperation['operation_id']),
        );
        expect(editOperation['expected_revision'], 1);

        expect((await eb.run({'nutrition'})).completed, isTrue);
        final restoredMeal = await b.select(b.meals).getSingle();
        expect(restoredMeal.type, 'dinner');
        expect(restoredMeal.dayKey, '2026-10-31');
        expect(restoredMeal.date.toUtc(), occurrence.toUtc());
        final restoredItem = await b.select(b.mealItems).getSingle();
        expect(restoredItem.mealId, restoredMeal.id);
        expect(restoredItem.quantity, 160);
        expect(restoredItem.calories, closeTo(208, 0.001));
        final restoredEvidence = MealFoodEvidence.read(
          restoredItem,
          ownerKey: LocalDatabaseScope.keyForOwner('owner'),
        );
        expect(restoredEvidence.isValid, isTrue);
        expect(
          restoredEvidence.value(TrackedNutrient.calories),
          closeTo(208, 0.001),
        );
        expect((await eb.run({'nutrition'})).completed, isTrue);
        expect(server.accepted, 3);
      } finally {
        await origin.close();
        await directory.delete(recursive: true);
      }
    },
  );

  for (final duplicate in [true, false]) {
    test(
      'invalid nutrition receipt preserves all exact pending operations (duplicate=$duplicate)',
      () async {
        await seedCloudNutritionFixture(a, ownerId: 'owner');
        server.transformReceipts = (values) {
          expect(values.length, greaterThan(1));
          final target = server.seen.firstWhere(
            (operation) =>
                operation['operation_id'] == values.first['operation_id'],
          );
          final key =
              "nutrition:${target['record_type']}:${target['record_id']}";
          final referenced = duplicate
              ? server.records[key]!
              : server.records.entries
                    .firstWhere((record) => record.key != key)
                    .value;
          final bad = {
            ...values.first,
            'outcome': 'conflict',
            'current_record': referenced,
          };
          return [bad, duplicate ? bad : values[1], ...values.skip(2)];
        };

        final rejected = await ea.run({'nutrition'});
        expect(
          rejected.reason,
          duplicate ? 'invalid_receipt' : 'invalid_conflict_identity',
        );
        expect(rejected.pushed, 0);
        expect(rejected.conflicts, 0);
        expect(await ea.journal.cursor('nutrition'), 0);
        final queued = (await ea.journal.entries(
          'nutrition',
        )).map((row) => row.pending).toList();
        expect(queued.every((operation) => operation != null), isTrue);
        final encodedQueue = queued.map(jsonEncode).toList();
        expect(server.seen.map(jsonEncode), orderedEquals(encodedQueue));
        final persisted = server.accepted;
        server.transformReceipts = null;
        final restarted = _engine(a, server, 'device-a');
        expect((await restarted.run({'nutrition'})).completed, isTrue);
        expect(server.accepted, persisted);
        expect(
          server.seen.skip(queued.length).map(jsonEncode),
          orderedEquals(encodedQueue),
        );
      },
    );
  }

  test(
    'edit during download is retained and reported as pending conflict',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      server.beforeReturn = () async {
        await pb.set('goal.calories', '2400');
      };
      final result = await eb.run({'goals'});
      expect(result.completed, isFalse);
      expect(result.conflicts, 1);
      expect(await pb.get('goal.calories'), '2400');
    },
  );

  test(
    'A B A epoch invalidation while downloading never installs earlier session',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      server.beforeReturn = () async {
        active = false;
      };
      expect((await eb.run({'goals'})).reason, 'context_changed');
      expect(await pb.get('goal.calories'), isNull);
      expect(await eb.journal.cursor('goals'), 0);
    },
  );

  test(
    'revocation between response and application does not install data',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      server.beforeReturn = () async {
        server.granted = false;
      };
      expect((await eb.run({'goals'})).reason, 'consent_missing');
      expect(await pb.get('goal.calories'), isNull);
      expect(await eb.journal.cursor('goals'), 0);
    },
  );

  for (final fault in ['owner', 'version', 'key', 'cipher']) {
    test(
      '$fault mismatch blocks restore without cursor or local wipe',
      () async {
        await pa.set('goal.calories', '1000');
        await ea.run({'goals'});
        final row = server.records.values.single;
        switch (fault) {
          case 'owner':
            row['owner_id'] = 'other';
          case 'version':
            row['payload_version'] = 9;
          case 'key':
            (row['payload'] as Map)['key_id'] = 'rotated-key-unavailable';
          case 'cipher':
            (row['payload'] as Map)['clear'] = 'corrupt';
        }
        final result = await eb.run({'goals'});
        expect(result.completed, isFalse);
        expect(await pb.get('goal.calories'), isNull);
        expect(await eb.journal.cursor('goals'), 0);
      },
    );
  }

  test(
    'reset to automatic is an empty goal snapshot, permits later customization',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      await eb.run({'goals'});
      await pa.remove('goal.calories');
      expect((await ea.run({'goals'})).completed, isTrue);
      expect((await eb.run({'goals'})).completed, isTrue);
      expect(await pb.get('goal.calories'), isNull);
      await pb.set('goal.calories', '1800');
      expect((await eb.run({'goals'})).completed, isTrue);
      expect((await ea.run({'goals'})).completed, isTrue);
      expect(await pa.get('goal.calories'), '1800');
    },
  );

  test(
    'local scope withdrawal cannot be overridden by a retained server grant',
    () async {
      final restricted = CloudRestoreV2Engine(
        database: a,
        ownerId: 'owner',
        deviceId: 'device-a',
        keyId: 'test-key',
        cipher: const _TransparentTestCipher(),
        transport: server,
        ownerIsCurrent: () => true,
        allowedScopes: const {'nutrition'},
      );
      await pa.set('goal.calories', '1000');
      expect((await restricted.run({'goals'})).reason, 'consent_missing');
      expect(server.calls, 0);
    },
  );

  test(
    'local reset does not turn a saved cloud dataset into tombstones',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      await LocalDataLifecycleService(a).clearAll();
      await LocalDataAccountBoundary(a).bindAuthenticatedOwner('owner');
      expect((await ea.run({'goals'})).completed, isTrue);
      expect(await pa.get('goal.calories'), '1000');
      expect(server.records.values.single['deleted'], false);
      final recovery = await a
          .customSelect('SELECT preimage FROM bil_local_restore_recovery_v2')
          .get();
      expect(recovery, isNotEmpty);
    },
  );

  test('conflict choice rejects a local edit made after review', () async {
    await pa.set('goal.calories', '1000');
    await ea.run({'goals'});
    await pb.set('goal.calories', '2000');
    await eb.run({'goals'});
    final row = (await eb.conflicts({'goals'})).single;
    final token = await eb.conflictToken(row);
    await pb.set('goal.calories', '2200');
    await expectLater(
      eb.resolveConflict(row.key, keepLocal: false, expectedToken: token),
      throwsStateError,
    );
    expect(await pb.get('goal.calories'), '2200');
    expect((await eb.conflicts({'goals'})).length, 1);
  });

  test(
    'conflict choice refreshes a cloud revision that changed after review',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      await pb.set('goal.calories', '2000');
      await eb.run({'goals'});
      final row = (await eb.conflicts({'goals'})).single;
      await pa.set('goal.calories', '1800');
      await ea.run({'goals'});
      await expectLater(
        eb.resolveConflict(
          row.key,
          keepLocal: false,
          expectedToken: await eb.conflictToken(row),
        ),
        throwsStateError,
      );
      expect(await pb.get('goal.calories'), '2000');
      final updated = (await eb.conflicts({'goals'})).single;
      await eb.resolveConflict(
        updated.key,
        keepLocal: false,
        expectedToken: await eb.conflictToken(updated),
      );
      expect(await pb.get('goal.calories'), '1800');
    },
  );

  test(
    'two engines for one SQLite database serialize the same pending operation',
    () async {
      await pa.set('goal.calories', '1000');
      final second = _engine(a, server, 'device-a');
      final results = await Future.wait([
        ea.run({'goals'}),
        second.run({'goals'}),
      ]);
      expect(results.every((result) => result.completed), isTrue);
      expect(server.accepted, 1);
    },
  );

  test(
    'edit during own acknowledged upload remains queued without a false conflict',
    () async {
      await pa.set('goal.calories', '1000');
      server.beforeReturn = () async {
        await pa.set('goal.calories', '1800');
      };
      final result = await ea.run({'goals'});
      expect(result.completed, isFalse);
      expect(result.pending, 1);
      expect(result.conflicts, 0);
      expect(await pa.get('goal.calories'), '1800');
      expect((await ea.run({'goals'})).completed, isTrue);
      expect((await eb.run({'goals'})).completed, isTrue);
      expect(await pb.get('goal.calories'), '1800');
    },
  );

  test(
    'unsupported decrypted payload version rolls back application and cursor',
    () async {
      await pa.set('goal.calories', '1000');
      await ea.run({'goals'});
      final row = server.records.values.single;
      final payload = row['payload'] as Map;
      final clear = jsonDecode(payload['clear'] as String) as Map;
      ((clear['snapshot'] as Map)['data'] as Map)['schema'] = 'future-version';
      payload['clear'] = jsonEncode(clear);
      expect((await eb.run({'goals'})).completed, isFalse);
      expect(await pb.get('goal.calories'), isNull);
      expect(await eb.journal.cursor('goals'), 0);
    },
  );

  for (final cancel in [true, false]) {
    testWidgets(
      'conflict editor real taps ${cancel ? 'cancel without writes' : 'accept cloud preserving local preimage'}',
      (tester) async {
        final prepared = await tester.runAsync(() async {
          await pa.set('goal.calories', '1000');
          await ea.run({'goals'});
          await pb.set('goal.calories', '2000');
          await eb.run({'goals'});
          return true;
        });
        expect(prepared, true);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cloudRestoreConsentStateProvider.overrideWith(
                (ref) async => const CloudRestoreConsentState(
                  availability: CloudRestoreConsentAvailability.available,
                  ownerId: 'owner',
                  grantedScopes: {CloudRestoreScope.goals},
                ),
              ),
              cloudRestoreConflictServiceProvider.overrideWithValue(
                CloudRestoreConflictService(() async => eb),
              ),
              cloudManualSyncStatusProvider.overrideWith(
                (ref) => CloudManualSyncStatusController(
                  preferences: pb,
                  runSync: () async => const CloudManualSyncResult(
                    disposition: CloudManualSyncDisposition.unavailable,
                  ),
                  cloudAvailable: true,
                  ownerId: 'owner',
                ),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: const Scaffold(body: CloudRestoreConflictControls()),
            ),
          ),
        );
        // Consent is asynchronous; wait for the authoritative fixture before
        // tapping, just as the real control remains disabled while loading.
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('cloud-restore-review-conflicts')),
        );
        for (
          var i = 0;
          i < 50 && find.bySubtype<AlertDialog>().evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(find.bySubtype<AlertDialog>(), findsOneWidget);
        expect(find.textContaining('1000 kcal'), findsOneWidget);
        expect(find.textContaining('2000 kcal'), findsOneWidget);
        await tester.tap(
          cancel
              ? find.text('Cancel')
              : find.byKey(const Key('restore-use-cloud')),
        );
        for (var i = 0; i < 30; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        final stored = await tester.runAsync(() => pb.get('goal.calories'));
        expect(stored, cancel ? '2000' : '1000');
        if (cancel) {
          expect(
            await tester.runAsync(() => eb.conflicts({'goals'})),
            hasLength(1),
          );
        } else {
          expect(
            (await tester.runAsync(
              () => eb.journal.entries('goals'),
            ))!.single.recovery,
            isNotNull,
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
      },
    );
  }

  testWidgets('printed label review renders both witnesses and accepts cloud', (
    tester,
  ) async {
    final peer = (await tester.runAsync(
      () => _seedPrintedLabelReview(a, b, server),
    ))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudRestoreConsentStateProvider.overrideWith(
            (ref) async => const CloudRestoreConsentState(
              availability: CloudRestoreConsentAvailability.available,
              ownerId: 'owner',
              grantedScopes: {CloudRestoreScope.nutrition},
            ),
          ),
          cloudRestoreConflictServiceProvider.overrideWithValue(
            CloudRestoreConflictService(() async => peer),
          ),
          cloudManualSyncStatusProvider.overrideWith(
            (ref) => CloudManualSyncStatusController(
              preferences: pb,
              runSync: () async => const CloudManualSyncResult(
                disposition: CloudManualSyncDisposition.unavailable,
              ),
              cloudAvailable: true,
              ownerId: 'owner',
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: CloudRestoreConflictControls()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cloud-restore-review-conflicts')));
    for (
      var i = 0;
      i < 50 && find.bySubtype<AlertDialog>().evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.textContaining('Reviewed device label'), findsOneWidget);
    expect(find.textContaining('Sidecar fixture market'), findsOneWidget);
    expect(
      find.textContaining('Printed sugar alcohols (polyols) · 4 g'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Printed sugar alcohols (polyols) · 2 g'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('restore-use-cloud')));
    for (
      var i = 0;
      i < 50 && find.text('Saved versions verified.').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Saved versions verified.'), findsOneWidget);
    final food = await tester.runAsync(() => b.select(b.foods).getSingle());
    expect(StoredPrintedLabelNutrition.readFood(food!)?.polyolsGrams, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });
}

CloudRestoreV2Engine _engine(
  AppDatabase db,
  _ModelServer server,
  String device, {
  bool Function()? current,
  int pageSize = 1,
  bool withSidecars = false,
}) => CloudRestoreV2Engine(
  database: db,
  ownerId: 'owner',
  deviceId: device,
  keyId: 'test-key',
  cipher: const _TransparentTestCipher(),
  transport: withSidecars ? _SidecarModelTransport(server) : server,
  nutritionSidecarKey: withSidecars
      ? Uint8List.fromList(List.filled(32, 3))
      : null,
  ownerIsCurrent: current ?? () => true,
  pageSize: pageSize,
);

Future<CloudRestoreV2Engine> _seedPrintedLabelReview(
  AppDatabase sourceDatabase,
  AppDatabase deviceDatabase,
  _ModelServer server, {
  bool Function()? current,
}) async {
  final source = _engine(
    sourceDatabase,
    server,
    'label-source',
    withSidecars: true,
  );
  await _addSidecarFixture(sourceDatabase);
  expect((await source.run({'nutrition'})).completed, isTrue);
  server.dropBaseLabelAttachments();
  final device = _engine(
    deviceDatabase,
    server,
    'label-device',
    withSidecars: true,
    current: current,
  );
  expect((await device.run({'nutrition'})).completed, isTrue);
  final food = await deviceDatabase.select(deviceDatabase.foods).getSingle();
  final different = ConfirmedPrintedLabelNutrition(
    printedBasis: ProductLabelBasis.per100Grams,
    carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
    declaredCarbohydratesGrams: 20,
    polyolsGrams: 4,
    marketDeclaration: 'Reviewed device label',
  );
  final encoded = StoredPrintedLabelNutrition.encodeFood(
    different,
    quantity: food.servingSize,
    unit: food.servingUnit,
    revision: food.revision,
  );
  await (deviceDatabase.update(deviceDatabase.foods)
        ..where((row) => row.id.equals(food.id)))
      .write(FoodsCompanion(printedLabelNutritionJson: Value(encoded)));
  // Begin at an already recorded competing sidecar; both exact witnesses
  // came from the real snapshot/attachment codecs in the ordinary engine.
  final row = (await device.journal.entries(
    'nutrition_printed_label_sidecars',
  )).single;
  row.conflict = row.recovery;
  await device.journal.save(row);
  return device;
}

Future<int> _addSidecarFixture(AppDatabase database) =>
    FoodRepository(database).addFood(
      name: 'Sidecar fixture package',
      category: 'test',
      calories: 110,
      protein: 4,
      carbs: 23,
      fiber: 3,
      fats: 1,
      servingSize: 100,
      servingUnit: 'g',
      isCustom: true,
      printedLabelNutrition: _sidecarFixtureLabel(),
    );

ConfirmedPrintedLabelNutrition _sidecarFixtureLabel() =>
    ConfirmedPrintedLabelNutrition(
      printedBasis: ProductLabelBasis.per100Grams,
      carbohydrateBasis: PrintedCarbohydrateBasis.excludesFiber,
      declaredCarbohydratesGrams: 20,
      polyolsGrams: 2,
      marketDeclaration: 'Sidecar fixture market',
    );

final class _TransparentTestCipher implements CloudPayloadCipher {
  const _TransparentTestCipher();
  @override
  bool get isAvailable => true;
  @override
  Future<Map<String, Object?>> encrypt(Map<String, Object?> value) async => {
    'clear': jsonEncode(value),
  };
  @override
  Future<Map<String, Object?>> decrypt(Map<String, Object?> value) async =>
      Map<String, Object?>.from(jsonDecode(value['clear']! as String) as Map);
}

final class _ModelServer implements CloudRestoreV2Transport {
  int version = 2, calls = 0, sequence = 0, accepted = 0;
  int? failAtCall;
  bool granted = true, loseResponse = false;
  Future<void> Function()? beforeReturn;
  List<Map<String, Object?>> Function(List<Map<String, Object?>>)?
  transformReceipts;
  final records = <String, Map<String, Object?>>{};
  final receipts = <String, Map<String, Object?>>{};
  final fingerprints = <String, String>{};
  final seen = <Map<String, Object?>>[];
  late final sidecars = _ModelServer();
  bool dropFirstSidecarWriteResponse = false;
  bool concurrentFirstSidecarWrite = false;
  bool sidecarsAvailable = true;
  Set<String> sidecarKinds = const {
    'food_label',
    'meal_item_label',
    'closed_day',
  };
  Future<void> Function()? inspectBeforeSidecar;

  void dropBaseLabelAttachments() {
    for (final key in records.keys.toList()) {
      final record = records[key]!;
      final payload = record['payload']! as Map;
      final clear = jsonDecode(payload['clear'] as String) as Map;
      clear.remove('printed_label_attachment');
      records[key] = {
        ...record,
        'payload': {...payload, 'clear': jsonEncode(clear)},
        'server_revision': (record['server_revision']! as int) + 1,
        'change_sequence': ++sequence,
      };
    }
  }

  @override
  Future<Map<String, Object?>> capabilities() async => {
    'protocol_version': version,
    'scopes': ['nutrition', 'goals'],
  };
  @override
  Future<Map<String, Object?>> consent() async => {
    for (final scope in ['nutrition', 'goals'])
      scope: {'granted': granted, 'policy_version': '1'},
  };
  @override
  Future<Map<String, Object?>> exchange({
    required String deviceId,
    required String scope,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
  }) async {
    calls++;
    if (calls == failAtCall) throw StateError('Synthetic network interruption');
    if (!granted) throw StateError('consent revoked');
    final results = <Map<String, Object?>>[];
    for (final operation in operations) {
      seen.add(Map<String, Object?>.from(operation));
      final id = operation['operation_id']! as String;
      final fp = jsonEncode(operation);
      if (receipts.containsKey(id)) {
        if (fingerprints[id] != fp) throw StateError('idempotency collision');
        results.add({...receipts[id]!, 'replayed': true});
        continue;
      }
      final key =
          '$scope:${operation['record_type']}:${operation['record_id']}';
      final old = records[key];
      final revision = old?['server_revision'] ?? 0;
      final conflict =
          revision != operation['expected_revision'] ||
          (old?['deleted'] == true && operation['mutation'] == 'upsert');
      final receipt = <String, Object?>{
        'operation_id': id,
        'outcome': conflict ? 'conflict' : 'accepted',
        'server_revision': conflict ? revision : (revision as int) + 1,
        'replayed': false,
      };
      if (conflict) {
        receipt['current_record'] = old;
      } else {
        accepted++;
        sequence++;
        records[key] = {
          'owner_id': 'owner',
          'scope': scope,
          'record_type': operation['record_type'],
          'record_id': operation['record_id'],
          'server_revision': (revision as int) + 1,
          'change_sequence': sequence,
          'deleted': operation['mutation'] == 'delete',
          'payload_version': operation['payload_version'],
          'payload': operation['payload'],
          'mutation': operation['mutation'],
        };
      }
      fingerprints[id] = fp;
      receipts[id] = receipt;
      results.add(receipt);
    }
    final matching =
        records.values
            .where(
              (r) =>
                  r['scope'] == scope &&
                  (r['change_sequence']! as int) > cursor,
            )
            .toList()
          ..sort(
            (a, b) => (a['change_sequence']! as int).compareTo(
              b['change_sequence']! as int,
            ),
          );
    final page = matching.take(limit).toList();
    final hook = beforeReturn;
    beforeReturn = null;
    await hook?.call();
    if (loseResponse) {
      loseResponse = false;
      throw StateError('network lost after commit');
    }
    return {
      'protocol_version': 2,
      'scope': scope,
      'receipts': transformReceipts?.call(results) ?? results,
      'records': page,
      'cursor': page.isEmpty ? cursor : page.last['change_sequence'],
      'has_more': matching.length > page.length,
    };
  }
}

final class _SidecarModelTransport
    implements CloudRestoreV2Transport, CloudNutritionSidecarTransport {
  _SidecarModelTransport(this.base);
  final _ModelServer base;

  @override
  Future<Map<String, Object?>> capabilities() => base.capabilities();
  @override
  Future<Map<String, Object?>> consent() => base.consent();
  @override
  Future<Map<String, Object?>> exchange({
    required String deviceId,
    required String scope,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
  }) => base.exchange(
    deviceId: deviceId,
    scope: scope,
    cursor: cursor,
    operations: operations,
    limit: limit,
  );
  @override
  Future<Set<String>> nutritionSidecarKinds() async {
    await base.inspectBeforeSidecar?.call();
    return base.sidecarsAvailable ? base.sidecarKinds : const {};
  }

  @override
  Future<Map<String, Object?>> exchangeNutritionSidecars({
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
  }) async {
    if (base.concurrentFirstSidecarWrite && operations.isNotEmpty) {
      base.concurrentFirstSidecarWrite = false;
      final operation = operations.first;
      await base.sidecars.exchange(
        deviceId: 'concurrent-other-peer',
        scope: 'nutrition',
        cursor: cursor,
        limit: limit,
        operations: [
          {
            ...operation,
            'operation_id': '00000000-0000-4000-8000-000000000001',
            'record_type': operation['record_kind'],
          },
        ],
      );
    }
    if (base.dropFirstSidecarWriteResponse && operations.isNotEmpty) {
      base.dropFirstSidecarWriteResponse = false;
      base.sidecars.loseResponse = true;
    }
    final response = await base.sidecars.exchange(
      deviceId: deviceId,
      scope: 'nutrition',
      cursor: cursor,
      limit: limit,
      operations: [
        for (final operation in operations)
          {...operation, 'record_type': operation['record_kind']},
      ],
    );
    Map<String, Object?> convert(Map record) => {
      ...Map<String, Object?>.from(record),
      'record_kind': record['record_type'],
    };
    return {
      ...response,
      'protocol_version': 1,
      'records': [
        for (final record in response['records']! as List)
          convert(record as Map),
      ],
      'receipts': [
        for (final raw in response['receipts']! as List)
          {
            ...Map<String, Object?>.from(raw as Map),
            if (raw['current_record'] case final Map record)
              'current_record': convert(record),
          },
      ],
    };
  }
}

final class _RestoreAggregateCounter extends QueryInterceptor {
  int rows = 0, selects = 0;
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final result = await executor.runSelect(statement, args);
    if (RegExp(
      r'FROM\s+"?(?:meals|meal_items)"?',
      caseSensitive: false,
    ).hasMatch(statement)) {
      rows += result.length;
      selects++;
    }
    return result;
  }
}

/// CAS/receipt model to exercise Flutter recovery with the actual SQLite
/// repositories and journal, independent from hosted and platform acceptance.
final class _CustomDiaryModel extends _ModelServer
    implements CloudCustomDiarySlotsTransport {
  final customRecords = <String, Map<String, Object?>>{};
  final customReceipts = <String, Map<String, Object?>>{};
  final customSeen = <Map<String, Object?>>[];
  final _downloadKinds = <String, List<String>>{};
  var _sequence = 0;
  bool dropFirstCustomWrite = false;
  bool rejectKeyVersion = false;
  int maximumRecordBytes = 65536;

  List<String> firstRecordKindsFor(String deviceId) =>
      _downloadKinds[deviceId] ?? const [];

  @override
  Future<Map<String, Object?>> customDiarySlotsCapabilities() async => {
    'protocol_version': 1,
    'scope': 'nutrition',
    'consent_policy_version': '1',
    'record_kinds': ['slot_layout', 'slot_meal'],
    'max_batch_size': 100,
    'max_batch_bytes': 4194304,
    'max_page_size': 100,
    'max_record_bytes': maximumRecordBytes,
  };

  @override
  Future<Map<String, Object?>> syncCustomDiarySlots({
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
    required String keyId,
  }) async {
    if (rejectKeyVersion) throw const CloudCustomDiaryKeyMismatch();
    final sent = <Map<String, Object?>>[];
    for (final op in operations) {
      final token = op['operation_id']! as String;
      final id = op['record_id']! as String;
      customSeen.add(op);
      final prior = customReceipts[token];
      if (prior != null) {
        sent.add({...prior, 'replayed': true});
        continue;
      }
      final current = customRecords[id];
      final revision = (current?['server_revision'] as int?) ?? 0;
      final accepted = op['expected_revision'] == revision;
      final receipt = {
        'operation_id': token,
        'outcome': accepted ? 'accepted' : 'conflict',
        'server_revision': accepted ? revision + 1 : revision,
        'replayed': false,
        if (!accepted) 'current_record': current,
      };
      if (accepted) {
        customRecords[id] = {
          'owner_id': 'owner',
          'record_kind': op['record_kind'],
          'record_id': id,
          'server_revision': revision + 1,
          'change_sequence': ++_sequence,
          'mutation': op['mutation'],
          'payload': op['payload'],
        };
      }
      customReceipts[token] = receipt;
      sent.add(receipt);
    }
    if (dropFirstCustomWrite && operations.isNotEmpty) {
      dropFirstCustomWrite = false;
      throw StateError('synthetic response lost after commit');
    }
    final ordered =
        customRecords.values
            .where((row) => (row['change_sequence']! as int) > cursor)
            .toList()
          ..sort(
            (a, b) => (a['change_sequence']! as int).compareTo(
              b['change_sequence']! as int,
            ),
          );
    final returned = ordered.take(limit).toList();
    (_downloadKinds[deviceId] ??= []).addAll(
      returned.map((record) => record['record_kind']! as String),
    );
    return {
      'protocol_version': 1,
      'scope': 'nutrition',
      'key_version': 1,
      'receipts': sent,
      'records': returned,
      'cursor': returned.isEmpty ? cursor : returned.last['change_sequence'],
      'has_more': ordered.length > returned.length,
    };
  }
}
