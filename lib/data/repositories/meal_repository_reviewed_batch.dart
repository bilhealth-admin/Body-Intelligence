part of 'meal_repository.dart';

typedef ReviewedMealBatchItem = ({
  int foodId,
  double quantity,
  bool quantityInGrams,
  DocumentedFoodCountSelection? documentedCount,
});

typedef ReviewedMealBatchDayTarget = ({
  DateTime date,
  DiaryDayEvidence? dayEvidence,
});

final class ReviewedMealBatchReceipt {
  ReviewedMealBatchReceipt._(
    _ReviewedMealBatchJournal journal,
    List<MealItem> rows, {
    required this.replayed,
  }) : operationId = journal.operationId,
       mealId = journal.mealId,
       undone = journal.undone,
       items = List.unmodifiable(rows),
       itemIds = List.unmodifiable(rows.map((row) => row.id));

  final String operationId;
  final int mealId;
  final bool replayed;
  final bool undone;
  final List<MealItem> items;
  final List<int> itemIds;
}

extension ReviewedMealBatchWrites on MealRepository {
  /// Resolves an interrupted checkout without changing the diary.
  Future<ReviewedMealBatchReceipt?> readReviewedMealBatchReceipt({
    required String operationId,
    required DateTime date,
    required String mealType,
  }) async {
    final scope = CoachMealOwnerScope(
      ownerId: _database.localOwnerId,
      isCurrent: () => true,
    );
    final key = _reviewedBatchKey(operationId, mealType);
    return _database.transaction(() async {
      final journal = await _readReviewedBatch(key, operationId, scope);
      if (journal == null) return null;
      journal.requireDestination(dayKeyFor(date), mealType);
      return ReviewedMealBatchReceipt._(
        journal,
        await _readReviewedBatchItems(journal, scope),
        replayed: true,
      );
    });
  }

  /// Uses the same portion calculation and evidence as the eventual write.
  Future<double?> previewReviewedFoodCalories({
    required int foodId,
    required double quantity,
    required bool quantityInGrams,
    DocumentedFoodCountSelection? documentedCount,
  }) async {
    _validateQuantity(quantity);
    final food = await _activeFood(foodId);
    final portion = _mealFoodPortionValues(
      food,
      quantity,
      quantityInGrams: quantityInGrams,
      documentedCount: documentedCount,
    );
    final calories = portion.calories.value;
    if (!calories.isFinite || calories < 0) return null;
    const nutrient = TrackedNutrient.calories;
    final mask = portion.nutrientEvidenceMask.value;
    final known = portion.foodEvidenceJson.value != null
        ? NutrientEvidenceMask.contains(mask, nutrient)
        : NutrientEvidenceMask.isKnown(
            mask: mask,
            source: portion.foodSourceSnapshot.value,
            nutrient: nutrient,
            value: calories,
          );
    return known ? calories : null;
  }

  /// Each row gets its own serving snapshot. The journal and rows commit together.
  Future<ReviewedMealBatchReceipt> checkoutReviewedMealBatch({
    required String operationId,
    required DateTime date,
    required String mealType,
    required List<ReviewedMealBatchItem> items,
    required bool Function() isCurrent,
    DiaryDayEvidence? dayEvidence,
  }) async {
    final scope = CoachMealOwnerScope(
      ownerId: _database.localOwnerId,
      isCurrent: isCurrent,
    );
    scope.check(_database.localOwnerId);
    final reviewed = _snapshotReviewedBatchItems(items);
    final receipt = await _database.transaction(
      () => _checkoutReviewedMealBatchInTransaction(
        operationId: operationId,
        date: date,
        mealType: mealType,
        items: reviewed,
        dayEvidence: dayEvidence,
        scope: scope,
      ),
    );
    scope.check(_database.localOwnerId, committed: true);
    return receipt;
  }

