import '../../../shared/widgets/bil_page_heading.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../../../shared/widgets/bil_pinned_header_body.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/meal_repository.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../foods/providers/food_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../../recipe_import/domain/trusted_recipe.dart';
import '../../recipe_import/providers/trusted_recipe_providers.dart';
import '../../recipe_import/repositories/trusted_recipe_repository.dart';
import '../../recipe_import/services/trusted_recipe_diary_service.dart';
import 'nutrition_entry_fields.dart';

/// Choosing a recipe never logs it. The member explicitly chooses the number
/// of servings, destination day, meal, and confirms a single atomic write.
class RecipeDiaryConfirmationPage extends ConsumerStatefulWidget {
  const RecipeDiaryConfirmationPage({
    required SavedTrustedRecipe saved,
    required DateTime initialDate,
    required String initialMealType,
    Key? key,
  }) : this._(saved, null, null, initialDate, initialMealType, key: key);

  const RecipeDiaryConfirmationPage.catalog({
    required TrustedRecipeDraft recipe,
    required DateTime initialDate,
    required String initialMealType,
    required bool Function() canUseCatalogRecipe,
    Key? key,
  }) : this._(
         null,
         recipe,
         canUseCatalogRecipe,
         initialDate,
         initialMealType,
         key: key,
       );

  const RecipeDiaryConfirmationPage._(
    this._saved,
    this._catalogRecipe,
    this._canUseCatalogRecipe,
    this.initialDate,
    this.initialMealType, {
    super.key,
  });

  final SavedTrustedRecipe? _saved;
  final TrustedRecipeDraft? _catalogRecipe;
  TrustedRecipeDraft get recipe => _catalogRecipe ?? _saved!.recipe;
  final bool Function()? _canUseCatalogRecipe;
  final DateTime initialDate;
  final String initialMealType;
  @override
  ConsumerState<RecipeDiaryConfirmationPage> createState() =>
      _RecipeDiaryConfirmationPageState();
}

