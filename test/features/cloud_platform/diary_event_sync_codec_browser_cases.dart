part of 'web_diary_browser_test.dart';

const _diaryEventOwner = '11111111-1111-1111-1111-111111111111';
const _diaryEventEpoch = '22222222-2222-2222-2222-222222222222';
const _diaryEventUuid = '33333333-3333-3333-3333-333333333333';
const _diaryEventOperation = '44444444-4444-4444-4444-444444444444';

DiaryEventSyncCodec _diaryCodec(
  DiaryEventSyncScope scope, {
  String owner = _diaryEventOwner,
  String epoch = _diaryEventEpoch,
}) => DiaryEventSyncCodec(
  ownerId: owner,
  scope: scope,
  epoch: epoch,
  scopeKey: Uint8List.fromList(List.generate(32, (index) => index)),
  primitive: webDiaryCrypto()!,
);

DiaryDayEvidence _diaryEvidence() => DiaryDayEvidence.capture(
  const DiaryDayPolicy.calendar().resolve(
    occurredAt: DateTime.utc(2026, 11, 21, 1, 30, 4, 56),
    selectedDate: DateTime(2026, 11, 20),
  ),
  observedOffset: const Duration(hours: 3),
  observedZoneId: 'Asia/Amman',
);

void _diaryEventSyncCodecCases() {
  test('opaque water key interoperates and scopes all evidence', () async {
    final writer = _diaryCodec(DiaryEventSyncScope.waterEvidence);
    final peer = _diaryCodec(DiaryEventSyncScope.waterEvidence);
    final recordKey = writer.recordKeyFor(_diaryEventUuid);
    expect(
      recordKey,
      '6076896674c8964512f72c888bbf3a71efca31249424cca2e03cbb28b6f51d07',
    );
    final entry = await writer.put(
      eventUuid: _diaryEventUuid,
      operationId: _diaryEventOperation,
      expectedRevision: 2,
      evidence: _diaryEvidence(),
    );
    expect(entry.keys.toSet(), {
      'operation_id',
      'record_key',
      'expected_revision',
      'mutation',
      'sealed',
    });
    expect(jsonEncode(entry), isNot(contains('Asia/Amman')));
    expect(jsonEncode(entry), isNot(contains('amountMl')));
    final sealed = entry['sealed']! as Map<String, Object?>;
    expect(sealed.keys.toSet(), {
      '_bil_cipher_v',
      'alg',
      'nonce',
      'ciphertext',
    });
    final received = await peer.open(
      recordKey: recordKey,
      recordRevision: 3,
      sealed: sealed,
    );
    expect(received.eventUuid, _diaryEventUuid);
    expect(received.operationId, _diaryEventOperation);
    expect(received.evidence.encode(), _diaryEvidence().encode());
    expect(received.evidence.dayKey, '2026-11-20');
    expect(received.evidence.eventInstant.millisecond, 56);
    expect(received.exerciseLine, isNull);

    await expectLater(
      peer.open(recordKey: recordKey, recordRevision: 4, sealed: sealed),
      throwsFormatException,
    );
    final protected = base64Url.decode(sealed['ciphertext']! as String);
    protected[0] ^= 1;
    await expectLater(
      peer.open(
        recordKey: recordKey,
        recordRevision: 3,
        sealed: {...sealed, 'ciphertext': base64Url.encode(protected)},
      ),
      throwsA(anything),
    );
    for (final other in [
      _diaryCodec(DiaryEventSyncScope.exerciseHistory),
      _diaryCodec(DiaryEventSyncScope.waterEvidence, owner: _diaryEventEpoch),
      _diaryCodec(DiaryEventSyncScope.waterEvidence, epoch: _diaryEventOwner),
    ]) {
      expect(other.recordKeyFor(_diaryEventUuid), isNot(recordKey));
      await expectLater(
        other.open(recordKey: recordKey, recordRevision: 3, sealed: sealed),
        throwsA(anything),
      );
    }
    expect(
      peer.delete(
        eventUuid: _diaryEventUuid,
        operationId: _diaryEventOperation,
        expectedRevision: 3,
      ),
      {
        'operation_id': _diaryEventOperation,
        'record_key': recordKey,
        'expected_revision': 3,
        'mutation': 'delete',
        'sealed': null,
      },
    );
  });

  test(
    'exercise encrypts the exact supported occurrence and excludes notes',
    () async {
      final codec = _diaryCodec(DiaryEventSyncScope.exerciseHistory);
      final evidence = _diaryEvidence();
      final common = <String, Object?>{
        'id': 'routine',
        'recordedAt': evidence.eventInstant.toIso8601String(),
        'eventUuid': _diaryEventUuid,
      };
      final supported = [
        {...common, 'name': 'Brisk walk', 'minutes': 20},
        {
          ...common,
          'name': 'Brisk walk',
          'minutes': 20,
          'estimatedCaloriesKcal': 113,
          'met': 4.3,
          'calorieEstimate': 'met',
          'affectsCalorieBudget': false,
        },
        {
          ...common,
          'kind': 'trusted_workout_routine',
          'title': 'Strength',
          'durationMinutes': null,
          'source': 'https://example.test/routine',
        },
        {
          ...common,
          'kind': 'custom_workout_routine',
          'title': 'Recovery',
          'movementCount': 2,
          'movementIds': ['first', 'second'],
        },
      ];
      for (final line in supported) {
        final outgoing = await codec.put(
          eventUuid: _diaryEventUuid,
          operationId: _diaryEventOperation,
          expectedRevision: 0,
          evidence: evidence,
          exerciseLine: line,
        );
        final incoming = await _diaryCodec(DiaryEventSyncScope.exerciseHistory)
            .open(
              recordKey: outgoing['record_key']! as String,
              recordRevision: 1,
              sealed: outgoing['sealed']! as Map<String, Object?>,
            );
        expect(incoming.exerciseLine, line);
      }
      for (final invalid in [
        {...supported.first, 'dailyNote': 'private free text'},
        {
          ...supported.first,
          'recordedAt': DateTime.utc(2026).toIso8601String(),
        },
        {...supported[1], 'affectsCalorieBudget': true},
        {...supported.last, 'movementCount': 3},
      ]) {
        await expectLater(
          codec.put(
            eventUuid: _diaryEventUuid,
            operationId: _diaryEventOperation,
            expectedRevision: 0,
            evidence: evidence,
            exerciseLine: invalid,
          ),
          throwsFormatException,
        );
      }
      await expectLater(
        _diaryCodec(DiaryEventSyncScope.waterEvidence).put(
          eventUuid: _diaryEventUuid,
          operationId: _diaryEventOperation,
          expectedRevision: 0,
          evidence: evidence,
          exerciseLine: supported.first,
        ),
        throwsFormatException,
      );
    },
  );
}