  /// Saves the same reviewed list into the selected meal on 1–7 local days.
  /// One durable operation binds the complete destination set and supports
  /// replay with the same operation ID even after the database is reopened.
  Future<Map<String, ReviewedMealBatchReceipt>>
  checkoutReviewedMealBatchForDays({
    required String operationId,
    required String mealType,
    required List<ReviewedMealBatchItem> items,
    required List<ReviewedMealBatchDayTarget> targets,
    required bool Function() isCurrent,
  }) async {
    final scope = CoachMealOwnerScope(
      ownerId: _database.localOwnerId,
      isCurrent: isCurrent,
    );
    scope.check(_database.localOwnerId);
    if (targets.isEmpty || targets.length > 7) {
      throw ArgumentError('Choose between 1 and 7 local diary dates.');
    }
    final days = <String, ReviewedMealBatchDayTarget>{};
    for (final target in targets) {
      final local = target.date.toLocal();
      if (local.year < 1 || local.year > 9999) {
        throw ArgumentError('Invalid local diary date.');
      }
      final date = DateTime(local.year, local.month, local.day);
      final day = dayKeyFor(date);
      if (days.containsKey(day)) {
        throw ArgumentError('Choose distinct local diary dates.');
      }
      final evidence = target.dayEvidence;
      if (evidence != null && evidence.dayKey != day) {
        throw const CoachMealConflict(CoachMealConflictReason.invalidEvidence);
      }
      days[day] = (date: date, dayEvidence: evidence);
    }
    final orderedDays = days.keys.toList()..sort();
    final reviewed = _snapshotReviewedBatchItems(items);
    final groupKey = '${_reviewedBatchKey(operationId, mealType)}.multiDay';
    final groupIntent = _reviewedBatchDigest([mealType, ...orderedDays]);
    final preferences = PreferencesRepository(_database);
    final receipts = await _database.transaction(() async {
      final prior = await _coachAwait(() => preferences.get(groupKey), scope);
      if (prior != null && prior != groupIntent) {
        throw const CoachMealConflict(
          CoachMealConflictReason.operationMismatch,
        );
      }
      final completed = <String, ReviewedMealBatchReceipt>{};
      for (final day in orderedDays) {
        final target = days[day]!;
        final dayOperation =
            'multi-day-${_reviewedBatchDigest([operationId, day])}';
        completed[day] = await _checkoutReviewedMealBatchInTransaction(
          operationId: dayOperation,
          date: target.date,
          mealType: mealType,
          items: reviewed,
          dayEvidence: target.dayEvidence,
          scope: scope,
          expectExisting: prior != null,
        );
      }
      if (prior == null) {
        await _coachAwait(
          () =>
              preferences.setManyInCurrentTransaction({groupKey: groupIntent}),
          scope,
        );
      }
      scope.check(_database.localOwnerId);
      return Map<String, ReviewedMealBatchReceipt>.unmodifiable(completed);
    });
    scope.check(_database.localOwnerId, committed: true);
    return receipts;
  }

