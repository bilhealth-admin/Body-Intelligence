import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/catalog_nutrient_evidence.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../shared/widgets/bil_pearl_alert_dialog.dart';
import '../../daily_log/domain/diary_day_evidence.dart';
import '../../foods/providers/food_provider.dart';
import '../domain/serving_measure.dart';
import '../services/food_presentation_localizer.dart';
import '../services/food_unit_engine.dart';
import '../services/meal_voice_candidate.dart';
import 'nutrition_entry_fields.dart';
import 'nutrition_food_picker.dart';

part 'typed_meal_review.dart';

typedef VoiceMealCommittedItem = ({
  Food food,
  double amount,
  String unit,
  MealItem? committedItem,
});

/// The full phrase stays in foreground review. Selecting a row searches only
/// for that food, through the existing diet-entry picker.
Future<bool> showVoiceMealReview(
  BuildContext context, {
  required MealVoiceCandidate candidate,
  required DateTime date,
  required String mealType,
  required MealRepository repository,
  required bool Function() isCurrent,
  void Function(List<VoiceMealCommittedItem> items)? onCommitted,
  Future<DiaryDayEvidence?> Function()? captureDayEvidence,
}) async {
  if (!isCurrent()) return false;
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _VoiceMealReview(
          candidate: candidate,
          date: date,
          mealType: mealType,
          repository: repository,
          isCurrent: isCurrent,
          onCommitted: onCommitted,
          captureDayEvidence: captureDayEvidence,
        ),
      ) ??
      false;
}

class _VoiceMealReview extends ConsumerStatefulWidget {
  const _VoiceMealReview({
    required this.candidate,
    required this.date,
    required this.mealType,
    required this.repository,
    required this.isCurrent,
    this.onCommitted,
    this.captureDayEvidence,
  });

  final MealVoiceCandidate candidate;
  final DateTime date;
  final String mealType;
  final MealRepository repository;
  final bool Function() isCurrent;
  final void Function(List<VoiceMealCommittedItem> items)? onCommitted;
  final Future<DiaryDayEvidence?> Function()? captureDayEvidence;

  @override
  ConsumerState<_VoiceMealReview> createState() => _VoiceMealReviewState();
}

class _VoiceMealReviewState extends ConsumerState<_VoiceMealReview> {
  late final _rows = [
    for (final item in widget.candidate.reviewItems) _VoiceMealRow(item),
  ];
  void _chooseInterpretation(List<MealVoiceReviewItem> items) {
    if (_rows.isNotEmpty || !_checkCurrent()) return;
    setState(() {
      _rows.addAll(items.map(_VoiceMealRow.new));
      _message = null;
    });
  }

  final _requestId = const Uuid().v4();
  bool _saving = false;
  bool _picking = false;
  String? _message;

  String _t(String en, String ar) => nutritionEntryText(context, en, ar);

  @override
  void dispose() {
    for (final row in _rows) {
      row.quantity.dispose();
    }
    super.dispose();
  }

  bool _checkCurrent() {
    if (widget.isCurrent()) return true;
    setState(() {
      _message = _t(
        'The diary changed. Close this review and start again.',
        'تغيّرت اليومية. أغلق المراجعة وابدأ من جديد.',
      );
    });
    return false;
  }

