part of 'released_meal_plan.dart';

enum PlannerStockSource { manual, purchase }

final class PlannerStockBalance {
  PlannerStockBalance({
    required String groceryKey,
    required double amount,
    required this.unit,
    required this.source,
    required DateTime updatedAt,
    DateTime? expiresOn,
  }) : groceryKey = _inventoryKey(groceryKey),
       amount = _inventoryAmount(amount),
       updatedAt = updatedAt.toUtc(),
       expiresOn = expiresOn == null ? null : _civilDay(expiresOn);

  final String groceryKey;
  final double amount;
  final PlannerPantryUnit unit;
  final PlannerStockSource source;
  final DateTime updatedAt;
  final DateTime? expiresOn;

  bool availableThrough(DateTime day) => _availableThrough(expiresOn, day);

  Map<String, Object?> _toJson() => {
    'groceryKey': groceryKey,
    'amount': amount,
    'unit': unit.name,
    'source': source.name,
    'updatedAt': updatedAt.toIso8601String(),
    if (expiresOn case final expires?) 'expiresOn': _civilDayKey(expires),
  };

  factory PlannerStockBalance._fromJson(Map<String, dynamic> row) =>
      PlannerStockBalance(
        groceryKey: _inventoryKey(row['groceryKey']),
        amount: _inventoryAmount(row['amount']),
        unit: _inventoryEnum(PlannerPantryUnit.values, row['unit']),
        source: _inventoryEnum(PlannerStockSource.values, row['source']),
        updatedAt: _inventoryTimestamp(row['updatedAt']),
        expiresOn: _decodeCivilDay(row['expiresOn']),
      );

  PlannerStockBalance _withAmount(double amount, DateTime updatedAt) =>
      PlannerStockBalance(
        groceryKey: groceryKey,
        amount: amount,
        unit: unit,
        source: source,
        updatedAt: updatedAt,
        expiresOn: expiresOn,
      );
}

/// Records the latest unreconciled use of one stock item.
final class PlannerStockUse {
  PlannerStockUse._({
    required this.number,
    required this._before,
    required this.amount,
    required this.usedAt,
  });

  final int number;
  final PlannerStockBalance _before;
  final double amount;
  final DateTime usedAt;

  String get groceryKey => _before.groceryKey;
  PlannerPantryUnit get unit => _before.unit;
  double get _remaining => _before.amount - amount;

  Map<String, Object?> _toJson() => {
    'number': number,
    'before': _before._toJson(),
    'amount': amount,
    'usedAt': usedAt.toIso8601String(),
  };

  factory PlannerStockUse._fromJson(Map<String, dynamic> row) {
    final before = row['before'];
    if (before is! Map<String, dynamic>) {
      throw const FormatException('Invalid stock use balance.');
    }
    final use = PlannerStockUse._(
      number: _inventoryUseNumber(row['number']),
      before: PlannerStockBalance._fromJson(before),
      amount: _inventoryAmount(row['amount']),
      usedAt: _inventoryTimestamp(row['usedAt']),
    );
    if (use.number == 0 ||
        use._remaining < 0 ||
        use._remaining == use._before.amount) {
      throw const FormatException('Invalid stock use amount.');
    }
    return use;
  }
}

final class PlannerLeftoverBalance {
  PlannerLeftoverBalance({
    required String recipeId,
    String? releaseFingerprint,
    required double servings,
    required DateTime updatedAt,
    DateTime? expiresOn,
  }) : recipeId = _inventoryKey(recipeId),
       releaseFingerprint = releaseFingerprint == null
           ? null
           : _inventoryKey(releaseFingerprint),
       servings = _inventoryAmount(servings),
       updatedAt = updatedAt.toUtc(),
       expiresOn = expiresOn == null ? null : _civilDay(expiresOn);

  final String recipeId;
  final String? releaseFingerprint;
  final double servings;
  final DateTime updatedAt;
  final DateTime? expiresOn;

  String get recipeKey =>
      keyForRecipe(recipeId, releaseFingerprint: releaseFingerprint);