  /// Compensates only the exact versions created by this checkout.
  Future<ReviewedMealBatchReceipt> undoReviewedMealBatch({
    required String operationId,
    required DateTime date,
    required String mealType,
    required bool Function() isCurrent,
  }) async {
    final scope = CoachMealOwnerScope(
      ownerId: _database.localOwnerId,
      isCurrent: isCurrent,
    );
    scope.check(_database.localOwnerId);
    final key = _reviewedBatchKey(operationId, mealType);
    final day = dayKeyFor(date);
    final receipt = await _database.transaction(() async {
      final journal = await _readReviewedBatch(key, operationId, scope);
      if (journal == null) {
        throw const CoachMealConflict(CoachMealConflictReason.invalidJournal);
      }
      journal.requireDestination(day, mealType);
      final rows = await _readReviewedBatchItems(journal, scope);
      if (journal.undone) {
        return ReviewedMealBatchReceipt._(journal, rows, replayed: true);
      }

      await _requireCoachOpenDay(day, scope);
      final meal = await _coachAwait(
        () =>
            (_database.select(_database.meals)..where(
                  (row) =>
                      row.id.equals(journal.mealId) &
                      row.uuid.equals(journal.mealUuid) &
                      row.dayKey.equals(day) &
                      row.type.equals(mealType) &
                      row.deletedAt.isNull(),
                ))
                .getSingleOrNull(),
        scope,
      );
      if (meal == null) {
        throw const CoachMealConflict(CoachMealConflictReason.missingMeal);
      }
      for (final (index, row) in rows.indexed) {
        if (row.deletedAt != null || !journal.items[index].matches(row)) {
          throw const CoachMealConflict(CoachMealConflictReason.staleItem);
        }
      }

      // Drift persists DateTime at second precision.
      final now = DateTime.fromMillisecondsSinceEpoch(
        DateTime.now().millisecondsSinceEpoch ~/ 1000 * 1000,
      );
      final readback = <MealItem>[];
      for (final row in rows) {
        await _writeCoachItemVersion(
          row,
          MealItemsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            revision: Value(row.revision + 1),
            syncStatus: const Value('pendingDelete'),
          ),
          scope,
        );
        final actual = await _coachAwait(() => _mealItem(row.id), scope);
        final expected = row.copyWith(
          deletedAt: Value(now),
          revision: row.revision + 1,
        );
        if (!_sameCoachItem(expected, actual)) {
          throw const CoachMealConflict(
            CoachMealConflictReason.readbackUnavailable,
          );
        }
        readback.add(actual);
      }
      if (journal.createdMeal case final created?) {
        await _removeEmptyCoachBuckets([created], scope, now);
      }
      final undone = journal.compensated();
      await _writeReviewedBatch(key, undone, scope);
      return ReviewedMealBatchReceipt._(undone, readback, replayed: false);
    });
    scope.check(_database.localOwnerId, committed: true);
    return receipt;
  }
}

extension _ReviewedMealBatchStorage on MealRepository {
  List<ReviewedMealBatchItem> _snapshotReviewedBatchItems(
    List<ReviewedMealBatchItem> items,
  ) {
    final reviewed = List<ReviewedMealBatchItem>.unmodifiable(items);
    if (reviewed.isEmpty) throw ArgumentError('The reviewed batch is empty.');
    for (final row in reviewed) {
      _validateQuantity(row.quantity);
    }
    return reviewed;
  }

  Future<ReviewedMealBatchReceipt> _checkoutReviewedMealBatchInTransaction({
    required String operationId,
    required DateTime date,
    required String mealType,
    required List<ReviewedMealBatchItem> items,
    required DiaryDayEvidence? dayEvidence,
    required CoachMealOwnerScope scope,
    bool? expectExisting,
  }) async {
    final key = _reviewedBatchKey(operationId, mealType);
    final day = dayKeyFor(date);
    final digest = _reviewedBatchDigest([
      day,
      mealType,
      for (final row in items)
        [
          row.foodId,
          row.quantity,
          row.quantityInGrams,
          if (row.documentedCount case final count?)
            [
              count.count,
              count.serving.foodId,
              count.serving.foodName,
              count.serving.foodSource,
              count.serving.catalogVersion,
              count.serving.measure.id,
              count.serving.measure.label,
              count.serving.measure.amount,
              count.serving.measure.unit,
              count.serving.measure.grams,
            ],
        ],
    ]);
    final existing = await _readReviewedBatch(key, operationId, scope);
    if (expectExisting != null && expectExisting != (existing != null)) {
      throw const CoachMealConflict(CoachMealConflictReason.invalidJournal);
    }
    if (existing != null) {
      existing.requireDestination(day, mealType);
      if (existing.digest != digest) {
        throw const CoachMealConflict(
          CoachMealConflictReason.operationMismatch,
        );
      }
      return ReviewedMealBatchReceipt._(
        existing,
        await _readReviewedBatchItems(existing, scope),
        replayed: true,
      );
    }

    final slot = await _coachAwait(
      () => _requireWritableMealSlot(mealType),
      scope,
    );
    await _requireCoachOpenDay(day, scope);
    final created = <Meal>[];
    final meal = await _coachDestination(
      date: date,
      type: mealType,
      scope: scope,
      createdMeals: created,
      displayName: slot.displayName,
    );
    final rows = <MealItem>[];
    for (final row in items) {
      final id = await _coachAwait(
        () => _insertReviewedFood(
          mealId: meal.id,
          foodId: row.foodId,
          quantity: row.quantity,
          quantityInGrams: row.quantityInGrams,
          documentedCount: row.documentedCount,
          dayEvidence: dayEvidence,
        ),
        scope,
      );
      rows.add(await _coachAwait(() => _mealItem(id), scope));
    }
    final journal = _ReviewedMealBatchJournal(
      operationId: operationId,
      ownerKey: _coachOwnerKey,
      digest: digest,
      mealId: meal.id,
      mealUuid: meal.uuid,
      day: day,
      mealType: mealType,
      createdMeal: created.singleOrNull,
      items: rows.map(_ReviewedMealBatchItemStamp.fromItem).toList(),
      undone: false,
    );
    await _writeReviewedBatch(key, journal, scope);
    return ReviewedMealBatchReceipt._(journal, rows, replayed: false);
  }

