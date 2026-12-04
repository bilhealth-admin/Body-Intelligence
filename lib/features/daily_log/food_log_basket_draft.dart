part of 'food_log_page.dart';

class _FoodBasket extends ChangeNotifier {
  _FoodBasket(this._scope, this._preferences, this._meals) {
    ready = _load();
  }

  final _FoodBasketScope _scope;
  final PreferencesRepository _preferences;
  final MealRepository _meals;
  late Future<void> ready;
  Future<void> _pendingWrites = Future.value();
  int _writeCount = 0;
  bool _disposed = false;
  String? _stored;
  String? _operationId;

  List<_BasketRow> rows = const [];
  ReviewedMealBatchReceipt? receipt;
  int revision = 0;
  bool busy = false;
  bool loading = true;
  bool loadFailed = false;
  int unavailableRows = 0;

  bool get saving => _writeCount != 0;
  bool get needsRepair => unavailableRows != 0;
  bool get blocked => busy || saving || loading || loadFailed || needsRepair;
  String get _key =>
      'foodBasketDraftV1.${_scope.owner}.${_scope.day}.${_scope.meal}';

  void _checkOwner() {
    if (LocalDatabaseScope.keyForOwner(_preferences.localOwnerId) !=
        _scope.owner) {
      throw StateError('The food basket belongs to another account.');
    }
  }

  Future<ReviewedMealBatchReceipt?> _readReceipt(String id) =>
      _meals.readReviewedMealBatchReceipt(
        operationId: id,
        date: DateTime.parse(_scope.day),
        mealType: _scope.meal,
      );

  Future<void> _load() async {
    try {
      _checkOwner();
      final raw = await _preferences.get(_key);
      final draft = raw == null ? null : _decodeBasketDraft(raw, _scope);
      final operationId = draft?.operationId;
      final recovered = operationId == null
          ? null
          : await _readReceipt(operationId);
      final prior = draft?.receiptId;
      final restoredReceipt =
          recovered ?? (prior == null ? null : await _readReceipt(prior));
      _stored = raw;
      _operationId = recovered == null ? operationId : null;
      rows = recovered == null ? draft?.rows ?? const [] : const [];
      unavailableRows = recovered == null ? draft?.unavailableRows ?? 0 : 0;
      receipt = restoredReceipt?.undone == true ? null : restoredReceipt;
      revision++;
      loadFailed = false;
    } on Object {
      loadFailed = true;
    } finally {
      loading = false;
      _notify();
    }
  }

  void reload() {
    if (!loadFailed || loading || saving) return;
    loading = true;
    _notify();
    ready = _load();
  }

  Future<void> _persist(
    List<_BasketRow> next,
    String? operationId, {
    bool Function()? isCurrent,
  }) async {
    _checkOwner();
    final snapshot = jsonEncode({
      'owner': _scope.owner,
      'day': _scope.day,
      'meal': _scope.meal,
      'rows': next.map(_encodeBasketRow).toList(growable: false),
      'operationId': ?operationId,
      'receiptId': ?receipt?.operationId,
    });
    final expected = _stored;
    _stored = await _preferences.update(_key, (current) {
      if (current != expected) {
        loadFailed = true;
        throw StateError('The food basket changed in another visit.');
      }
      return snapshot;
    }, isCurrent: isCurrent);
  }

  Future<void> add(_BasketRow row) => addAll([row]);

  Future<void> addAll(List<_BasketRow> rows) => _changeRows((next) {
    next.addAll(rows);
    return true;
  });

  Future<void> replace(_BasketRow before, _BasketRow after) =>
      _changeRows((next) {
        final index = next.indexOf(before);
        if (index < 0) return false;
        next[index] = after;
        return true;
      });

  Future<void> remove(_BasketRow row) =>
      _changeRows((next) => next.remove(row));

  Future<void> removeUnavailableRows({required bool Function() isCurrent}) =>
      _changeRows((_) => needsRepair, repairIsCurrent: isCurrent);

  Future<void> _changeRows(
    bool Function(List<_BasketRow>) change, {
    bool Function()? repairIsCurrent,
  }) {
    _writeCount++;
    _notify();
    final changed = _pendingWrites
        .then((_) async {
          if (busy ||
              loading ||
              loadFailed ||
              (needsRepair && repairIsCurrent == null)) {
            throw StateError('The food basket is unavailable.');
          }
          final next = List.of(rows);
          if (!change(next)) return;
          // A completed checkout takes precedence over repairing its old draft.
          final pending = _operationId;
          if (repairIsCurrent != null && pending != null) {
            final recovered = await _readReceipt(pending);
            if (!repairIsCurrent()) return;
            if (recovered != null) {
              committed(recovered);
              return;
            }
          }
          await _persist(next, null, isCurrent: repairIsCurrent);
          rows = List.unmodifiable(next);
          unavailableRows = 0;
          revision++;
          _operationId = null;
        })
        .whenComplete(() {
          _writeCount--;
          _notify();
        });
    _pendingWrites = changed.then<void>((_) {}, onError: (Object _) {});
    return changed;
  }

