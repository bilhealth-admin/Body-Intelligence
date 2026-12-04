part of 'meal_repository.dart';

/// Per-owner, durable replay protection for a user-confirmed image request.
/// This receipt is NOT a nutrient source or a claim of image accuracy.
/// It is persisted atomically with the actual diary rows.
final class _VisionCommitIntent {
  const _VisionCommitIntent({
    required this.key,
    required this.ownerScope,
    required this.requestDigest,
    required this.payloadDigest,
    this.eventInstant,
  });

  final String key;
  final String ownerScope;
  final String requestDigest;
  final String payloadDigest;
  final String? eventInstant;
}

typedef ApprovedVoiceScoop = ({
  double grams,
  bool quantityInGrams,
  String approvalDigest,
});

extension MealRepositoryVisionCommits on MealRepository {
  /// Reads private evidence for the current, exact picker selection only.
  Future<ApprovedVoiceScoop?> approvedVoiceScoop(
    Food selected, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || _database.localOwnerId == null) return null;
    try {
      final current = await _activeFood(selected.id);
      if (!isCurrent() ||
          current.uuid != selected.uuid ||
          current.revision != selected.revision) {
        return null;
      }
      return await _approvedVoiceScoop(current, isCurrent);
    } on CoachFoodContractError {
      return null;
    } on FormatException {
      return null;
    } on StateError {
      return null;
    }
  }

  Future<ApprovedVoiceScoop?> _approvedVoiceScoop(
    Food food,
    bool Function() isCurrent,
  ) async {
    if (!isCurrent() || _database.localOwnerId == null) return null;
    final mass = FoodUnitEngine.tryParse(food.servingUnit) != null;
    if (!mass && !FoodUnitEngine.isScoop(food.servingUnit)) return null;
    final ownerKey = _coachOwnerKey;
    final scope = CoachFoodOwnerScope(
      captured: CoachFoodOwnerStamp(ownerKey: ownerKey, epoch: 0),
      readCurrent: () =>
          CoachFoodOwnerStamp(ownerKey: ownerKey, epoch: isCurrent() ? 0 : 1),
    );
    final approved = await CoachPersonalFoodRuleStore(
      PreferencesRepository(_database),
    ).approvedScoopFor(food, scope);
    if (approved == null || !isCurrent()) return null;
    return (
      grams: approved.gramsPerUnit,
      quantityInGrams: mass,
      approvalDigest: approved.approvalDigest,
    );
  }

  _VisionCommitIntent? _visionCommitIntent(
    String? requestId,
    DateTime date,
    String mealType,
    List<({int foodId, double quantity})> items,
    bool quantitiesInGrams, {
    List<bool>? itemGramModes,
    String receiptNamespace = 'visionMealCommitV1',
    Map<int, String> approvedScoopDigests = const {},
    Map<int, DocumentedFoodCountSelection> documentedCups = const {},
    DateTime? occurredAt,
  }) {
    if (requestId == null) return null;
    final request = requestId.trim();
    if (request.isEmpty || request.length > 128) {
      throw ArgumentError.value(requestId, 'visionRequestId');
    }
    final owner = LocalDatabaseScope.keyForOwner(_database.localOwnerId);
    final requestDigest = sha256.convert(utf8.encode(request)).toString();
    final eventInstant = occurredAt?.toUtc().toIso8601String();
    final payload = <String, Object>{
      'dayKey': dayKeyFor(date),
      'mealType': mealType,
      'grams': quantitiesInGrams,
      'items': [
        for (final item in items)
          {'foodId': item.foodId, 'quantity': item.quantity},
      ],
      'eventInstant': ?eventInstant,
    };
    if (itemGramModes != null) {
      payload['itemGramModes'] = itemGramModes;
    }
    if (approvedScoopDigests.isNotEmpty) {
      payload['approvedScoopDigests'] = {
        for (final id in approvedScoopDigests.keys.toList()..sort())
          '$id': approvedScoopDigests[id]!,
      };
    }
    if (documentedCups.isNotEmpty) {
      payload['documentedCups'] = {
        for (final index in documentedCups.keys.toList()..sort())
          '$index': {
            'ref': documentedCups[index]!.serving.measure.id,
            'version': documentedCups[index]!.serving.catalogVersion,
            'amount': documentedCups[index]!.count,
          },
      };
    }
    final arguments = jsonEncode(payload);
    final payloadDigest = sha256.convert(utf8.encode(arguments)).toString();
    return _VisionCommitIntent(
      key: '$receiptNamespace.$owner.$requestDigest',
      ownerScope: owner,
      requestDigest: requestDigest,
      payloadDigest: payloadDigest,
      eventInstant: eventInstant,
    );
  }

  /// The confirmed voice rows use their own receipt keys. The legacy Vision
  /// namespace and digest stay unchanged for existing receipts.
  Future<int> addReviewedVoiceItemsAtomically({
    required DateTime date,
    required String mealType,
    required String reviewRequestId,
    required List<({int foodId, double quantity, bool quantityInGrams})> items,
    required bool Function() isCurrent,
    Map<int, String> approvedScoopDigests = const {},
    Map<int, DocumentedFoodCountSelection> documentedCups = const {},
    Future<DocumentedFoodCountServing?> Function(Food)? readDocumentedCup,
    DiaryDayEvidence? dayEvidence,
  }) => _writeReviewedMixedItems(
    date: date,
    mealType: mealType,
    requestId: reviewRequestId,
    items: items,
    receiptNamespace: 'voiceMealCommitV1',
    isCurrent: isCurrent,
    approvedScoopDigests: approvedScoopDigests,
    documentedCups: documentedCups,
    readDocumentedCup: readDocumentedCup,
    dayEvidence: dayEvidence,
  );

  /// Writes a mixed-unit reviewed Vision batch using each label's *actual*
  /// measurement basis. No portion is silently converted from pieces/mL to
  /// grams; every row and the owner-scoped replay receipt share one transaction.
  Future<int> addReviewedVisionItemsAtomically({
    required DateTime date,
    required String mealType,
    required String visionRequestId,
    required List<({int foodId, double quantity, bool quantityInGrams})> items,
    bool Function()? isCurrent,
    DateTime? occurredAt,
    DiaryDayEvidence? dayEvidence,
  }) => _writeReviewedMixedItems(
    date: date,
    mealType: mealType,
    requestId: visionRequestId,
    items: items,
    receiptNamespace: 'visionMealCommitV1',
    isCurrent: isCurrent,
    occurredAt: occurredAt,
    dayEvidence: dayEvidence,
  );

  Future<int> _writeReviewedMixedItems({
    required DateTime date,
    required String mealType,
    required String requestId,
    required List<({int foodId, double quantity, bool quantityInGrams})> items,
    required String receiptNamespace,
    bool Function()? isCurrent,
    Map<int, String> approvedScoopDigests = const {},
    Map<int, DocumentedFoodCountSelection> documentedCups = const {},
    Future<DocumentedFoodCountServing?> Function(Food)? readDocumentedCup,
    DateTime? occurredAt,
    DiaryDayEvidence? dayEvidence,
  }) async {
    void requireCurrent() {
      if (isCurrent?.call() == false) {
        throw StateError('The reviewed meal visit ended.');
      }
    }

    requireCurrent();
    if (items.isEmpty) {
      throw ArgumentError.value(items, 'items', 'Must not be empty');
    }
    for (final item in items) {
      _validateQuantity(item.quantity);
    }
    if (approvedScoopDigests.keys.any(
      (index) => index < 0 || index >= items.length,
    )) {
      throw ArgumentError('Scoop approval must belong to a reviewed food.');
    }
    if ((documentedCups.isNotEmpty && readDocumentedCup == null) ||
        documentedCups.keys.any(
          (index) =>
              index < 0 ||
              index >= items.length ||
              approvedScoopDigests.containsKey(index),
        )) {
      throw ArgumentError('A documented cup must belong to a reviewed food.');
    }
    final intent = _visionCommitIntent(
      requestId,
      date,
      mealType,
      [
        for (final item in items)
          (foodId: item.foodId, quantity: item.quantity),
      ],
      false,
      itemGramModes: [for (final item in items) item.quantityInGrams],
      receiptNamespace: receiptNamespace,
      approvedScoopDigests: approvedScoopDigests,
      documentedCups: documentedCups,
      occurredAt: occurredAt,
    )!;
    return _database.transaction(() async {
      requireCurrent();
      final prior = await _visionCommittedMealId(intent);
      requireCurrent();
      if (prior != null) return prior;
      final mealId = await createMeal(
        date: date,
        name: mealType,
        type: mealType,
        occurredAt: occurredAt ?? dayEvidence?.eventInstant,
      );
      for (final (index, item) in items.indexed) {
        requireCurrent();
        if (approvedScoopDigests[index] case final String expected) {
          final food = await _activeFood(item.foodId);
          final scoop = await _approvedVoiceScoop(food, isCurrent!);
          if (scoop == null ||
              scoop.approvalDigest != expected ||
              item.quantityInGrams != scoop.quantityInGrams ||
              item.quantity != (scoop.quantityInGrams ? scoop.grams : 1)) {
            throw StateError(
              'The approved scoop for the selected food changed.',
            );
          }
          requireCurrent();
        }
        final cup = documentedCups[index];
        if (cup != null) {
          final food = await _activeFood(item.foodId);
          final current = await readDocumentedCup!(food);
          final reviewed = cup.serving;
          if (current == null ||
              current.foodId != reviewed.foodId ||
              current.foodName != reviewed.foodName ||
              current.foodSource != reviewed.foodSource ||
              current.catalogVersion != reviewed.catalogVersion ||
              current.measure.id != reviewed.measure.id ||
              current.measure.label != reviewed.measure.label ||
              current.measure.grams != reviewed.measure.grams ||
              current.measure.amount != 1 ||
              current.measure.unit != 'cup' ||
              reviewed.measure.unit != 'cup' ||
              !item.quantityInGrams ||
              item.quantity != cup.count * current.measure.grams) {
            throw StateError(
              'The documented cup for the selected food changed.',
            );
          }
          requireCurrent();
        }
        await addMealItem(
          mealId: mealId,
          foodId: item.foodId,
          quantity: item.quantity,
          quantityInGrams: item.quantityInGrams,
          documentedCount: cup,
          dayEvidence: dayEvidence,
        );
      }
      requireCurrent();
      await _saveVisionCommitReceipt(intent, mealId);
      requireCurrent();
      return mealId;
    });
  }

  /// Only call from the parent atomic diary transaction. A reused request ID
  /// with a different portion, target date, owner or food fails closed.
  Future<int?> _visionCommittedMealId(_VisionCommitIntent intent) async {
    final raw = await PreferencesRepository(_database).get(intent.key);
    if (raw == null) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw StateError('Invalid existing Vision commit receipt.');
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['schema'] != 1 ||
        decoded['ownerScope'] != intent.ownerScope ||
        decoded['requestDigest'] != intent.requestDigest ||
        decoded['payloadDigest'] != intent.payloadDigest ||
        decoded['eventInstant'] != intent.eventInstant ||
        decoded['mealId'] is! int ||
        (decoded['mealId'] as int) <= 0) {
      throw StateError('Vision request already exists with conflicting data.');
    }
    return decoded['mealId'] as int;
  }

  Future<void> _saveVisionCommitReceipt(
    _VisionCommitIntent intent,
    int mealId,
  ) => PreferencesRepository(_database).setManyInCurrentTransaction({
    intent.key: jsonEncode({
      'schema': 1,
      'ownerScope': intent.ownerScope,
      'requestDigest': intent.requestDigest,
      'payloadDigest': intent.payloadDigest,
      'mealId': mealId,
      'eventInstant': ?intent.eventInstant,
    }),
  });
}