  String _reviewedBatchKey(String operationId, String mealType) {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_:-]{0,127}$').hasMatch(operationId)) {
      throw ArgumentError.value(operationId, 'operationId');
    }
    if (!isDiaryMealSlotId(mealType)) {
      throw ArgumentError.value(mealType, 'mealType', 'Unsupported meal type');
    }
    return 'reviewedMealBatchV1.$_coachOwnerKey.$operationId';
  }

  Future<_ReviewedMealBatchJournal?> _readReviewedBatch(
    String key,
    String operationId,
    CoachMealOwnerScope scope,
  ) async {
    final raw = await _coachAwait(
      () => PreferencesRepository(_database).get(key),
      scope,
    );
    if (raw == null) return null;
    final journal = _ReviewedMealBatchJournal.decode(raw);
    if (journal.ownerKey != _coachOwnerKey ||
        journal.operationId != operationId) {
      throw const CoachMealConflict(CoachMealConflictReason.invalidJournal);
    }
    return journal;
  }

  Future<void> _writeReviewedBatch(
    String key,
    _ReviewedMealBatchJournal journal,
    CoachMealOwnerScope scope,
  ) => _coachAwait(
    () => PreferencesRepository(
      _database,
    ).setManyInCurrentTransaction({key: journal.encode()}),
    scope,
  );

  Future<List<MealItem>> _readReviewedBatchItems(
    _ReviewedMealBatchJournal journal,
    CoachMealOwnerScope scope,
  ) async {
    final rows = await _coachAwait(
      () =>
          (_database.select(_database.mealItems)..where(
                (row) => row.id.isIn(journal.items.map((item) => item.id)),
              ))
              .get(),
      scope,
    );
    final byId = {for (final row in rows) row.id: row};
    return journal.items
        .map((stamp) {
          final row = byId[stamp.id];
          if (row == null ||
              row.uuid != stamp.uuid ||
              row.mealId != journal.mealId) {
            throw const CoachMealConflict(CoachMealConflictReason.staleItem);
          }
          return row;
        })
        .toList(growable: false);
  }
}

String _reviewedBatchDigest(Object data) =>
    sha256.convert(utf8.encode(jsonEncode(data))).toString();

final class _ReviewedMealBatchItemStamp {
  const _ReviewedMealBatchItemStamp(
    this.id,
    this.uuid,
    this.revision,
    this.digest,
  );

  factory _ReviewedMealBatchItemStamp.fromItem(MealItem item) =>
      _ReviewedMealBatchItemStamp(
        item.id,
        item.uuid,
        item.revision,
        _digestItem(item),
      );

  factory _ReviewedMealBatchItemStamp.decode(Map<String, dynamic> data) =>
      _ReviewedMealBatchItemStamp(
        data['id'] as int,
        data['uuid'] as String,
        data['revision'] as int,
        data['digest'] as String,
      );