  Future<String> beginCheckout() async {
    busy = true;
    _notify();
    final pending = _operationId;
    if (pending != null) return pending;
    final id = const Uuid().v4();
    await _persist(rows, id);
    _operationId = id;
    return id;
  }

  void beginUndo() {
    busy = true;
    _notify();
  }

  void finish() {
    busy = false;
    _notify();
  }

  void committed(ReviewedMealBatchReceipt result) {
    revision++;
    rows = const [];
    unavailableRows = 0;
    _operationId = null;
    receipt = result.undone ? null : result;
  }

  // The diary and its receipt commit together. If checkout reached that
  // transaction before an interruption, reopening must never show it as a
  // savable draft, even if the UI never received the result.
  Future<void> recoverCheckout() async {
    final id = _operationId;
    if (id == null) return;
    try {
      final result = await _readReceipt(id);
      if (result != null) committed(result);
    } on Object {
      loadFailed = true;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

({
  List<_BasketRow> rows,
  int unavailableRows,
  String? operationId,
  String? receiptId,
})
_decodeBasketDraft(String raw, _FoodBasketScope scope) {
  final body = jsonDecode(raw) as Map<String, dynamic>;
  if (body['owner'] != scope.owner ||
      body['day'] != scope.day ||
      body['meal'] != scope.meal) {
    throw const FormatException('Invalid food basket destination');
  }
  final rows = <_BasketRow>[];
  var unavailableRows = 0;
  for (final value in body['rows'] as List<dynamic>) {
    try {
      rows.add(_decodeBasketRow(value as Map<String, dynamic>));
    } on Object {
      // One damaged item must not hide the other items in this draft.
      unavailableRows++;
    }
  }
  return (
    rows: List.unmodifiable(rows),
    unavailableRows: unavailableRows,
    operationId: body['operationId'] as String?,
    receiptId: body['receiptId'] as String?,
  );
}

Map<String, Object> _encodeBasketRow(_BasketRow row) => {
  'food': row.food.toJson(),
  'entered': row.entered,
  'unit': row.unit,
  'quantity': row.quantity,
  'quantityInGrams': row.quantityInGrams,
  'calories': ?row.calories,
  if (row.documentedCount case final count?)
    'count': {
      'value': count.count,
      'foodId': count.serving.foodId,
      'foodName': count.serving.foodName,
      'foodSource': count.serving.foodSource,
      'catalogVersion': count.serving.catalogVersion,
      'measureId': count.serving.measure.id,
      'measureLabel': count.serving.measure.label,
      'measureAmount': count.serving.measure.amount,
      'measureUnit': count.serving.measure.unit,
      'measureGrams': count.serving.measure.grams,
    },
};

_BasketRow _decodeBasketRow(Map<String, dynamic> body) {
  final count = body['count'] as Map<String, dynamic>?;
  final entered = (body['entered'] as num).toDouble();
  final quantity = (body['quantity'] as num).toDouble();
  if (!entered.isFinite ||
      entered <= 0 ||
      !quantity.isFinite ||
      quantity <= 0) {
    throw const FormatException('Invalid food basket portion');
  }
  return _BasketRow(
    food: Food.fromJson(body['food'] as Map<String, dynamic>),
    entered: entered,
    unit: body['unit'] as String,
    quantity: quantity,
    quantityInGrams: body['quantityInGrams'] as bool,
    calories: (body['calories'] as num?)?.toDouble(),
    documentedCount: count == null
        ? null
        : (
            count: (count['value'] as num).toDouble(),
            serving: (
              foodId: count['foodId'] as String,
              foodName: count['foodName'] as String,
              foodSource: count['foodSource'] as String,
              catalogVersion: count['catalogVersion'] as String,
              measure: ServingMeasure(
                id: count['measureId'] as String,
                label: count['measureLabel'] as String,
                amount: (count['measureAmount'] as num).toDouble(),
                unit: count['measureUnit'] as String,
                grams: (count['measureGrams'] as num).toDouble(),
              ),
            ),
          ),
  );
}
