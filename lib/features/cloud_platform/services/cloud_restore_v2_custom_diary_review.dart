part of 'cloud_restore_v2_engine.dart';

typedef _CustomDiaryConflict = ({
  CloudNutritionSnapshot remote,
  CloudNutritionSnapshot? local,
  String token,
});

extension _CustomDiaryReview on CloudRestoreV2Engine {
  Future<_CustomDiaryConflict> _previewCustomDiaryConflict(
    RestoreJournalEntry row,
  ) async {
    await _authorized(_customDiaryNutrition);
    final key = _nutritionSidecarKey!;
    final layoutCodec = _customDiaryLayoutCodec(key);
    return database.transaction(() async {
      final latest = await journal.entry(row.key);
      if (latest?.conflict == null) {
        throw const _RestoreFailure('custom_diary_conflict_changed');
      }
      final local = await _captureCustomDiary(key, layoutCodec);
      final remote = await _readCustomDiaryRecord(
        latest!.conflict!,
        key,
        layoutCodec,
      );
      final current = local[row.id];
      final layout = local[layoutCodec.recordId]!.layout!;
      _guard();
      return (
        remote: _customDiaryReviewSnapshot(remote, layout),
        local: current == null
            ? null
            : _customDiaryReviewSnapshot(current, layout),
        token: _customDiaryReviewToken(latest, current, layout.fingerprint),
      );
    });
  }

  String _customDiaryReviewToken(
    RestoreJournalEntry row,
    _CustomDiaryValue? current,
    String layoutFingerprint,
  ) => sha256
      .convert(
        utf8.encode(
          jsonEncode(
            _canonical([
              ownerId,
              keyId,
              row.key,
              row.revision,
              row.conflict,
              row.pending,
              current?.fingerprint,
              layoutFingerprint,
            ]),
          ),
        ),
      )
      .toString();

  CloudNutritionSnapshot _customDiaryReviewSnapshot(
    _CustomDiaryValue value,
    CloudCustomMealSlotLayout localLayout,
  ) {
    final meal = value.meal;
    final layout = value.layout;
    final slot = localLayout.definitions
        .where((item) => item.id == meal?.slotId)
        .firstOrNull;
    final mealData = meal == null
        ? null
        : _sidecarObject(
            _sidecarObject(
              _sidecarObject(value.clear!['snapshot'])['data'],
            )['meal'],
          );
    return CloudNutritionSnapshot(
      scope: _customDiaryNutrition,
      type: value.kind,
      id: value.id,
      deleted: value.mutation == 'clear',
      data: {
        'compatible': meal == null || slot != null,
        if (layout != null)
          'slots': [
            for (final entry in layout.definitions)
              {'name': entry.name, 'archived': entry.archived},
          ],
        if (mealData != null)
          'meal': {
            'name': mealData['name'],
            'dayKey': mealData['dayKey'],
            'slotName': ?slot?.name,
            'slotArchived': ?slot?.archived,
          },
      },
    );
  }