  static String keyForRecipe(String recipeId, {String? releaseFingerprint}) =>
      releaseFingerprint == null
      ? 'legacy:${Uri.encodeComponent(_inventoryKey(recipeId))}'
      : 'release:${Uri.encodeComponent(_inventoryKey(recipeId))}:${Uri.encodeComponent(_inventoryKey(releaseFingerprint))}';

  bool availableThrough(DateTime day) => _availableThrough(expiresOn, day);

  Map<String, Object?> _toJson() => {
    'recipeId': recipeId,
    'releaseFingerprint': ?releaseFingerprint,
    'servings': servings,
    'updatedAt': updatedAt.toIso8601String(),
    if (expiresOn case final expires?) 'expiresOn': _civilDayKey(expires),
  };

  factory PlannerLeftoverBalance._fromJson(Map<String, dynamic> row) =>
      PlannerLeftoverBalance(
        recipeId: _inventoryKey(row['recipeId']),
        releaseFingerprint: row['releaseFingerprint'] == null
            ? null
            : _inventoryKey(row['releaseFingerprint']),
        servings: _inventoryAmount(row['servings']),
        updatedAt: _inventoryTimestamp(row['updatedAt']),
        expiresOn: _decodeCivilDay(row['expiresOn']),
      );
}

/// A saved balance is independent of the current plan and weekly checkboxes.
/// Computing coverage never commits an inventory change or records a meal.
final class PlannerHomeInventory {
  PlannerHomeInventory._(
    this.ownerKey,
    Map<String, PlannerStockBalance> stockByKey,
    Map<String, PlannerLeftoverBalance> leftoversByRecipe,
    Map<String, PlannerStockUse> lastStockUseByKey,
    this._stockUseSequence,
  ) : stockByKey = Map.unmodifiable(stockByKey),
      leftoversByRecipe = Map.unmodifiable(leftoversByRecipe),
      lastStockUseByKey = Map.unmodifiable(lastStockUseByKey);

  factory PlannerHomeInventory.empty(String ownerKey) => PlannerHomeInventory._(
    _inventoryKey(ownerKey),
    const {},
    const {},
    const {},
    0,
  );

  static const storageKey = 'mealPlanner.homeInventory.v1';
  static const _version = 1;

  final String ownerKey;
  final Map<String, PlannerStockBalance> stockByKey;
  final Map<String, PlannerLeftoverBalance> leftoversByRecipe;
  final Map<String, PlannerStockUse> lastStockUseByKey;
  final int _stockUseSequence;

  int get nextStockUseNumber => _stockUseSequence + 1;

  PlannerHomeInventory _copy({
    Map<String, PlannerStockBalance>? stock,
    Map<String, PlannerLeftoverBalance>? leftovers,
    Map<String, PlannerStockUse>? lastStockUses,
    int? stockUseSequence,
  }) => PlannerHomeInventory._(
    ownerKey,
    stock ?? stockByKey,
    leftovers ?? leftoversByRecipe,
    lastStockUses ?? lastStockUseByKey,
    stockUseSequence ?? _stockUseSequence,
  );

  PlannerHomeInventory withStock(PlannerStockBalance balance) => _copy(
    stock: {...stockByKey, balance.groceryKey: balance},
    lastStockUses: {...lastStockUseByKey}..remove(balance.groceryKey),
  );

  PlannerHomeInventory withoutStock(String groceryKey) => _copy(
    stock: {...stockByKey}..remove(groceryKey),
    lastStockUses: {...lastStockUseByKey}..remove(groceryKey),
  );

