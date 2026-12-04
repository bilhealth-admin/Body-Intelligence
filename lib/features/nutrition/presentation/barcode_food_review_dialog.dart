import '../../../shared/widgets/bil_pearl_material.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/stored_printed_label_nutrition.dart';
import '../../../data/repositories/food_repository.dart';
import '../../community/presentation/product_review_submission_dialog.dart';
import '../domain/barcode_identity.dart';
import '../domain/barcode_volume_portions.dart';
import '../domain/unified_food.dart';
import '../services/food_presentation_localizer.dart';
import '../services/food_runtime_search_models.dart';
import 'barcode_runtime_copy.dart';
import 'custom_food_dialog.dart';
import 'confirmed_printed_label_facts.dart';
import 'nutrition_copy.dart';
import 'product_identity_copy.dart';

part 'barcode_food_review_copy.dart';

Set<String> get barcodeReviewTags => _BarcodeReviewCopy.supportedTags;

enum _UnresolvedDiaryBarcodeAction { submitForReview, enterLabel }

/// Shared barcode result review used before either diary entry can be saved.
Future<Food?> showDiaryBarcodeLookupReview(
  BuildContext context, {
  required FoodRuntimeBarcodeResult outcome,
  required bool Function() isCurrent,
  FoodRepository? customFoodRepository,
}) async {
  if (!context.mounted || !isCurrent()) return null;
  if (outcome.found && outcome.foods.isNotEmpty) {
    final selected = await showBarcodeFoodReviewDialog(
      context,
      barcode: outcome.normalizedBarcode,
      candidates: outcome.foods,
      source: outcome.source,
      ingredients: outcome.ingredients,
      volume: outcome.volume,
    );
    return context.mounted && isCurrent() ? selected : null;
  }

  final locale = Localizations.localeOf(context);
  final copy = BarcodeRuntimeCopy.of(locale.toLanguageTag());
  final arabic = locale.languageCode == 'ar';
  final product = outcome.product;
  final barcode = BarcodeIdentity.parse(outcome.normalizedBarcode);
  final canEnterLabel =
      customFoodRepository != null &&
      outcome.status == FoodRuntimeBarcodeStatus.notFound &&
      product == null &&
      barcode.isValid &&
      barcode.digits == outcome.normalizedBarcode;
  final String title;
  final String body;
  if (product != null) {
    title = productKindLabel(
      product.kind,
      arabic: arabic,
      languageCode: locale.languageCode,
    );
    body = [
      productIdentityExplanation(
        product,
        arabic: arabic,
        languageCode: locale.languageCode,
      ),
      if (outcome.ingredients?.trim().isNotEmpty == true)
        '${context.strings.text('Ingredients')}: ${outcome.ingredients!.trim()}',
    ].join('\n\n');
  } else {
    (title, body) = switch (outcome.status) {
      FoodRuntimeBarcodeStatus.invalid => (copy.invalidTitle, copy.invalidBody),
      FoodRuntimeBarcodeStatus.notFound => (
        copy.notFoundTitle,
        copy.notFoundBody,
      ),
      _ => (copy.unavailableTitle, copy.unavailableBody),
    };
  }

  final action = await showDialog<_UnresolvedDiaryBarcodeAction>(
    context: context,
    builder: (dialogContext) => BilPearlMaterialAlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        if (!outcome.invalid)
          TextButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              _UnresolvedDiaryBarcodeAction.submitForReview,
            ),
            child: Text(
              nutritionText(
                dialogContext,
                'Submit for review',
                'إرسال للمراجعة',
              ),
            ),
          ),
        if (canEnterLabel) ...[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.strings.text('OK')),
          ),
          FilledButton(
            key: const Key('diary-barcode-enter-label'),
            onPressed: () => Navigator.pop(
              dialogContext,
              _UnresolvedDiaryBarcodeAction.enterLabel,
            ),
            child: Text(
              nutritionText(context, 'Enter label values', 'أدخل قيم الملصق'),
            ),
          ),
        ] else
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.strings.text('OK')),
          ),
      ],
    ),
  );
  if (!context.mounted || !isCurrent()) return null;
  if (action == _UnresolvedDiaryBarcodeAction.enterLabel &&
      customFoodRepository != null &&
      canEnterLabel) {
    return showCreateCustomFoodDialog(
      context,
      repository: customFoodRepository,
      isCurrent: isCurrent,
      initialBarcode: barcode.digits,
      lockBarcode: true,
    );
  }
  if (action == _UnresolvedDiaryBarcodeAction.submitForReview) {
    await showProductReviewSubmissionDialog(
      context,
      barcode: outcome.normalizedBarcode,
      suggestedProduct: product,
    );
  }
  return null;
}