  Future<void> _resolveCustomDiaryConflict(
    RestoreJournalEntry row, {
    required bool keepLocal,
    required String? expectedToken,
  }) async {
    await _authorized(_customDiaryNutrition);
    final transport = this.transport;
    if (transport is! CloudCustomDiarySlotsTransport ||
        expectedToken == null ||
        expectedToken.isEmpty) {
      throw const _RestoreFailure('custom_diary_review_required');
    }
    final key = _nutritionSidecarKey!;
    final layoutCodec = _customDiaryLayoutCodec(key);
    final record = row.conflict!;
    if (!keepLocal) {
      await _checkCustomDiaryCloudVersion(
        transport as CloudCustomDiarySlotsTransport,
        row,
        record,
      );
    }
    await _authorized(_customDiaryNutrition);
    await database.transaction(() async {
      _guard();
      final latest = await journal.entry(row.key);
      if (latest?.conflict == null) {
        throw const _RestoreFailure('custom_diary_conflict_changed');
      }
      final local = await _captureCustomDiary(key, layoutCodec);
      final current = local[row.id];
      final localLayout = local[layoutCodec.recordId]!.layout!;
      if (_customDiaryReviewToken(latest!, current, localLayout.fingerprint) !=
          expectedToken) {
        throw const _RestoreFailure('custom_diary_conflict_changed');
      }
      final remote = await _readCustomDiaryRecord(
        latest.conflict!,
        key,
        layoutCodec,
      );
      if (remote.layout case final target?) {
        final items = _combineCustomDiaryDefinitions(
          keepLocal ? localLayout.definitions : target.definitions,
          keepLocal ? target.definitions : localLayout.definitions,
        );
        await journal.preserve(row.key, {
          'payload': await layoutCodec.seal(localLayout),
        });
        await _customSlotRepository.applyCustomSlotsInCurrentTransaction(
          ownerId: ownerId,
          ownerIsCurrent: ownerIsCurrent,
          definitions: items,
          expectedLocal: localLayout.definitions,
        );
      } else if (!keepLocal) {
        final meal = remote.meal!;
        if (!localLayout.definitions.any((item) => item.id == meal.slotId)) {
          throw const _RestoreFailure('custom_diary_layout_pending');
        }
        if (current != null) {
          await journal.preserve(row.key, {
            'payload': {
              ...await cipher.encrypt(current.clear!),
              'key_id': keyId,
            },
          });
        }
        await codec.applyCustomDiaryMeal(meal);
      } else if (current == null) {
        throw const _RestoreFailure('custom_diary_local_missing');
      }
      _guard();
      latest.revision = latest.conflict!['server_revision']! as int;
      latest.baseline = remote.fingerprint;
      latest.clearPending();
      latest.conflict = null;
      latest.recovery = null;
      await journal.save(latest);
    });
  }

  /// A selection never removes an independent slot from the other device.
  List<DiaryCustomMealSlotDefinition> _combineCustomDiaryDefinitions(
    List<DiaryCustomMealSlotDefinition> preferred,
    List<DiaryCustomMealSlotDefinition> alternate,
  ) {
    final ids = preferred.map((slot) => slot.id).toSet();
    final preserved = alternate.where((slot) => !ids.contains(slot.id));
    return [
      for (
        var anchor = 0;
        anchor <= legacyDiaryMealSlotIds.length;
        anchor++
      ) ...[
        ...preferred.where((slot) => slot.legacySlotsBefore == anchor),
        ...preserved.where((slot) => slot.legacySlotsBefore == anchor),
      ],
    ];
  }

  Future<void> _checkCustomDiaryCloudVersion(
    CloudCustomDiarySlotsTransport wire,
    RestoreJournalEntry row,
    Map<String, Object?> expected,
  ) async {
    // The expected sequence is unique for the account. If its record was
    // replaced, the first row after this edge either differs or is absent.
    final sequence = expected['change_sequence']! as int;
    final revision = expected['server_revision']! as int;
    await _authorized(_customDiaryNutrition);
    final response = await wire.syncCustomDiarySlots(
      deviceId: deviceId,
      cursor: sequence - 1,
      operations: const [],
      limit: 1,
      keyId: keyId,
    );
    _guard();
    final records = response['records'];
    if (response['protocol_version'] == 1 &&
        response['scope'] == _customDiaryNutrition &&
        response['cursor'] == sequence &&
        records is List &&
        records.length == 1) {
      final record = _sidecarObject(records.single);
      if (record['record_id'] == row.id &&
          record['record_kind'] == row.type &&
          record['server_revision'] == revision &&
          jsonEncode(_canonical(record)) == jsonEncode(_canonical(expected))) {
        return;
      }
    }
    throw const _RestoreFailure('custom_diary_conflict_changed');
  }
}