  /// Applies a confirmed amount in the recorded stock unit once. A stale,
  /// repeated, or invalid request leaves the inventory untouched.
  PlannerHomeInventory useStock({
    required String groceryKey,
    required int number,
    required double amount,
    required PlannerPantryUnit unit,
    required DateTime usedAt,
  }) {
    final before = stockByKey[groceryKey];
    if (number != nextStockUseNumber ||
        number > _maxInventoryUseNumber ||
        before == null ||
        before.unit != unit ||
        !before.availableThrough(usedAt) ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > before.amount ||
        before.amount - amount == before.amount) {
      return this;
    }
    final used = PlannerStockUse._(
      number: number,
      before: before,
      amount: amount,
      usedAt: usedAt.toUtc(),
    );
    final stock = {...stockByKey};
    if (used._remaining == 0) {
      stock.remove(groceryKey);
    } else {
      stock[groceryKey] = before._withAmount(used._remaining, used.usedAt);
    }
    return _copy(
      stock: stock,
      lastStockUses: {...lastStockUseByKey, groceryKey: used},
      stockUseSequence: number,
    );
  }

  /// Reverses the latest use only while the item has remained untouched.
  /// A later count, removal, or use supersedes its previous undo.
  PlannerHomeInventory undoStockUse({
    required String groceryKey,
    required int number,
    required DateTime undoneAt,
  }) {
    final used = lastStockUseByKey[groceryKey];
    if (used == null || used.number != number) return this;
    final before = used._before;
    return withStock(before._withAmount(before.amount, undoneAt));
  }

  PlannerHomeInventory withLeftover(PlannerLeftoverBalance balance) =>
      _copy(leftovers: {...leftoversByRecipe, balance.recipeKey: balance});

  PlannerHomeInventory withoutLeftover(String recipeKey) =>
      _copy(leftovers: {...leftoversByRecipe}..remove(recipeKey));

  ({double needed, double covered, double remaining}) coverage(
    PlannerGroceryItem item, {
    required DateTime through,
  }) {
    final needed = item.amount;
    if (!needed.isFinite || needed < 0) {
      throw ArgumentError.value(needed, 'item.amount');
    }
    final balance = stockByKey[item.key];
    final measurement = item.measurement;
    if (balance == null ||
        measurement == null ||
        !balance.availableThrough(through)) {
      return (needed: needed, covered: 0, remaining: needed);
    }
    final (targetDimension, targetScale) = _inventoryUnit(measurement);
    final (stockDimension, stockScale) = _inventoryUnit(balance.unit);
    if (targetDimension != stockDimension) {
      return (needed: needed, covered: 0, remaining: needed);
    }
    final covered = min(needed, balance.amount * (stockScale / targetScale));
    return (needed: needed, covered: covered, remaining: needed - covered);
  }

  double? leftoverServings(String recipeKey, {required DateTime through}) {
    final balance = leftoversByRecipe[recipeKey];
    return balance != null && balance.availableThrough(through)
        ? balance.servings
        : null;
  }

  String encode() => jsonEncode({
    'version': _version,
    'ownerKey': ownerKey,
    'stock': [
      for (final key in stockByKey.keys.toList()..sort())
        stockByKey[key]!._toJson(),
    ],
    'leftovers': [
      for (final key in leftoversByRecipe.keys.toList()..sort())
        leftoversByRecipe[key]!._toJson(),
    ],
    if (_stockUseSequence > 0) 'stockUseSequence': _stockUseSequence,
    if (lastStockUseByKey.isNotEmpty)
      'lastStockUses': [
        for (final key in lastStockUseByKey.keys.toList()..sort())
          lastStockUseByKey[key]!._toJson(),
      ],
  });

