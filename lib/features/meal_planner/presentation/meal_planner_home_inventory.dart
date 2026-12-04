part of 'meal_planner_page.dart';

typedef _GroceryCoverage = ({double covered, double remaining});

extension _MealPlannerHomeInventory on _MealPlannerPageState {
  List<PlannerGroceryItem> _offPlanHomeStock(
    List<PlannerGroceryItem> groceries,
    _PlannerCopy copy,
  ) {
    final inventory = _homeInventory;
    if (inventory == null) return const [];
    final plannedKeys = groceries.map((item) => item.key).toSet();
    final offPlanKeys = {
      ...inventory.stockByKey.keys,
      ...inventory.lastStockUseByKey.keys,
    }.difference(plannedKeys);
    return [
      for (final key in offPlanKeys)
        PlannerGroceryItem(
          key,
          _homeStockTitle(key, copy.language),
          inventory.stockByKey[key]?.amount ?? 0,
          unit:
              inventory.stockByKey[key]?.unit ??
              inventory.lastStockUseByKey[key]?.unit,
        ),
    ]..sort((a, b) => a.title.compareTo(b.title));
  }

  Widget _offPlanHomeStockRow(PlannerGroceryItem item, _PlannerCopy copy) {
    final use = _homeInventory!.lastStockUseByKey[item.key];
    final label = item.amount == 0 && use != null
        ? '${_stockUseLabels[copy.language]!.$2} · '
              '${_stockAmount(use.amount, use.unit, copy)}'
        : _stockAmount(item.amount, item.measurement!, copy);
    return ListTile(
      title: Text(item.title),
      subtitle: Text(label),
      onTap: _canEditGroceries ? () => _editStock(copy, item) : null,
      trailing: const Icon(Icons.edit_outlined),
      key: ValueKey('edit-stock-${item.key}'),
    );
  }

  Map<String, _GroceryCoverage> _groceryCoverage(
    List<PlannerGroceryItem> items,
    _PlannerCopy copy,
  ) {
    final inventory = _homeInventory;
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final week = _plan;
    final eligibleNeeds = <DateTime, Map<String, double>>{};
    return {
      for (final item in items)
        item.key: () {
          final stock = inventory?.stockByKey[item.key];
          if (stock == null) return (covered: 0.0, remaining: item.amount);
          final expiry = stock.expiresOn;
          if (expiry != null && today.isAfter(expiry)) {
            return (covered: 0.0, remaining: item.amount);
          }
          final eligibleAmount = expiry == null || week == null
              ? item.amount
              : eligibleNeeds.putIfAbsent(expiry, () {
                      final start = week.createdAt;
                      final useableWeek = WeeklyMealPlan(
                        createdAt: start,
                        meals: [
                          for (final meal in week.meals)
                            if (!DateTime.utc(
                              start.year,
                              start.month,
                              start.day + meal.day,
                            ).isAfter(expiry))
                              meal,
                        ],
                      );
                      return {
                        for (final row in _groceryItems(
                          useableWeek,
                          _planPreferences,
                          _releasedDetails,
                          copy.language,
                        ))
                          row.key: row.amount,
                      };
                    })[item.key] ??
                    0.0;
          if (eligibleAmount <= 0) {
            return (covered: 0.0, remaining: item.amount);
          }
          final covered = inventory!
              .coverage(item.withAmount(eligibleAmount), through: today)
              .covered;
          return (covered: covered, remaining: item.amount - covered);
        }(),
    };
  }

  String _groceryCoverageText(
    PlannerGroceryItem item,
    _PlannerCopy copy,
    _GroceryCoverage coverage, {
    bool share = false,
  }) {
    if (coverage.covered > 0) {
      final atHome =
          '${_groceryAmount(item.withAmount(coverage.covered), copy)}'
          ' · ${copy.text('atHome')}';
      if (coverage.remaining <= 0) return atHome;
      final outstanding = _groceryAmount(
        item.withAmount(coverage.remaining),
        copy,
      );
      final status = _checkedGrocery.contains(item.key) && share
          ? 'purchased'
          : 'needed';
      return '$outstanding · ${copy.text(status)} · $atHome';
    }
    final amount = _groceryAmount(item, copy);
    if (_checkedGrocery.contains(item.key) && share) {
      return '$amount · ${copy.text('purchased')}';
    }
    if (_pantryGrocery.contains(item.key)) {
      return '$amount · ${copy.text('atHome')}';
    }
    return share ? '$amount · ${copy.text('needed')}' : amount;
  }

