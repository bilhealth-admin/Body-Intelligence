part of 'meal_planner_page.dart';

extension _MealPlannerPantry on _MealPlannerPageState {
  Future<void> _showPantry(_PlannerCopy copy) async {
    final repository = _boundRepository;
    if (!_canEditGroceries ||
        repository == null ||
        !_isActiveRepository(repository)) {
      return;
    }
    final visit = _loadEpoch;
    final plan = _plan;
    final preferences = plan == null ? _preferences : _planPreferences;
    final dietary = _dietaryPreferences;
    bool current() => _isCurrent(visit, repository) && identical(_plan, plan);

    final recipe = await showDialog<RecipeCatalogDetail>(
      context: context,
      builder: (context) => _PantryDialog(
        copy: copy,
        repository: repository,
        isCurrent: current,
        findRecipes: (entries) => _release
            .matchConfirmedIngredients(
              entries,
              preferences: preferences,
              dietary: dietary,
              locale: copy.language,
            )
            .timeout(_MealPlannerPageState._readTimeout),
        saveGroceries: (match) => _addRecipeGroceries(match, current),
      ),
    );
    if (recipe != null && current()) {
      await _openReleasedRecipe(recipe, DateTime.now());
    }
  }

  Map<String, List<PlannerGroceryItem>> _decodeRecipeGroceries(
    String? stored,
    WeeklyMealPlan? plan,
  ) {
    if (stored == null) return {};
    final record = jsonDecode(stored) as Map<String, dynamic>;
    if (record['week'] != plan?.createdAt.toIso8601String()) return {};
    final recipes = record['recipes'] as Map<String, dynamic>;
    return {
      for (final recipe in recipes.entries)
        recipe.key: [
          for (final row in (recipe.value as List).cast<Map>())
            _decodeRecipeGrocery(row),
        ],
    };
  }

  PlannerGroceryItem _decodeRecipeGrocery(Map row) {
    final key = row['key'] as String;
    final ingredient = row['ingredient'] as String;
    final grams = (row['grams'] as num).toDouble();
    if (!key.startsWith('release:') ||
        ingredient.isEmpty ||
        !grams.isFinite ||
        grams <= 0) {
      throw const FormatException('Invalid saved recipe grocery ingredient');
    }
    return PlannerGroceryItem(
      key,
      ingredient,
      grams,
      grams: true,
      ingredientId: ingredient,
    );
  }

  Future<bool> _addRecipeGroceries(
    PlannerPantryMatch match,
    bool Function() current,
  ) async {
    final repository = _boundRepository;
    if (repository == null || !current() || !_canEditGroceries) return false;

    final supplements = _MealPlannerPageState._recipeGroceriesKey;
    final checksKey = _MealPlannerPageState._groceryChecksKey;
    final pantryKey = _MealPlannerPageState._pantryKey;
    final expected = Map<String, String?>.from(_readSnapshot!);
    final recipe = match.detail.summary.id;
    final earlier = _recipeGroceries[recipe] ?? const <PlannerGroceryItem>[];
    final replacement = match.toBuy;
    final priorAmounts = {for (final row in earlier) row.key: row.amount};
    final nextAmounts = {for (final row in replacement) row.key: row.amount};
    final changed = {
      ...priorAmounts.keys,
      ...nextAmounts.keys,
    }.where((key) => priorAmounts[key] != nextAmounts[key]).toSet();
    if (changed.isEmpty) return true;

    final next = {..._recipeGroceries, recipe: replacement};
    final checks = _checkedGrocery.difference(changed);
    final pantry = _pantryGrocery.difference(changed);
    final pantryValue = pantry.isEmpty
        ? null
        : jsonEncode({
            'week': expected[_MealPlannerPageState._planKey],
            'items': pantry.toList()..sort(),
          });
    final stored = {
      supplements: jsonEncode({
        'week': _plan?.createdAt.toIso8601String(),
        'recipes': {
          for (final recipe in next.entries)
            recipe.key: [
              for (final row in recipe.value)
                {
                  'key': row.key,
                  'ingredient': row.ingredientId,
                  'grams': row.amount,
                },
            ],
        },
      }),
      checksKey: jsonEncode(checks.toList()..sort()),
      pantryKey: ?pantryValue,
    };
    _updateMealPlannerState(() => _grocerySaveInFlight = true);
    try {
      final committed = await repository.mutateIfUnchanged(
        expected: expected,
        set: stored,
        remove: [if (pantryValue == null) pantryKey],
        isCurrent: current,
      );
      if (!current()) return false;
      if (!committed) {
        _updateMealPlannerState(() => _loadError = 'loadFailed');
        return false;
      }
      _updateMealPlannerState(() {
        _recipeGroceries = next;
        _checkedGrocery = checks;
        _pantryGrocery = pantry;
        _readSnapshot = {...expected, ...stored, pantryKey: pantryValue};
      });
      return true;
    } catch (_) {
      return false;
    } finally {
      if (current()) {
        _updateMealPlannerState(() => _grocerySaveInFlight = false);
      }
    }
  }
}

Widget _closedPantry(BuildContext context, _PlannerCopy copy) =>
    BilPearlMaterialAlertDialog(
      title: Text(copy.pantryText('pantryOpen')),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );

class _EditPantryEntry extends StatefulWidget {
  const _EditPantryEntry({required this.copy, required this.entry});

  final _PlannerCopy copy;
  final PlannerPantryEntry entry;

  @override
  State<_EditPantryEntry> createState() => _EditPantryEntryState();
}

class _EditPantryEntryState extends State<_EditPantryEntry> {
  late final _name = TextEditingController(text: widget.entry.name);
  late final _amount = TextEditingController(
    text: widget.entry.amount?.toString() ?? '',
  );
  late var _unit = widget.entry.unit;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final amount = parseNutritionNumber(_amount.text);
    final given = _amount.text.trim().isNotEmpty;
    final entry = PlannerPantryEntry(
      name,
      amount: amount,
      unit: given ? _unit : null,
    );
    if (entry.nameKey.isEmpty ||
        (given &&
            (amount == null ||
                !amount.isFinite ||
                amount <= 0 ||
                _unit == null))) {
      setState(() => _error = widget.copy.pantryText('pantryInvalid'));
      return;
    }
    Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) => BilPearlMaterialAlertDialog(
    scrollable: true,
    title: Text(widget.copy.pantryText('pantryEdit')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('pantry-entry-name'),
          controller: _name,
          maxLength: 150,
          decoration: InputDecoration(
            labelText: widget.copy.pantryText('pantryNames'),
          ),
        ),
        TextField(
          key: const Key('pantry-entry-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: widget.copy.pantryText('pantryAmount'),
          ),
        ),
        DropdownButtonFormField<PlannerPantryUnit>(
          key: const Key('pantry-entry-unit'),
          initialValue: _unit,
          decoration: InputDecoration(
            labelText: widget.copy.pantryText('pantryUnit'),
          ),
          items: [
            for (final unit in PlannerPantryUnit.values)
              DropdownMenuItem(
                value: unit,
                child: Text(
                  FoodPresentationLocalizer.servingUnit(
                    unit.name,
                    widget.copy.language,
                  ),
                ),
              ),
          ],
          onChanged: (value) => setState(() => _unit = value),
        ),
        if (_error case final error?) Text(error),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(MaterialLocalizations.of(context).okButtonLabel),
      ),
    ],
  );
}