Future<Food?> showBarcodeFoodReviewDialog(
  BuildContext context, {
  required String barcode,
  required List<Food> candidates,
  FoodRuntimeSearchSource? source,
  String? ingredients,
  BarcodeVolumePortions? volume,
}) async {
  if (candidates.isEmpty) return null;
  final printedLabelScope =
      candidates.any(
        (food) => StoredPrintedLabelNutrition.readFood(food) != null,
      )
      ? ProviderScope.containerOf(context, listen: false)
      : null;
  var selected = candidates.first;
  final locale = Localizations.localeOf(context);
  final copy = _BarcodeReviewCopy.of(locale);
  final volumeUnit = FoodPresentationLocalizer.milliliterUnit(
    BilLocalePolicy.canonicalTag(locale),
  );
  return showDialog<Food>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => BilPearlMaterialAlertDialog(
        title: Text(copy.title, key: const Key('barcode-food-review-title')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${copy.barcode}: $barcode'),
              if (source == FoodRuntimeSearchSource.localOnly)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    nutritionText(
                      context,
                      'Showing results available on this device.',
                      'تظهر النتائج المتاحة على هذا الجهاز.',
                    ),
                    key: const Key('barcode-food-review-local-source'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              RadioGroup<int>(
                groupValue: candidates.indexOf(selected),
                onChanged: (index) {
                  if (index != null) {
                    setDialogState(() => selected = candidates[index]);
                  }
                },
                child: Column(
                  children: [
                    for (var index = 0; index < candidates.length; index++)
                      Builder(
                        builder: (_) {
                          final food = candidates[index];
                          return RadioListTile<int>(
                            value: index,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              food.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${volume == null ? copy.serving : nutritionText(context, 'Nutrition basis', 'أساس القيم الغذائية')}: '
                              '${_number(food.servingSize)} '
                              '${volume == null ? food.servingUnit : volumeUnit}\n'
                              '${copy.source}: ${food.source} · '
                              '${food.verified ? copy.verified : copy.unverified}',
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              if (volume?.servingMl case final amount?)
                Text(
                  '${nutritionText(context, 'Label serving', 'حصة الملصق')}: '
                  '${_number(amount)} $volumeUnit',
                  key: const Key('barcode-food-label-volume'),
                ),
              if (volume?.packageMl case final amount?)
                Text(
                  '${nutritionText(context, 'Package volume', 'حجم العبوة')}: '
                  '${_number(amount)} $volumeUnit',
                  key: const Key('barcode-food-package-volume'),
                ),
              for (final line in _nutritionLines(selected, copy))
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(line),
                ),
              if (printedLabelScope != null)
                UncontrolledProviderScope(
                  container: printedLabelScope,
                  child: ConfirmedPrintedLabelFacts(
                    food: selected,
                    quantity: selected.servingSize,
                    unit: selected.servingUnit,
                    displayedName: selected.name,
                  ),
                ),
              if (ingredients?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 8),
                Text(
                  '${copy.ingredients}: ${ingredients!.trim()}',
                  key: const Key('barcode-food-review-ingredients'),
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Text(copy.notice, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(copy.cancel),
          ),
          FilledButton(
            key: const Key('barcode-food-review-confirm'),
            onPressed: () => Navigator.pop(dialogContext, selected),
            child: Text(copy.useFood),
          ),
        ],
      ),
    ),
  );
}

List<String> _nutritionLines(Food food, _BarcodeReviewCopy copy) {
  bool known(FoodNutrient nutrient) =>
      UnifiedFood.evidenceFromMask(food.nutrientEvidenceMask, nutrient);
  String amount(double value, String unit) => '${_number(value)} $unit';
  final lines = <String>[
    if (known(FoodNutrient.calories))
      '${copy.calories}: ${amount(food.calories, 'kcal')}',
    if (known(FoodNutrient.protein))
      '${copy.protein}: ${amount(food.protein, 'g')}',
    if (known(FoodNutrient.carbohydrates))
      '${copy.carbohydrates}: ${amount(food.carbs, 'g')}',
    if (known(FoodNutrient.fat)) '${copy.fat}: ${amount(food.fats, 'g')}',
    if (known(FoodNutrient.fiber)) '${copy.fiber}: ${amount(food.fiber, 'g')}',
    if (known(FoodNutrient.sugar)) '${copy.sugar}: ${amount(food.sugar, 'g')}',
    if (known(FoodNutrient.sodium))
      '${copy.sodium}: ${amount(food.sodium, 'mg')}',
  ];
  return lines.isEmpty ? <String>[copy.nutritionUnavailable] : lines;
}

String _number(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');