  factory PlannerHomeInventory.decode(
    String? raw, {
    required String expectedOwnerKey,
  }) {
    final owner = _inventoryKey(expectedOwnerKey);
    if (raw == null) return PlannerHomeInventory.empty(owner);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != _version ||
        decoded['ownerKey'] != owner ||
        decoded['stock'] is! List ||
        decoded['leftovers'] is! List) {
      throw const FormatException('Invalid home inventory or owner.');
    }
    final stock = <String, PlannerStockBalance>{};
    final leftovers = <String, PlannerLeftoverBalance>{};
    for (final row in decoded['stock'] as List) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Invalid stock balance.');
      }
      final balance = PlannerStockBalance._fromJson(row);
      if (stock.containsKey(balance.groceryKey)) {
        throw const FormatException('Duplicate stock balance.');
      }
      stock[balance.groceryKey] = balance;
    }
    for (final row in decoded['leftovers'] as List) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Invalid leftover balance.');
      }
      final balance = PlannerLeftoverBalance._fromJson(row);
      if (leftovers.containsKey(balance.recipeKey)) {
        throw const FormatException('Duplicate leftover balance.');
      }
      leftovers[balance.recipeKey] = balance;
    }
    final sequence = decoded.containsKey('stockUseSequence')
        ? _inventoryUseNumber(decoded['stockUseSequence'])
        : 0;
    final useRows = decoded['lastStockUses'];
    if (decoded.containsKey('lastStockUses') && useRows is! List) {
      throw const FormatException('Invalid stock use receipts.');
    }
    final lastUses = <String, PlannerStockUse>{};
    final numbers = <int>{};
    for (final row in useRows as List? ?? const []) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Invalid stock use receipt.');
      }
      final used = PlannerStockUse._fromJson(row);
      final current = stock[used.groceryKey];
      final expected = used._remaining == 0
          ? null
          : used._before._withAmount(used._remaining, used.usedAt);
      if (used.number > sequence ||
          !numbers.add(used.number) ||
          lastUses.containsKey(used.groceryKey) ||
          jsonEncode(current?._toJson()) != jsonEncode(expected?._toJson())) {
        throw const FormatException(
          'Stock use receipt does not match balance.',
        );
      }
      lastUses[used.groceryKey] = used;
    }
    return PlannerHomeInventory._(owner, stock, leftovers, lastUses, sequence);
  }
}

const _maxInventoryUseNumber = 9007199254740991;

int _inventoryUseNumber(Object? value) {
  if (value is! int || value < 0 || value > _maxInventoryUseNumber) {
    throw const FormatException('Invalid stock use number.');
  }
  return value;
}

enum _InventoryDimension { mass, volume, count }

(_InventoryDimension, double) _inventoryUnit(PlannerPantryUnit unit) =>
    switch (unit) {
      PlannerPantryUnit.g => (_InventoryDimension.mass, 1),
      PlannerPantryUnit.kg => (_InventoryDimension.mass, 1000),
      PlannerPantryUnit.ml => (_InventoryDimension.volume, 1),
      PlannerPantryUnit.l => (_InventoryDimension.volume, 1000),
      PlannerPantryUnit.piece => (_InventoryDimension.count, 1),
    };

String _inventoryKey(Object? value) {
  if (value is! String || value.isEmpty || value.trim() != value) {
    throw const FormatException('Invalid home inventory key.');
  }
  return value;
}

double _inventoryAmount(Object? value) {
  if (value is! num || !value.isFinite || value <= 0) {
    throw const FormatException('Invalid home inventory amount.');
  }
  return value.toDouble();
}

T _inventoryEnum<T extends Enum>(List<T> values, Object? value) =>
    values.where((option) => option.name == value).firstOrNull ??
    (throw const FormatException('Invalid home inventory choice.'));

DateTime _inventoryTimestamp(Object? value) {
  final parsed = value is String ? DateTime.tryParse(value) : null;
  if (parsed == null || !parsed.isUtc || parsed.toIso8601String() != value) {
    throw const FormatException('Invalid home inventory timestamp.');
  }
  return parsed;
}

DateTime _civilDay(DateTime day) {
  if (day.year < 1 || day.year > 9999) {
    throw const FormatException('Invalid home inventory date.');
  }
  return DateTime.utc(day.year, day.month, day.day);
}

String _civilDayKey(DateTime day) => day.toIso8601String().substring(0, 10);

DateTime? _decodeCivilDay(Object? value) {
  if (value == null) return null;
  final day = value is String ? DateTime.tryParse(value) : null;
  if (day == null || _civilDayKey(_civilDay(day)) != value) {
    throw const FormatException('Invalid home inventory date.');
  }
  return _civilDay(day);
}

bool _availableThrough(DateTime? expiresOn, DateTime through) =>
    expiresOn == null || !expiresOn.isBefore(_civilDay(through));
