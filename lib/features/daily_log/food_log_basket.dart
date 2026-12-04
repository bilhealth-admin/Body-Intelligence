part of 'food_log_page.dart';

typedef _FoodBasketScope = ({String owner, String day, String meal});

final _multiAddByDefaultProvider = StreamProvider<bool>(
  (ref) => ref
      .watch(preferencesRepositoryProvider)
      .watch('diary.multiAddByDefault')
      .map((value) => value == 'true'),
);

final _foodBasketProvider = ChangeNotifierProvider.autoDispose
    .family<_FoodBasket, _FoodBasketScope>(
      (ref, scope) => _FoodBasket(
        scope,
        ref.watch(preferencesRepositoryProvider),
        ref.watch(mealRepositoryProvider),
      ),
    );

class _BasketRow {
  const _BasketRow({
    required this.food,
    required this.entered,
    required this.unit,
    required this.quantity,
    required this.quantityInGrams,
    required this.documentedCount,
    required this.calories,
  });

  final Food food;
  final double entered;
  final String unit;
  final double quantity;
  final bool quantityInGrams;
  final DocumentedFoodCountSelection? documentedCount;
  final double? calories;

  String name(String locale) => FoodPresentationLocalizer.foodName(
    name: food.name,
    arabicName: food.arabicName,
    localeTag: locale,
    isCustom: food.isCustom,
    source: food.source,
  );

  String portion(BuildContext context) {
    final amount = formatNutritionPortionInput(entered);
    if (documentedCount case final count?) {
      return '$amount × ${documentedCountServingLabel(context, count.serving)}';
    }
    return FoodPresentationLocalizer.servingText(
      amount: amount,
      unit: unit,
      localeTag: BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
    );
  }
}

extension _FoodLogBaskets on _FoodLogPageState {
  _FoodBasketScope get _basketScope => (
    owner: LocalDatabaseScope.keyForOwner(
      ref.read(databaseProvider).localOwnerId,
    ),
    day: dayKeyFor(ref.read(selectedLogDateProvider)),
    meal: mealType,
  );

  String _basketLabel(BuildContext context) =>
      switch (BilLocalePolicy.canonicalTag(Localizations.localeOf(context))) {
        'ar' => 'سلة الطعام',
        'fr' => 'Panier alimentaire',
        'es' => 'Cesta de alimentos',
        'tr' => 'Besin sepeti',
        'de' => 'Lebensmittelkorb',
        'it' => 'Cestino degli alimenti',
        'pt-BR' => 'Cesta de alimentos',
        'pt-PT' => 'Cesto de alimentos',
        'ur' => 'کھانوں کی ٹوکری',
        'fa' => 'سبد غذا',
        'hi' => 'खाद्य टोकरी',
        'id' => 'Keranjang makanan',
        'ms' => 'Bakul makanan',
        'ja' => '食品バスケット',
        'ko' => '음식 바구니',
        'zh-Hans' => '食物篮',
        'zh-Hant' => '食物籃',
        'ru' => 'Корзина продуктов',
        'bn' => 'খাবারের ঝুড়ি',
        'vi' => 'Giỏ thực phẩm',
        'th' => 'ตะกร้าอาหาร',
        'pl' => 'Koszyk produktów',
        'nl' => 'Voedingsmandje',
        'uk' => 'Кошик продуктів',
        _ => 'Food basket',
      };