  Future<void> _editStock(_PlannerCopy copy, PlannerGroceryItem item) async {
    final inventory = _homeInventory;
    if (!_canEditGroceries || inventory == null) return;
    final stock = inventory.stockByKey[item.key];
    final lastUse = inventory.lastStockUseByKey[item.key];
    final edited = await showDialog<_HomeInventoryEdit>(
      context: context,
      builder: (_) => _HomeInventoryDialog(
        title: item.title,
        copy: copy,
        amount: stock?.amount,
        expiresOn: stock?.expiresOn,
        isStock: true,
        unit: stock?.unit ?? item.measurement,
        source: stock?.source,
        stockAvailable: stock?.availableThrough(DateTime.now()) == true,
        lastStockUse: lastUse,
      ),
    );
    if (edited == null || !mounted || !identical(inventory, _homeInventory)) {
      return;
    }
    if (edited.action == _HomeInventoryAction.useStock) {
      if (stock != null) await _confirmStockUse(copy, item, inventory, stock);
      return;
    }
    if (edited.action == _HomeInventoryAction.undoStockUse) {
      if (lastUse != null) {
        final next = inventory.undoStockUse(
          groceryKey: item.key,
          number: lastUse.number,
          undoneAt: DateTime.now(),
        );
        if (!identical(next, inventory)) {
          await _saveHomeInventory(inventory, next, copy);
        }
      }
      return;
    }
    final next = edited.amount == null
        ? inventory.withoutStock(item.key)
        : inventory.withStock(
            PlannerStockBalance(
              groceryKey: item.key,
              amount: edited.amount!,
              unit: edited.unit!,
              source: edited.source,
              updatedAt: DateTime.now().toUtc(),
              expiresOn: edited.expiresOn,
            ),
          );
    await _saveHomeInventory(inventory, next, copy);
  }

  Future<void> _confirmStockUse(
    _PlannerCopy copy,
    PlannerGroceryItem item,
    PlannerHomeInventory inventory,
    PlannerStockBalance stock,
  ) async {
    final useNumber = inventory.nextStockUseNumber;
    final used = await showDialog<double>(
      context: context,
      builder: (_) => _UseStockDialog(item: item, stock: stock, copy: copy),
    );
    if (used == null || !mounted || !identical(inventory, _homeInventory)) {
      return;
    }
    final next = inventory.useStock(
      groceryKey: item.key,
      number: useNumber,
      amount: used,
      unit: stock.unit,
      usedAt: DateTime.now(),
    );
    if (identical(next, inventory)) {
      _showWeekEditMessage(copy.text('changeFailed'));
      return;
    }
    await _saveHomeInventory(inventory, next, copy);
  }

  Widget _leftoverAction(_PlannerCopy copy, PlannedMeal meal, String title) {
    final inventory = _homeInventory;
    if (inventory == null) return const SizedBox.shrink();
    final key = PlannerLeftoverBalance.keyForRecipe(
      meal.recipeId,
      releaseFingerprint: meal.releaseFingerprint,
    );
    final leftover = inventory.leftoversByRecipe[key];
    final portions = inventory.leftoverServings(key, through: DateTime.now());
    final label = _homeInventoryLabels[copy.language]!.$1;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 12),
        child: TextButton.icon(
          key: ValueKey('edit-leftovers-${meal.day}'),
          onPressed: !_canEditGroceries
              ? null
              : () async {
                  final edited = await showDialog<_HomeInventoryEdit>(
                    context: context,
                    builder: (_) => _HomeInventoryDialog(
                      title: '$label · $title',
                      copy: copy,
                      amount: leftover?.servings,
                      expiresOn: leftover?.expiresOn,
                      isStock: false,
                    ),
                  );
                  if (edited == null) return;
                  final next = edited.amount == null
                      ? inventory.withoutLeftover(key)
                      : inventory.withLeftover(
                          PlannerLeftoverBalance(
                            recipeId: meal.recipeId,
                            releaseFingerprint: meal.releaseFingerprint,
                            servings: edited.amount!,
                            updatedAt: DateTime.now().toUtc(),
                            expiresOn: edited.expiresOn,
                          ),
                        );
                  await _saveHomeInventory(inventory, next, copy);
                },
          icon: const Icon(Icons.kitchen_outlined),
          label: Text(
            portions == null
                ? label
                : '$label · ${_amount(portions)} ${copy.pantryText('servings')}',
          ),
        ),
      ),
    );
  }
}

String _homeStockTitle(String key, String language) {
  final parts = key.split(':');
  if (parts.length != 4 || parts.first != 'release') return key;
  try {
    final ingredientId = Uri.decodeComponent(parts[1]);
    return RecipeContentLocalizer.ingredientName(ingredientId, language);
  } on FormatException {
    return key;
  } on ArgumentError {
    return key;
  }
}

typedef _HomeInventoryEdit = ({
  _HomeInventoryAction action,
  double? amount,
  PlannerPantryUnit? unit,
  DateTime? expiresOn,
  PlannerStockSource source,
});

enum _HomeInventoryAction { save, remove, useStock, undoStockUse }

String _stockAmount(double value, PlannerPantryUnit unit, _PlannerCopy copy) {
  final formatter = NumberFormat.decimalPattern(copy.language)
    ..maximumFractionDigits = 15;
  final number = value > 0 && value < 1e-15
      ? value.toString()
      : formatter.format(value);
  final label = FoodPresentationLocalizer.servingUnit(unit.name, copy.language);
  return '$number $label';
}