class _RecipeDiaryConfirmationPageState
    extends ConsumerState<RecipeDiaryConfirmationPage> {
  final _servings = TextEditingController(text: '1');
  final _grams = TextEditingController();
  bool _weighed = false;
  late DateTime _date;
  late String _type;
  late MealRepository _meals;
  late TrustedRecipeRepository _recipes;
  bool _saving = false, _retired = false;
  String? _error;
  String t(String en, String ar) => nutritionEntryText(context, en, ar);
  bool get _current =>
      mounted &&
      !_retired &&
      identical(_meals, ref.read(mealRepositoryProvider)) &&
      identical(_recipes, ref.read(trustedRecipeRepositoryProvider)) &&
      (widget._canUseCatalogRecipe?.call() ?? true);
  @override
  void initState() {
    super.initState();
    _date = DateUtils.dateOnly(widget.initialDate);
    _type = nutritionMealTypes.contains(widget.initialMealType)
        ? widget.initialMealType
        : 'lunch';
    _meals = ref.read(mealRepositoryProvider);
    _recipes = ref.read(trustedRecipeRepositoryProvider);
  }

  @override
  void dispose() {
    _servings.dispose();
    _grams.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_current || _saving) return;
    final servings = _selectedServings;
    if (servings == null) {
      setState(
        () => _error = t(
          'Enter a positive number of servings, up to 100.',
          'أدخل عدد حصص موجبًا لا يتجاوز 100.',
        ),
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget._saved case final saved?) {
        final rows = await _recipes.load();
        if (!_current) return;
        final current = rows.where((row) => row.id == saved.id).firstOrNull;
        if (current == null ||
            jsonEncode(current.recipe.toJson()) !=
                jsonEncode(widget.recipe.toJson())) {
          throw StateError('Recipe changed. Reopen the current saved recipe.');
        }
      }
      final service = TrustedRecipeDiaryService(
        ref.read(foodRepositoryProvider),
        _meals,
      );
      if (_weighed) {
        await service.addWeighedRecipe(
          recipe: widget.recipe,
          date: _date,
          mealType: _type,
          grams: parseNutritionNumber(_grams.text)!,
          isCurrent: () => _current,
        );
      } else {
        await service.addRecipeServing(
          recipe: widget.recipe,
          date: _date,
          mealType: _type,
          servings: servings,
          isCurrent: () => _current,
        );
      }
      if (mounted && _current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${t('Recipe added to', 'أُضيفت الوصفة إلى')} ${MaterialLocalizations.of(context).formatMediumDate(_date)} · ${nutritionMealType(context, _type)}',
            ),
          ),
        );
        Navigator.pop(context, true);
      }
    } on Object {
      if (_current) {
        setState(
          () => _error = t(
            'Could not log the recipe. Check the recipe and confirm that the selected day is open. Your choices remain here.',
            'تعذر تسجيل الوصفة. راجع الوصفة وتأكد من أن يوم التسجيل مفتوح. اختياراتك باقية هنا.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(mealRepositoryProvider, (previous, next) {
      _retired = true;
      if (mounted) {
        setState(
          () => _error = t(
            'Account changed. Reopen the recipe.',
            'تغيّر الحساب. أعد فتح الوصفة.',
          ),
        );
      }
    });
    if (widget._canUseCatalogRecipe != null) {
      ref.watch(dietaryPreferencesProvider);
      ref.watch(verifiedSubscriptionAccessProvider);
      ref.watch(verifiedEntitlementOwnerIdProvider);
      ref.watch(verifiedEntitlementOwnerVisitProvider);
    }
    final catalogAccess = widget._canUseCatalogRecipe?.call() ?? true;
    final nutrition = catalogAccess ? widget.recipe.nutrition : null;
    final servings = _selectedServings;
    final valid = nutrition != null && servings != null;
    final batch = widget.recipe.cookedWeightGrams;
    final per100 = widget.recipe.servingsForGrams(100);
    final enabled = !_saving && !_retired && catalogAccess;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(t('Log recipe', 'تسجيل الوصفة'))),
        body: BilPinnedHeaderBody(
          header: Padding(
            key: const Key('recipe-diary-pinned-header'),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Text(
              catalogAccess
                  ? widget.recipe.name
                  : t('Recipe unavailable', 'الوصفة غير متاحة'),
              style: bilPageHeadingStyle(context),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              Text(
                t(
                  'Nutrition below is for the selected servings, not the entire recipe. Review the destination before confirming.',
                  'القيم التالية للحصص المختارة، وليست لكل الوصفة. راجع وجهة التسجيل قبل التأكيد.',
                ),
              ),
              const SizedBox(height: 16),
              if (batch != null)
                SwitchListTile(
                  key: const Key('recipe-use-grams'),
                  title: Text(
                    t('Weigh my portion in grams', 'وزن حصتي بالغرام'),
                  ),
                  subtitle: Text(
                    "${t('Net cooked weight', 'صافي وزن الطعام المطبوخ')} · $batch ${t('g', 'غ')}",
                  ),
                  value: _weighed,
                  onChanged: enabled
                      ? (value) => setState(() => _weighed = value)
                      : null,
                ),
              TextField(
                key: ValueKey(
                  _weighed ? 'recipe-portion-grams' : 'recipe-portion-servings',
                ),
                controller: _weighed ? _grams : _servings,
                enabled: enabled,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _weighed
                      ? t('Portion weight (g)', 'وزن حصتي (غ)')
                      : t('Number of servings', 'عدد الحصص'),
                  errorText:
                      _weighed && _grams.text.isNotEmpty && servings == null
                      ? t(
                          'Enter a weight from 0.001 to 100,000 g.',
                          'أدخل وزنًا بين ٠٫٠٠١ و١٠٠٬٠٠٠ غرام.',
                        )
                      : null,
                ),
              ),
              if (_weighed && valid)
                Text(
                  '${(servings / widget.recipe.servings * 100).toStringAsFixed(1)}% ${t('of the recipe', 'من الوصفة')}',
                ),
              if (valid)
                _nutritionCard(
                  nutrition,
                  servings,
                  heading: _weighed ? t('Your portion', 'حصتك') : null,
                ),
              if (_weighed && nutrition != null && per100 != null)
                _nutritionCard(
                  nutrition,
                  per100,
                  heading: t('Per 100 g', 'لكل ١٠٠ غ'),
                ),
              nutritionDestinationFields(
                context,
                date: _date,
                type: _type,
                enabled: enabled,
                onDate: (date) {
                  if (mounted) setState(() => _date = date);
                },
                onType: (type) => setState(() => _type = type),
              ),
              const SizedBox(height: 16),
              Text(
                t(
                  'Existing diary food is kept. Saving this recipe again later intentionally adds another portion.',
                  'تبقى أطعمة اليوميات القائمة. تسجيل الوصفة لاحقًا مرة أخرى يضيف حصة أخرى عمدًا.',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              FilledButton.icon(
                key: const Key('confirm-recipe-diary-serving'),
                onPressed: enabled && valid ? _save : null,
                icon: const Icon(Icons.check),
                label: Text(
                  _saving
                      ? t('Saving…', 'جارٍ الحفظ…')
                      : t('Confirm and log', 'تأكيد التسجيل'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nutritionCard(
    TrustedRecipeNutrition nutrition,
    double factor, {
    String? heading,
  }) => BilPearlMaterialCard(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          if (heading != null)
            Text(heading, style: Theme.of(context).textTheme.titleSmall),
          Text(
            '${(nutrition.caloriesKcal * factor).toStringAsFixed(1)} ${t('kcal', 'سعرة')}',
          ),
          Text(
            '${t('Protein', 'بروتين')}: ${(nutrition.proteinG * factor).toStringAsFixed(1)} ${t('g', 'جم')}',
          ),
          Text(
            '${t('Carbohydrates', 'كربوهيدرات')}: ${(nutrition.carbohydrateG * factor).toStringAsFixed(1)} ${t('g', 'جم')}',
          ),
          Text(
            '${t('Fat', 'دهون')}: ${(nutrition.fatG * factor).toStringAsFixed(1)} ${t('g', 'جم')}',
          ),
          if (nutrition.fiberG != null)
            Text(
              '${t('Fiber', 'ألياف')}: ${(nutrition.fiberG! * factor).toStringAsFixed(1)} ${t('g', 'جم')}',
            ),
        ],
      ),
    ),
  );

  double? get _selectedServings {
    if (!_weighed) {
      final count = parseNutritionNumber(_servings.text);
      return count != null && count > 0 && count <= 100 ? count : null;
    }
    final grams = parseNutritionNumber(_grams.text);
    final batch = widget.recipe.cookedWeightGrams;
    if (grams == null || grams < .001 || grams > 100000 || batch == null) {
      return null;
    }
    return widget.recipe.servingsForGrams(grams);
  }
}