  // Sync acknowledgments update metadata without altering a diary item.
  static String _digestItem(MealItem item) {
    final values = item.toJson()
      ..remove('updatedAt')
      ..remove('syncStatus');
    // The same pre-upgrade row must still match an older checkout receipt.
    if (item.printedLabelNutritionJson == null) {
      values.remove('printedLabelNutritionJson');
    }
    return _reviewedBatchDigest(values);
  }

  final int id;
  final String uuid;
  final int revision;
  final String digest;

  bool matches(MealItem item) =>
      item.id == id &&
      item.uuid == uuid &&
      item.revision == revision &&
      _digestItem(item) == digest;

  Map<String, Object> toJson() => {
    'id': id,
    'uuid': uuid,
    'revision': revision,
    'digest': digest,
  };
}

final class _ReviewedMealBatchJournal {
  const _ReviewedMealBatchJournal({
    required this.operationId,
    required this.ownerKey,
    required this.digest,
    required this.mealId,
    required this.mealUuid,
    required this.day,
    required this.mealType,
    required this.createdMeal,
    required this.items,
    required this.undone,
  });

  factory _ReviewedMealBatchJournal.decode(String raw) {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['schema'] != 1) throw const FormatException();
      final created = data['createdMeal'] as Map<String, dynamic>?;
      final journal = _ReviewedMealBatchJournal(
        operationId: data['operationId'] as String,
        ownerKey: data['ownerKey'] as String,
        digest: data['digest'] as String,
        mealId: data['mealId'] as int,
        mealUuid: data['mealUuid'] as String,
        day: data['day'] as String,
        mealType: data['mealType'] as String,
        createdMeal: created == null ? null : Meal.fromJson(created),
        items: (data['items'] as List)
            .map(
              (item) => _ReviewedMealBatchItemStamp.decode(
                item as Map<String, dynamic>,
              ),
            )
            .toList(growable: false),
        undone: data['undone'] as bool,
      );
      if (journal.mealId <= 0 ||
          journal.mealUuid.isEmpty ||
          journal.items.isEmpty ||
          journal.items.map((item) => item.id).toSet().length !=
              journal.items.length ||
          journal.items.any((item) => item.id <= 0 || item.uuid.isEmpty) ||
          (journal.createdMeal != null &&
              (journal.createdMeal!.id != journal.mealId ||
                  journal.createdMeal!.uuid != journal.mealUuid ||
                  journal.createdMeal!.dayKey != journal.day ||
                  journal.createdMeal!.type != journal.mealType))) {
        throw const FormatException();
      }
      return journal;
    } on Object {
      throw const CoachMealConflict(CoachMealConflictReason.invalidJournal);
    }
  }

  final String operationId;
  final String ownerKey;
  final String digest;
  final int mealId;
  final String mealUuid;
  final String day;
  final String mealType;
  final Meal? createdMeal;
  final List<_ReviewedMealBatchItemStamp> items;
  final bool undone;

  void requireDestination(String day, String mealType) {
    if (day != this.day || mealType != this.mealType) {
      throw const CoachMealConflict(CoachMealConflictReason.operationMismatch);
    }
  }

  _ReviewedMealBatchJournal compensated() => _ReviewedMealBatchJournal(
    operationId: operationId,
    ownerKey: ownerKey,
    digest: digest,
    mealId: mealId,
    mealUuid: mealUuid,
    day: day,
    mealType: mealType,
    createdMeal: createdMeal,
    items: items,
    undone: true,
  );

  String encode() => jsonEncode({
    'schema': 1,
    'operationId': operationId,
    'ownerKey': ownerKey,
    'digest': digest,
    'mealId': mealId,
    'mealUuid': mealUuid,
    'day': day,
    'mealType': mealType,
    'createdMeal': createdMeal?.toJson(),
    'items': items.map((item) => item.toJson()).toList(),
    'undone': undone,
  });
}