  Future<void> _checkoutBasket(_FoodBasket basket, {bool undo = false}) async {
    if (basket.blocked ||
        addingFoodIds.isNotEmpty ||
        (undo ? basket.receipt == null : basket.rows.isEmpty)) {
      return;
    }
    final repository = ref.read(mealRepositoryProvider);
    final foods = ref.read(foodRepositoryProvider);
    final visit = ref.read(diaryDateVisitProvider);
    final date = ref.read(selectedLogDateProvider);
    final destination = mealType;
    bool current() =>
        mounted &&
        identical(visit, ref.read(diaryDateVisitProvider)) &&
        identical(repository, ref.read(mealRepositoryProvider)) &&
        destination == mealType &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (!current()) return;
    final undoReceipt = basket.receipt;
    final rows = List.of(basket.rows);
    try {
      if (undo) {
        basket.beginUndo();
        await repository.undoReviewedMealBatch(
          operationId: undoReceipt!.operationId,
          date: date,
          mealType: destination,
          isCurrent: current,
        );
        basket.receipt = null;
      } else {
        final id = await basket.beginCheckout();
        if (!current()) return;
        for (final row in rows) {
          final active = await foods.findActiveFoodById(row.food.id);
          if (!current()) return;
          if (active == null ||
              active.uuid != row.food.uuid ||
              active.revision != row.food.revision) {
            throw StateError('The selected food changed');
          }
        }
        final recordMealCommit = bilLocalLaunchPreviewSupported
            ? ref.read(bilLocalLaunchPreviewProvider)?.expectMealCommit()
            : null;
        final evidence = await captureSelectedDiaryDayEvidence(
          ref,
          diaryDate: date,
          occurredAt: ref.read(dailyLogCalendarClockProvider)(),
        );
        if (!current()) return;
        final result = await repository.checkoutReviewedMealBatch(
          operationId: id,
          date: date,
          mealType: destination,
          items: [
            for (final row in rows)
              (
                foodId: row.food.id,
                quantity: row.quantity,
                quantityInGrams: row.quantityInGrams,
                documentedCount: row.documentedCount,
              ),
          ],
          isCurrent: current,
          dayEvidence: evidence,
        );
        basket.committed(result);
        if (!result.replayed && !result.undone) recordMealCommit?.call();
        if (!mounted || !current()) return;
        if (!result.replayed && !result.undone) {
          for (final row in rows) {
            unawaited(_recordFoodLogRecent(foods, row.food.id));
          }
        }
        if (!result.undone && result.items.length == rows.length) {
          final locale = BilLocalePolicy.canonicalTag(
            Localizations.localeOf(context),
          );
          _showSavedMealReceipt(
            date: date,
            mealType: destination,
            highlightedFoodIds: rows.map((r) => r.food.id),
            items: [
              for (var i = 0; i < rows.length; i++)
                SavedMealFoodSummary.fromMealItem(
                  item: result.items[i],
                  name: rows[i].name(locale),
                  portion: rows[i].portion(context),
                ),
            ],
          );
        }
      }
      if (!current()) return;
      if (undo) _clearSavedMealReceipt();
      ref.invalidate(dailyMealsProvider);
      if (!undo && basket.receipt?.replayed == false) {
        if (_tourVisible) await _dismissFoodTour(completed: true);
        if (mounted && current()) {
          await FirstMealCelebration.showIfPending(
            context,
            ref.read(preferencesRepositoryProvider),
            ownerIsCurrent: current,
          );
        }
      }
    } on Object {
      if (!undo && current()) await basket.recoverCheckout();
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _t(
                context,
                undo ? 'Could not save changes.' : 'Could not add food',
              ),
            ),
          ),
        );
      }
    } finally {
      basket.finish();
    }
  }

  Future<void> _editBasketAmount(_FoodBasket basket, _BasketRow row) async {
    if (basket.blocked) return;
    final visit = ref.read(diaryDateVisitProvider);
    final repo = ref.read(mealRepositoryProvider);
    final destination = mealType;
    bool current() =>
        mounted &&
        identical(visit, ref.read(diaryDateVisitProvider)) &&
        identical(repo, ref.read(mealRepositoryProvider)) &&
        destination == mealType &&
        !basket.blocked &&
        basket.rows.contains(row);
    if (!current()) return;
    var input = formatNutritionPortionInput(row.entered);
    var invalid = false;
    var submitted = false;
    final count = row.documentedCount;
    final mass = row.quantityInGrams && count == null
        ? FoodUnitEngine.tryParse(row.unit)
        : null;
    double quantity(double amount) => count != null
        ? amount * count.serving.measure.grams
        : mass == null
        ? amount
        : FoodUnitEngine.toGrams(amount, mass);
    final amount = await _showServingReview<double>(
      context: context,
      diaryVisit: visit,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, refresh) => BilPearlAlertDialog(
          title: Text(_t(dialog, 'Quantity')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('food-log-basket-quantity'),
                initialValue: input,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: count == null
                      ? FoodPresentationLocalizer.servingUnit(
                          row.unit,
                          BilLocalePolicy.canonicalTag(
                            Localizations.localeOf(dialog),
                          ),
                        )
                      : documentedCountServingLabel(dialog, count.serving),
                  errorText: invalid
                      ? nutritionEntryText(
                          dialog,
                          'Enter a quantity greater than 0 and at most 100000.',
                          'أدخل كمية أكبر من صفر ولا تتجاوز 100000.',
                        )
                      : null,
                ),
                onChanged: (next) => refresh(() => input = next),
              ),
              ConfirmedPrintedLabelFacts(
                food: row.food,
                quantity: switch (parseNutritionNumber(input)) {
                  final value? =>
                    count == null ? value : value * count.serving.measure.grams,
                  _ => null,
                },
                unit: count == null ? row.unit : 'g',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(_t(dialog, 'Cancel')),
            ),
            FilledButton(
              key: const Key('food-log-basket-quantity-save'),
              onPressed: () {
                if (submitted || !current()) return;
                final value = parseNutritionNumber(input);
                if (value == null ||
                    !value.isFinite ||
                    value <= 0 ||
                    value > 100000 ||
                    (count != null && value < .001) ||
                    !quantity(value).isFinite ||
                    quantity(value) > 100000) {
                  refresh(() => invalid = true);
                  return;
                }
                submitted = true;
                Navigator.pop(dialog, value);
              },
              child: Text(_t(dialog, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (amount == null || !current()) return;
    final documented = count == null
        ? null
        : (serving: count.serving, count: amount);
    final normalized = quantity(amount);
    try {
      final calories = await repo.previewReviewedFoodCalories(
        foodId: row.food.id,
        quantity: normalized,
        quantityInGrams: row.quantityInGrams,
        documentedCount: documented,
      );
      if (!current()) return;
      await basket.replace(
        row,
        _BasketRow(
          food: row.food,
          entered: amount,
          quantity: normalized,
          unit: row.unit,
          quantityInGrams: row.quantityInGrams,
          documentedCount: documented,
          calories: calories,
        ),
      );
    } on Object {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t(context, 'Could not save changes.'))),
        );
      }
    }
  }

  Widget _basketBar(BuildContext context, _FoodBasket basket, bool multiAdd) {
    final copy = context.strings;
    final visit = ref.read(diaryDateVisitProvider);
    final scope = _basketScope;
    bool current() =>
        mounted &&
        identical(visit, ref.read(diaryDateVisitProvider)) &&
        scope == _basketScope;
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final rows = basket.rows;
    final revision = basket.revision;
    final known = rows.map((r) => r.calories).whereType<double>().toList();
    final unknown = rows.length - known.length;
    final subtitle = [
      if (known.isNotEmpty)
        '${copy.number(known.reduce((a, b) => a + b).round())} ${copy.text('kcal')}',
      if (unknown > 0) '${copy.number(unknown)} ${copy.text('Unknown')}',
    ].join(' · ');
    final draftStatus = basket.loading
        ? copy.text('Loading...')
        : basket.loadFailed
        ? '${copy.text('Draft')} · ${copy.text('Unavailable')}'
        : basket.saving
        ? copy.text('Saving…')
        : basket.needsRepair
        ? '${copy.text('Unavailable')} (${copy.number(basket.unavailableRows)})'
        : rows.isNotEmpty
        ? '${copy.text('Draft')} · ${copy.text('Saved')}'
        : null;
    final summary = [
      if (subtitle.isNotEmpty) subtitle,
      ?draftStatus,
    ].join(' · ');
    final media = MediaQuery.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (media.size.height - media.viewInsets.bottom) * .42,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            if (multiAdd || basket.loadFailed || basket.needsRepair)
              ListTile(
                key: const Key('food-log-basket-summary'),
                title: Text(
                  '${_basketLabel(context)} (${copy.number(rows.length)})',
                ),
                subtitle: summary.isEmpty ? null : Text(summary),
                leading: Icon(
                  _basketExpanded ? Icons.expand_less : Icons.expand_more,
                ),
                onTap: rows.isEmpty
                    ? null
                    : () {
                        if (current()) {
                          _updateState(
                            () => _basketExpanded = !_basketExpanded,
                          );
                        }
                      },
                trailing: basket.loadFailed
                    ? TextButton(
                        onPressed: () {
                          if (current()) basket.reload();
                        },
                        child: Text(copy.text('Retry')),
                      )
                    : basket.needsRepair
                    ? TextButton(
                        key: const Key('food-log-basket-remove-unavailable'),
                        onPressed:
                            basket.saving || basket.loading || basket.busy
                            ? null
                            : () async {
                                if (!current()) return;
                                try {
                                  await basket.removeUnavailableRows(
                                    isCurrent: current,
                                  );
                                } on Object {
                                  if (context.mounted && current()) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          copy.text('Could not save changes.'),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                        child: Text(copy.text('Remove')),
                      )
                    : TextButton(
                        key: const Key('food-log-basket-checkout'),
                        onPressed:
                            rows.isEmpty ||
                                basket.blocked ||
                                addingFoodIds.isNotEmpty
                            ? null
                            : () {
                                if (current() && revision == basket.revision) {
                                  _checkoutBasket(basket);
                                }
                              },
                        child: Text(copy.text('Save')),
                      ),
              ),
            if (_basketExpanded)
              for (final (index, row) in rows.indexed)
                ListTile(
                  key: ValueKey('food-log-basket-row-$index'),
                  title: Text(row.name(locale)),
                  subtitle: Text(row.portion(context)),
                  onTap: basket.blocked
                      ? null
                      : () {
                          if (current()) _editBasketAmount(basket, row);
                        },
                  trailing: IconButton(
                    key: ValueKey('food-log-basket-remove-$index'),
                    tooltip: copy.text('Remove'),
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: basket.blocked
                        ? null
                        : () async {
                            if (!current()) return;
                            try {
                              await basket.remove(row);
                            } on Object {
                              if (context.mounted && current()) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      copy.text('Could not save changes.'),
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                  ),
                ),
            if (basket.receipt case final receipt?)
              ListTile(
                title: Text(
                  '${copy.text('Added to diary')} (${copy.number(receipt.items.length)})',
                ),
                trailing: TextButton(
                  key: const Key('food-log-basket-undo'),
                  onPressed: basket.blocked || addingFoodIds.isNotEmpty
                      ? null
                      : () {
                          if (current() && identical(receipt, basket.receipt)) {
                            _checkoutBasket(basket, undo: true);
                          }
                        },
                  child: Text(copy.text('Undo')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
