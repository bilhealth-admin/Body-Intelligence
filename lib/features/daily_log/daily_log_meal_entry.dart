part of 'daily_log_page.dart';

extension _DailyLogMealEntryPresentation on _DailyLogPageState {
  String get _mealLocale =>
      BilLocalePolicy.canonicalTag(Localizations.localeOf(context));
  String _mealCopy(String key) {
    return dailyLogMealCopyForLocale(key, _mealLocale);
  }

  Widget _buildMealEntry(NutritionGoalTarget? dailyGoal) {
    final food = selectedFood;
    final slots = food == null ? null : ref.watch(diaryMealSlotsProvider);
    final names = food == null ? null : ref.watch(diaryMealNamesProvider);
    final mealLabels = <String, String>{
      if (slots != null)
        for (final id in writableDiaryMealSlotIds(slots))
          id:
              configuredFoodLogMealName(
                id,
                names?.isLoading == false ? names?.asData?.value : null,
                slots.isLoading ? null : slots.asData?.value,
              ) ??
              context.strings.text(foodLogMealTitle(id)),
    };
    return Offstage(
      offstage: selectedFood == null && !mealSearchActive,
      child: PremiumSurface(
        key: mealEntryKey,
        child: Column(
          children: [
            Offstage(
              offstage: selectedFood != null,
              child: SearchAnchor(
                searchController: foodSearch,
                viewBuilder: (suggestions) =>
                    suggestions.firstOrNull ?? const SizedBox.shrink(),
                viewHintText: _mealCopy('searchDetail'),
                builder: (context, controller) => SearchBar(
                  key: const Key('daily-meal-food-search-bar'),
                  enabled: !mealSaving,
                  controller: controller,
                  leading: Icon(
                    Icons.search_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStatePropertyAll(
                    Theme.of(context).colorScheme.surfaceContainerLow,
                  ),
                  side: WidgetStatePropertyAll(
                    BorderSide(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: .18),
                    ),
                  ),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                  hintText: _mealCopy('searchFoods'),
                  onTap: mealSaving ? null : _openPreferredFoodSearch,
                ),
                suggestionsBuilder: (context, controller) {
                  final locale = _mealLocale;
                  final query = controller.text.trim();
                  if (query.isEmpty) {
                    _mealSearchVisible = const [];
                    _mealResultsAuthority = null;
                    return [_mealSearchLanding(controller, locale)];
                  }
                  return _mealQuerySuggestions(controller, query, locale);
                },
              ),
            ),
            if (selectedFood != null)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GoogleFoodNameText(
                            name: selectedFood!.name,
                            arabicName: selectedFood!.arabicName,
                            isCustom: selectedFood!.isCustom,
                            source: selectedFood!.source,
                            localeTag:
                                FoodPresentationLocalizer.resultLocaleForQuery(
                                  query: foodSearch.text,
                                  interfaceLocaleTag: _mealLocale,
                                ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                    FutureBuilder<bool>(
                      future: ref
                          .read(foodRepositoryProvider)
                          .isFavorite(selectedFood!.id),
                      builder: (context, snapshot) {
                        final favorite = snapshot.data ?? false;
                        return IconButton(
                          key: const ValueKey('daily-log-toggle-favorite'),
                          tooltip: favorite
                              ? _mealCopy('removeFavorite')
                              : _mealCopy('saveFavorite'),
                          onPressed:
                              mealSaving ||
                                  snapshot.connectionState ==
                                      ConnectionState.waiting
                              ? null
                              : () async {
                                  await ref
                                      .read(foodRepositoryProvider)
                                      .setFavorite(selectedFood!.id, !favorite);
                                  ref.invalidate(favoriteFoodsProvider);
                                  if (mounted) _updateState(() {});
                                },
                          icon: Icon(
                            favorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                          ),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: context.strings.text('Close'),
                      onPressed: mealSaving
                          ? null
                          : _returnFromSelectedFoodToSearch,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            if (food != null) ...[
              _selectedFoodNutritionPreview(
                food,
                dailyGoal,
                mealLabels,
                destinationsLoading: slots?.isLoading ?? false,
              ),
              const SizedBox(height: PremiumDesignTokens.spaceSm),
              FilledButton.tonalIcon(
                key: const Key('daily-log-save-meal-action'),
                onPressed: mealSaving || !mealLabels.containsKey(mealType)
                    ? null
                    : _saveMeal,
                icon: const Icon(Icons.restaurant_menu),
                label: Text(
                  context.strings.text(mealSaving ? 'Saving…' : 'Save meal'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _inlineMealDestination(
    Map<String, String> mealLabels, {
    required bool loading,
  }) {
    final current = mealLabels.containsKey(mealType) ? mealType : null;
    // A changed slot list invalidates the items shown by an open menu.
    return KeyedSubtree(
      key: ValueKey(mealLabels.keys.join(',')),
      child: DropdownButtonFormField<String>(
        key: const Key('daily-log-meal-type-field'),
        initialValue: current,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.strings.text('Meal type'),
          prefixIcon: const Icon(Icons.restaurant_outlined),
          errorText: current == null && !loading
              ? context.strings.text('Unavailable')
              : null,
        ),
        items: [
          for (final MapEntry(key: id, value: name) in mealLabels.entries)
            DropdownMenuItem(value: id, child: Text(name)),
        ],
        selectedItemBuilder: (context) => [
          for (final name in mealLabels.values)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: mealSaving
            ? null
            : (id) {
                if (id == null || id == mealType) return;
                if (writableDiaryMealSlotIds(
                  ref.read(diaryMealSlotsProvider),
                ).contains(id)) {
                  _updateState(() => mealType = id);
                }
              },
        icon: const BilCrystalArrow(
          extent: 36,
          child: Icon(Icons.keyboard_arrow_down_rounded),
        ),
      ),
    );
  }

  Widget _selectedFoodNutritionPreview(
    Food food,
    NutritionGoalTarget? dailyGoal,
    Map<String, String> mealLabels, {
    required bool destinationsLoading,
  }) {
    final portion = _reviewFoodPortion(food, _parseDiaryPortion(quantity.text));
    final countServing = selectedFoodCountServing;
    final scale = portion?.servingFactor ?? 0.0;
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final scheme = Theme.of(context).colorScheme;
    final labelPortion = _reviewFoodPortion(
      food,
      food.servingSize,
      unit: food.servingUnit,
    );
    final usesMass = labelPortion?.quantityInGrams ?? false;
    final basisAmount = intl.NumberFormat.decimalPattern(
      locale,
    ).format(food.servingSize);
    final basisLabel = FoodPresentationLocalizer.servingText(
      amount: basisAmount,
      unit: food.servingUnit,
      localeTag: locale,
    );
    bool available(TrackedNutrient nutrient, double value) =>
        value != 0 ||
        NutrientEvidenceMask.contains(food.nutrientEvidenceMask, nutrient);
    double? knownPortion(TrackedNutrient nutrient, double value) =>
        available(nutrient, value) ? value * scale : null;
    final calories = knownPortion(TrackedNutrient.calories, food.calories);
    final protein = knownPortion(TrackedNutrient.protein, food.protein);
    final carbs = knownPortion(TrackedNutrient.carbohydrates, food.carbs);
    final fat = knownPortion(TrackedNutrient.fat, food.fats);
    const carbColor = Color(0xFF0A8F88);
    const fatColor = Color(0xFF6F1096);
    const proteinColor = Color(0xFFC56A00);
    final portionGoals = [
      ('Calories', calories, dailyGoal?.calories, scheme.primary),
      ('Carbohydrates', carbs, dailyGoal?.carbsGrams, carbColor),
      ('Fat', fat, dailyGoal?.fatGrams, fatColor),
      ('Protein', protein, dailyGoal?.proteinGrams, proteinColor),
    ];
    final goalShares = [
      for (final (label, amount, target, color) in portionGoals)
        if (amount != null &&
            target != null &&
            amount >= 0 &&
            target.isFinite &&
            target > 0 &&
            (amount / target).isFinite)
          (label, amount / target, color),
    ];
    final nutritionFacts = <({String label, double value, String unit})>[
      if (available(TrackedNutrient.fiber, food.fiber))
        (label: 'Fiber', value: food.fiber * scale, unit: 'g'),
      if (available(TrackedNutrient.sugar, food.sugar))
        (label: 'Sugar', value: food.sugar * scale, unit: 'g'),
      if (available(TrackedNutrient.sodium, food.sodium))
        (label: 'Sodium', value: food.sodium * scale, unit: 'mg'),
      if (available(TrackedNutrient.potassium, food.potassium))
        (label: 'Potassium', value: food.potassium * scale, unit: 'mg'),
      if (available(TrackedNutrient.calcium, food.calcium))
        (label: 'Calcium', value: food.calcium * scale, unit: 'mg'),
      if (available(TrackedNutrient.magnesium, food.magnesium))
        (label: 'Magnesium', value: food.magnesium * scale, unit: 'mg'),
      if (available(TrackedNutrient.phosphorus, food.phosphorus))
        (label: 'Phosphorus', value: food.phosphorus * scale, unit: 'mg'),
      if (food.iron != 0) (label: 'Iron', value: food.iron * scale, unit: 'mg'),
      if (food.vitaminC != 0)
        (label: 'Vitamin C', value: food.vitaminC * scale, unit: 'mg'),
    ];
    final nutritionFactsExpanded = expandedNutritionFactsFoodId == food.id;

    return Container(
      key: const Key('daily-log-selected-food-details'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_mealCopy('servingSize')}: $basisLabel',
            key: const Key('daily-log-label-serving-basis'),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          DocumentedFoodServingAttribution(serving: countServing),
          const SizedBox(height: 12),
          _inlineMealDestination(mealLabels, loading: destinationsLoading),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final amountField = TextFormField(
                key: const Key('daily-log-serving-amount-field'),
                controller: quantity,
                enabled: !mealSaving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp(r'[0-9٠-٩۰-۹.,٫٬/½¼¾ -]'),
                  ),
                ],
                decoration: InputDecoration(
                  labelText: context.strings.text('Quantity'),
                  prefixIcon: const Icon(Icons.scale_outlined),
                ),
                onChanged: (_) => _updateState(() {}),
              );
              final countSelected =
                  usesMass && countServing?.measure.unit == mealQuantityUnit;
              final unitField = DropdownButtonFormField<String>(
                key: const Key('daily-log-serving-unit-field'),
                initialValue: mealQuantityUnit,
                isExpanded: true,
                isDense: !countSelected,
                itemHeight: countServing == null
                    ? kMinInteractiveDimension
                    : null,
                decoration: InputDecoration(
                  labelText: context.strings.text('Unit'),
                  prefixIcon: const Icon(Icons.straighten_rounded),
                ),
                items: [
                  for (final unit
                      in usesMass
                          ? const ['g', 'oz', 'kg', 'lb']
                          : [food.servingUnit])
                    DropdownMenuItem(
                      value: unit,
                      child: Text(
                        FoodPresentationLocalizer.servingUnit(unit, locale),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (usesMass && countServing != null)
                    DropdownMenuItem(
                      value: countServing.measure.unit,
                      child: Text(
                        documentedCountServingLabel(context, countServing),
                      ),
                    ),
                ],
                onChanged: mealSaving || !usesMass
                    ? null
                    : (value) {
                        if (value == null || value == mealQuantityUnit) {
                          return;
                        }
                        _changeMealQuantityUnit(value);
                      },

                icon: const BilCrystalArrow(
                  extent: 36,
                  child: Icon(Icons.keyboard_arrow_down_rounded),
                ),
              );
              final largeText =
                  MediaQuery.textScalerOf(context).scale(1) >= 1.35;
              if (countSelected || largeText || constraints.maxWidth < 330) {
                return Column(
                  children: [
                    amountField,
                    const SizedBox(height: 10),
                    unitField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: amountField),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: unitField),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          ConfirmedPrintedLabelFacts(
            food: food,
            quantity: portion?.quantity,
            unit: portion?.quantityInGrams == true ? 'g' : food.servingUnit,
            displayedName: food.name,
          ),
          if (portion == null)
            Text(
              _tr('Enter a valid quantity.', 'أدخل كمية صالحة.'),
              style: Theme.of(context).textTheme.bodyMedium,
            )
          else ...[
            Center(
              child: DailyLogCalorieMacroRing(
                calories: calories,
                calorieGoal: null,
                carbs: carbs,
                fat: fat,
                protein: protein,
              ),
            ),
            const SizedBox(height: 16),
            PremiumNutritionFieldsGroup(
              key: const Key('daily-log-food-premium-group'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final useFullRows =
                            constraints.maxWidth < 235 ||
                            MediaQuery.textScalerOf(context).scale(14) >= 21;
                        final macros = [
                          ('carbs', carbs, carbColor),
                          ('fat', fat, fatColor),
                          ('protein', protein, proteinColor),
                        ];
                        final values = macros
                            .map((macro) {
                              final (id, amount, color) = macro;
                              return _FoodMacroValue(
                                id: id,
                                label: _mealCopy(id),
                                value: amount,
                                color: color,
                                useFullRow: useFullRows,
                              );
                            })
                            .toList(growable: false);
                        return useFullRows
                            ? Column(children: values)
                            : Row(
                                children: [
                                  for (final value in values)
                                    Expanded(child: value),
                                ],
                              );
                      },
                    ),
                  ),
                  if (goalShares.isNotEmpty) ...[
                    Divider(height: 1, color: scheme.outlineVariant),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        key: const Key('daily-log-food-daily-goal-share'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.strings.text(
                              'Share of daily nutrition goals',
                            ),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final wideLabels =
                                  MediaQuery.textScalerOf(context).scale(1) >=
                                      1.35 ||
                                  constraints.maxWidth < 220;
                              final width = wideLabels
                                  ? constraints.maxWidth
                                  : (constraints.maxWidth - 12) / 2;
                              final format = intl.NumberFormat.percentPattern(
                                locale,
                              );
                              return Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                children: [
                                  for (final (label, ratio, color)
                                      in goalShares)
                                    SizedBox(
                                      width: width,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            context.strings.text(label),
                                            style: Theme.of(
                                              context,
                                            ).textTheme.labelMedium,
                                          ),
                                          const SizedBox(height: 4),
                                          PremiumNutritionGlass(
                                            compact: true,
                                            showLabel: false,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Text(format.format(ratio)),
                                                const SizedBox(height: 4),
                                                ExcludeSemantics(
                                                  child: LinearProgressIndicator(
                                                    value: ratio
                                                        .clamp(0.0, 1.0)
                                                        .toDouble(),
                                                    color: color,
                                                    backgroundColor: scheme
                                                        .surfaceContainerHighest,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  Divider(height: 1, color: scheme.outlineVariant),
                  _NutritionFactsToggle(
                    locale: locale,
                    expanded: nutritionFactsExpanded,
                    onPressed: nutritionFacts.isEmpty
                        ? null
                        : () => _updateState(() {
                            expandedNutritionFactsFoodId =
                                nutritionFactsExpanded ? null : food.id;
                          }),
                  ),
                  if (nutritionFactsExpanded && nutritionFacts.isNotEmpty) ...[
                    Divider(height: 1, color: scheme.outlineVariant),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final largeText =
                              MediaQuery.textScalerOf(context).scale(1) >= 1.35;
                          final factWidth = largeText
                              ? constraints.maxWidth
                              : (constraints.maxWidth - 12) / 2;
                          return Wrap(
                            key: const Key(
                              'daily-log-nutrition-facts-expanded',
                            ),
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              for (final fact in nutritionFacts)
                                SizedBox(
                                  width: factWidth,
                                  child: _NutritionFactRow(
                                    label: context.strings.text(fact.label),
                                    value: fact.value,
                                    unit: fact.unit,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _changeMealQuantityUnit(String nextUnit) {
    final food = selectedFood;
    if (food == null) return;
    final portion = _reviewFoodPortion(food, _parseDiaryPortion(quantity.text));
    final countServing = selectedFoodCountServing;
    _updateState(() {
      mealQuantityUnit = nextUnit;
      if (portion?.quantityInGrams == true) {
        final grams = portion!.quantity;
        final amount = nextUnit == countServing?.measure.unit
            ? grams / countServing!.measure.grams
            : dailyLogAmountFromGrams(grams: grams, unit: nextUnit);
        quantity.text = _foodPortionInputText(amount);
      }
    });
  }

  MealImageReviewedQuantity? _reviewFoodPortion(
    Food food,
    double? amount, {
    String? unit,
  }) {
    if (amount == null) return null;
    final selectedUnit = unit ?? mealQuantityUnit;
    final countServing = selectedFoodCountServing;
    if (countServing != null && selectedUnit == countServing.measure.unit) {
      if (amount < .001 || amount > 100000) return null;
      return mealImageReviewedQuantity(
        amount: amount * countServing.measure.grams,
        unit: 'g',
        servingSize: food.servingSize,
        servingUnit: food.servingUnit,
      );
    }
    return mealImageReviewedQuantity(
      amount: amount,
      unit: selectedUnit,
      servingSize: food.servingSize,
      servingUnit: food.servingUnit,
    );
  }
}

double? _parseDiaryPortion(String raw) {
  final normalized = canonicalNutritionNumberInput(raw);
  final simpleFraction = switch (normalized) {
    '½' => 0.5,
    '¼' => 0.25,
    '¾' => 0.75,
    _ => null,
  };
  if (simpleFraction != null) return simpleFraction;
  final fraction = RegExp(
    r'^(?:(\d+) +)?(\d+) */ *(\d+)$',
  ).firstMatch(normalized);
  if (fraction == null) return parseNutritionNumber(normalized);
  final whole = double.tryParse(fraction[1] ?? '0');
  final numerator = double.tryParse(fraction[2]!);
  final denominator = double.tryParse(fraction[3]!);
  if (whole == null ||
      numerator == null ||
      denominator == null ||
      denominator == 0) {
    return null;
  }
  return whole + numerator / denominator;
}

String _foodPortionInputText(double amount) =>
    intl.NumberFormat('0.##########', 'en').format(amount);