  Future<void> _pick(_VoiceMealRow row) async {
    if (_picking || _saving || !_checkCurrent()) return;
    setState(() => _picking = true);
    try {
      final food = await selectNutritionFood(
        context,
        initialQuery: row.item.foodQuery,
      );
      if (!mounted || food == null || !_checkCurrent()) return;
      final nativeUnit = row.accepts(food);
      final cup = row.requestsCatalogCup && !nativeUnit
          ? await ref
                .read(foodRuntimeSearchAuthorityProvider)
                .documentedCupServingFor(food)
          : null;
      final approvedScoop = row.item.isScoop && nativeUnit
          ? await widget.repository.approvedVoiceScoop(
              food,
              isCurrent: () => mounted && widget.isCurrent(),
            )
          : null;
      if (!mounted || !_checkCurrent()) return;
      setState(() {
        final selected =
            (nativeUnit || cup != null) &&
                (!row.item.isScoop ||
                    approvedScoop != null ||
                    FoodUnitEngine.tryParse(food.servingUnit) != null)
            ? food
            : null;
        if (row.item.isScoop) {
          row.scoop = approvedScoop;
          row.quantity.text = approvedScoop == null
              ? ''
              : approvedScoop.quantityInGrams
              ? approvedScoop.grams.toString()
              : '1';
        }
        if (row.food?.id != selected?.id ||
            row.food?.servingUnit != selected?.servingUnit ||
            row.food?.servingSize != selected?.servingSize ||
            row.cup != cup) {
          row.unitConfirmed = false;
          if (row.item.amount == null && row.item.unit == null) {
            row.quantity.clear();
          }
        }
        row.food = selected;
        row.cup = cup;
        _message = row.food != null
            ? null
            : row.item.isScoop
            ? _t(
                'Choose a food with a weight-based serving or your saved scoop.',
                'اختر طعامًا تُقاس حصته بالوزن أو له سكوب محفوظ في حسابك.',
              )
            : row.item.unit == null
            ? _t(
                'Choose a food with a documented serving unit.',
                'اختر طعامًا له وحدة حصة موثقة.',
              )
            : row.item.unit == 'piece'
            ? _t(
                'Choose a loaf or piece with its own serving values.',
                'اختر رغيفًا أو قطعة لها قيم حصة موثقة.',
              )
            : row.requestsCatalogCup
            ? _t(
                'Choose a food with one documented cup measure.',
                'اختر طعامًا له قياس كوب موثق ومحدد.',
              )
            : MealVoiceReviewItem.declaredVolumeUnit(row.item.unit!) != null
            ? _t(
                'Choose a food whose serving uses the specified volume unit.',
                'اختر طعامًا تستخدم حصته وحدة الحجم المحددة.',
              )
            : _t(
                'Choose a food with a weight-based serving.',
                'اختر طعامًا تُقاس حصته بالوزن.',
              );
      });
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _picking || !_checkCurrent()) return;
    final includedRows = _rows.where((row) => row.included).toList();
    if (includedRows.isEmpty) return;
    if (includedRows.any(
      (row) =>
          row.requiresUnitConfirmation &&
          row.food != null &&
          !row.unitConfirmed,
    )) {
      setState(() {
        _message = _t(
          'Confirm the unit shown for this amount before saving.',
          'أكّد الوحدة المعروضة لهذه الكمية قبل الحفظ.',
        );
      });
      return;
    }
    final portions = includedRows
        .map((row) => row.reviewedPortion)
        .nonNulls
        .toList();
    if (portions.length != includedRows.length) {
      setState(() {
        _message = _t(
          'Choose one food per row and enter a valid amount for each.',
          'اختر طعامًا لكل صف وأدخل كمية صحيحة لكل صنف.',
        );
      });
      return;
    }
    final cups = {
      for (final (index, row) in includedRows.indexed) index: ?row.reviewedCup,
    };
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final readCup = cups.isEmpty
          ? null
          : ref
                .read(foodRuntimeSearchAuthorityProvider)
                .documentedCupServingFor;
      final dayEvidence = await widget.captureDayEvidence?.call();
      if (!mounted || !widget.isCurrent()) return;
      final mealId = await widget.repository.addReviewedVoiceItemsAtomically(
        date: widget.date,
        mealType: widget.mealType,
        reviewRequestId: _requestId,
        items: portions,
        isCurrent: () => mounted && widget.isCurrent(),
        documentedCups: cups,
        readDocumentedCup: readCup,
        dayEvidence: dayEvidence,
        approvedScoopDigests: {
          for (final (index, row) in includedRows.indexed)
            if (row.appliedScoopDigest case final String digest) index: digest,
        },
      );
      if (mounted && widget.onCommitted != null) {
        var committed = const <MealItem>[];
        try {
          committed = await widget.repository.getMealItems(mealId);
        } on Object {
          // A read-back problem cannot make the committed meal a failure.
        }
        if (mounted && widget.isCurrent()) {
          try {
            widget.onCommitted?.call([
              for (final (index, row) in includedRows.indexed)
                if (row.food case final food?)
                  if (row.reviewedPortion case final portion?)
                    (
                      food: food,
                      amount:
                          parseNutritionNumber(row.quantity.text) ??
                          portion.quantity,
                      unit: row.displayUnit ?? food.servingUnit,
                      committedItem:
                          committed.length == includedRows.length &&
                              committed[index].foodId == food.id
                          ? committed[index]
                          : null,
                    ),
            ]);
          } on Object {
            // A receipt is presentation-only; it cannot change a committed meal.
          }
        }
      }
      if (mounted) Navigator.pop(context, true);
    } on Object {
      if (!mounted || !_checkCurrent()) return;
      setState(() {
        _message = _t(
          'Nothing was saved. Check the portions and whether the diary is open, then retry.',
          'لم يُحفظ شيء. راجع الحصص وتأكد من فتح اليومية ثم أعد المحاولة.',
        );
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _cupBasisLabel(DocumentedFoodCountServing serving) {
    final label = serving.measure.label;
    final grams = formatNutritionPortionInput(serving.measure.grams);
    final size = label.substring('cup'.length);
    return _t(
      'USDA: 1 $label weighs $grams g.',
      'وزارة الزراعة الأمريكية: كوب واحد${size.replaceAll('fl oz', 'أونصة سائلة')} يزن $grams غرام.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(widget.date);
    final meal = nutritionMealType(context, widget.mealType);
    final scheme = Theme.of(context).colorScheme;
    final hasIncludedFood = _rows.any((row) => row.included);
    final hasMissingFood = widget.candidate.pendingReviewItems.any(
      (item) => item.foodQuery.isEmpty,
    );
    final reviewedText = widget.candidate.originalTranscript;
    final transcribedText =
        widget.candidate.recognizerTranscript ?? reviewedText;
    return PopScope(
      canPop: !_saving,
      child: BilPearlAlertDialog(
        title: Text(_t('Review your foods', 'راجع أصناف وجبتك')),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.restaurant_outlined,
                      size: 18,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$date · $meal',
                        key: const Key('voice-meal-destination'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              transcribedText,
              key: const Key('voice-meal-original-transcript'),
            ),
            if (reviewedText != transcribedText) ...[
              const SizedBox(height: 8),
              Text(_t('Reviewed phrase', 'العبارة بعد المراجعة')),
              Text(
                reviewedText,
                key: const Key('voice-meal-reviewed-transcript'),
              ),
            ],
            const SizedBox(height: 12),
            if (_rows.isEmpty &&
                widget.candidate.pendingReviewItems.isNotEmpty) ...[
              Text(
                _t(
                  hasMissingFood
                      ? 'Review the foods separately and choose the missing food.'
                      : 'Review the foods separately or search for one dish.',
                  hasMissingFood
                      ? 'راجع الأصناف منفصلة واختر الطعام الناقص.'
                      : 'راجع الأصناف منفصلة أو ابحث عن طبق واحد.',
                ),
              ),
              OutlinedButton(
                key: const Key('voice-meal-review-separately'),
                onPressed: () =>
                    _chooseInterpretation(widget.candidate.pendingReviewItems),
                child: Text(_t('Review separately', 'راجعها منفصلة')),
              ),
              if (!hasMissingFood)
                OutlinedButton(
                  key: const Key('voice-meal-search-combined-dish'),
                  onPressed: () => _chooseInterpretation([
                    MealVoiceReviewItem.unresolved(
                      foodQuery: widget.candidate.editableText,
                    ),
                  ]),
                  child: Text(_t('Search for one dish', 'ابحث عن طبق واحد')),
                ),
            ],
            for (final (index, row) in _rows.indexed) ...[
              if (index > 0) const Divider(),
              Row(
                children: [
                  Checkbox(
                    key: ValueKey('voice-meal-include-$index'),
                    value: row.included,
                    semanticLabel: row.item.foodQuery.isEmpty
                        ? _t('Include this item', 'أدرج هذا الصنف')
                        : _t(
                            'Include ${row.item.foodQuery}',
                            'أدرج ${row.item.foodQuery}',
                          ),
                    onChanged: _saving || _picking
                        ? null
                        : (value) => setState(() {
                            row.included = value ?? false;
                            _message = null;
                          }),
                  ),
                  Expanded(
                    child: Text(
                      row.item.foodQuery.isEmpty
                          ? _t('Food not specified', 'لم يُحدّد الطعام')
                          : row.item.foodQuery,
                      key: ValueKey('voice-meal-item-$index'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: row.included ? null : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              if (!row.included)
                Text(
                  _t('Excluded from this meal', 'مستبعد من هذه الوجبة'),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              if (row.included) ...[
                OutlinedButton(
                  key: ValueKey('voice-meal-pick-$index'),
                  onPressed: _saving || _picking ? null : () => _pick(row),
                  child: Text(
                    row.food == null
                        ? _t('Choose food', 'اختر الطعام')
                        : FoodPresentationLocalizer.foodName(
                            name: row.food!.name,
                            arabicName: row.food!.arabicName,
                            localeTag: locale,
                            isCustom: row.food!.isCustom,
                            source: row.food!.source,
                          ),
                  ),
                ),
                if (row.item.spokenPortion case final String spoken)
                  Text(
                    _t(
                      'Confirm the serving for “$spoken”.',
                      'أكّد نوع الحصة التي تقصدها بـ«$spoken».',
                    ),
                  ),
                if (row.item.isScoop)
                  Text(
                    row.scoop == null
                        ? _t(
                            'Confirm the weight of one scoop.',
                            'أكّد وزن سكوب واحد.',
                          )
                        : _t(
                            'Your saved scoop for this food is ${row.scoop!.grams} g.',
                            'وزن سكوبك المحفوظ لهذا الطعام هو ${row.scoop!.grams} غرام.',
                          ),
                    key: ValueKey('voice-meal-scoop-basis-$index'),
                  ),
                if (row.cup case final serving?)
                  Text(
                    _cupBasisLabel(serving),
                    key: ValueKey('voice-meal-cup-basis-$index'),
                  ),
                if (row.food case final food?
                    when row.cup != null &&
                        CatalogNutrientEvidence.hasUsdaSugarDiscrepancy(food))
                  Text(
                    _t(
                      'USDA reports sugar above total carbohydrates. Sugar will appear as unknown in this meal.',
                      'قيمة السكر في مصدر USDA أعلى من الكربوهيدرات الكلية. سيظهر السكر غير معروف في هذه الوجبة.',
                    ),
                    key: ValueKey('voice-meal-source-conflict-$index'),
                  ),
                if (row.displayUnit case final String unit
                    when row.requiresUnitConfirmation)
                  CheckboxListTile(
                    key: ValueKey('voice-meal-confirm-unit-$index'),
                    contentPadding: EdgeInsets.zero,
                    value: row.unitConfirmed,
                    onChanged: _saving || _picking
                        ? null
                        : (value) => setState(() {
                            row.unitConfirmed = value ?? false;
                            _message = null;
                          }),
                    title: Text(
                      _t(
                        'Use the documented unit (${FoodPresentationLocalizer.servingUnit(unit, locale)})',
                        'استخدم الوحدة الموثقة (${FoodPresentationLocalizer.servingUnit(unit, locale)})',
                      ),
                    ),
                  ),
                TextField(
                  key: ValueKey('voice-meal-quantity-$index'),
                  controller: row.quantity,
                  enabled: !_saving && !_picking && row.displayUnit != null,
                  readOnly: row.scoop?.quantityInGrams == false,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: row.displayUnit == null
                        ? _t(
                            'Choose a serving before entering a quantity',
                            'اختر الحصة قبل إدخال الكمية',
                          )
                        : '${_t('Quantity', 'الكمية')} (${FoodPresentationLocalizer.servingUnit(row.displayUnit!, locale)})',
                  ),
                ),
              ],
            ],
            if (_message != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _message!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            key: const Key('voice-meal-cancel'),
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: Text(context.strings.text('Cancel')),
          ),
          FilledButton(
            key: const Key('voice-meal-save'),
            onPressed: _saving || _picking || !hasIncludedFood ? null : _save,
            child: Text(
              context.strings.text(_saving ? 'Saving…' : 'Save meal'),
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceMealRow {
  _VoiceMealRow(this.item)
    : quantity = TextEditingController(
        text: item.isScoop ? '' : item.amount?.toString() ?? '',
      );

  final MealVoiceReviewItem item;
  final TextEditingController quantity;
  Food? food;
  ApprovedVoiceScoop? scoop;
  DocumentedFoodCountServing? cup;
  bool unitConfirmed = false;
  bool included = true;

  bool get requestsCatalogCup =>
      item.unit != null &&
      MealVoiceReviewItem.declaredVolumeUnit(item.unit!) == 'cup';

  bool get requiresUnitConfirmation =>
      item.requiresExplicitUnitConfirmation || cup != null;

  DocumentedFoodCountSelection? get reviewedCup {
    final serving = cup;
    final count = parseNutritionNumber(quantity.text);
    if (serving == null ||
        !unitConfirmed ||
        count == null ||
        !count.isFinite ||
        count < .001 ||
        count > 100000) {
      return null;
    }
    final grams = count * serving.measure.grams;
    if (grams < .001 || grams > 100000) return null;
    return (serving: serving, count: count);
  }

  String? get displayUnit => item.isScoop
      ? food == null
            ? null
            : scoop?.quantityInGrams == false
            ? 'scoop'
            : 'g'
      : item.unit ?? food?.servingUnit;

  String? get appliedScoopDigest {
    final basis = scoop;
    if (basis == null ||
        parseNutritionNumber(quantity.text) !=
            (basis.quantityInGrams ? basis.grams : 1)) {
      return null;
    }
    return basis.approvalDigest;
  }

  bool accepts(Food choice) => item.acceptsServing(
    selectedUnit: choice.servingUnit,
    selectedBasisAmount: choice.servingSize,
  );

  ({int foodId, double quantity, bool quantityInGrams})? get reviewedPortion {
    final selected = food;
    if (selected == null) return null;
    if (cup != null) {
      final selection = reviewedCup;
      if (selection == null) return null;
      return (
        foodId: selected.id,
        quantity: selection.count * selection.serving.measure.grams,
        quantityInGrams: true,
      );
    }
    if (item.isScoop) {
      final amount = parseNutritionNumber(quantity.text);
      if (amount == null ||
          !amount.isFinite ||
          amount <= 0 ||
          amount > 100000) {
        return null;
      }
      final mass = FoodUnitEngine.tryParse(selected.servingUnit) != null;
      if (!mass && (amount != 1 || appliedScoopDigest == null)) return null;
      return (foodId: selected.id, quantity: amount, quantityInGrams: mass);
    }
    final portion = item.resolveReviewedPortion(
      enteredAmount: parseNutritionNumber(quantity.text),
      selectedUnit: selected.servingUnit,
      selectedBasisAmount: selected.servingSize,
      unitConfirmed: unitConfirmed,
    );
    if (portion == null) return null;
    return (
      foodId: selected.id,
      quantity: portion.quantity,
      quantityInGrams: portion.quantityInGrams,
    );
  }
}
