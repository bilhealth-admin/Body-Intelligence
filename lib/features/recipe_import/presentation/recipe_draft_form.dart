import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../nutrition/services/food_presentation_localizer.dart';
import '../domain/trusted_recipe.dart';
import '../domain/recipe_ingredient_evidence.dart';
import '../../nutrition/presentation/nutrition_food_picker.dart';
import '../services/trusted_recipe_parser.dart';
import 'recipe_editor_copy.dart';
import 'recipe_link_import_dialog.dart';

/// An existing owner-approved recipe transferred into the manual form.
final class RecipeDraftFormSeed {
  const RecipeDraftFormSeed({
    required this.name,
    required this.ingredients,
    required this.steps,
    required this.isOwnerCurrent,
  });

  final String name;
  final List<PastedRecipeIngredient> ingredients;
  final List<String> steps;
  final bool Function() isOwnerCurrent;
}

/// A human-facing editor. Serialization and validation stay internal.
class RecipeDraftForm extends StatefulWidget {
  const RecipeDraftForm({
    required this.onReview,
    this.initial,
    this.initialPastedLines = const {},
    this.seed,
    this.onImportLink,
    super.key,
  }) : assert(initial == null || seed == null);
  final TrustedRecipeDraft? initial;
  final RecipeDraftFormSeed? seed;
  final Map<int, String> initialPastedLines;
  final Future<RecipeLinkSelection?> Function(bool replacesDraft)? onImportLink;
  final Future<void> Function(
    TrustedRecipeDraft, {
    required Map<int, String> pastedLines,
  })
  onReview;

  @override
  State<RecipeDraftForm> createState() => _RecipeDraftFormState();
}

class _RecipeDraftFormState extends State<RecipeDraftForm> {
  late final _name = TextEditingController(
    text: widget.initial?.name ?? widget.seed?.name,
  );
  late final _servings = TextEditingController(
    text:
        widget.initial?.servings.toString() ?? (widget.seed == null ? '2' : ''),
  );
  late final _prep = TextEditingController(
    text: '${widget.initial?.prepMinutes ?? 0}',
  );
  late final _cook = TextEditingController(
    text: '${widget.initial?.cookMinutes ?? 0}',
  );
  late final _steps = TextEditingController(
    text: (widget.initial?.steps ?? widget.seed?.steps)?.join('\n'),
  );
  late final _ingredients = [
    for (final (index, value)
        in (widget.initial?.ingredients ?? const <TrustedRecipeIngredient>[])
            .indexed)
      _IngredientFields(value, originalLine: widget.initialPastedLines[index]),
    if (widget.seed case final seed?)
      for (final row in seed.ingredients) _IngredientFields(null, pasted: row)
    else if (widget.initial == null)
      _IngredientFields(null, isStarter: true),
  ];
  late Uri? _sourceUrl = widget.initial?.sourceUrl;
  bool _busy = false;
  late final _cookedWeight = TextEditingController(
    text: widget.initial?.cookedWeightGrams?.toString(),
  );
  final _emptyVessel = TextEditingController();
  bool _invalid = false;
  bool _invalidWeight = false;
  bool _invalidPastedMeasure = false;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _servings,
      _prep,
      _cook,
      _steps,
      _cookedWeight,
      _emptyVessel,
    ]) {
      controller.dispose();
    }
    for (final row in _ingredients) {
      row.dispose();
    }
    super.dispose();
  }

  num? _number(String text) {
    final normalized = text
        .trim()
        .replaceAll(',', '.')
        .replaceAll('٫', '.')
        .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
          const a = '٠١٢٣٤٥٦٧٨٩';
          const p = '۰۱۲۳۴۵۶۷۸۹';
          final char = match[0]!;
          return '${a.contains(char) ? a.indexOf(char) : p.indexOf(char)}';
        });
    return num.tryParse(normalized);
  }

  bool get _emptyStarter =>
      widget.initial == null &&
      _ingredients.length == 1 &&
      _ingredients.single.isStarter &&
      _ingredients.single.name.text.trim().isEmpty &&
      _ingredients.single.quantity.text.trim().isEmpty;

  bool _needsMeasure(_IngredientFields row) {
    final amount = _number(row.quantity.text);
    return row.unit == null ||
        amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > 100000;
  }

  Future<void> _importLink() async {
    final openDialog = widget.onImportLink;
    if (_busy || openDialog == null) return;
    final replacesDraft =
        !_emptyStarter ||
        _name.text.isNotEmpty ||
        _servings.text != '2' ||
        _prep.text != '0' ||
        _cook.text != '0' ||
        _steps.text.isNotEmpty ||
        _cookedWeight.text.isNotEmpty ||
        _emptyVessel.text.isNotEmpty;
    setState(() => _busy = true);
    try {
      final selection = await openDialog(replacesDraft);
      if (!mounted || selection == null) return;
      final recipe = selection.recipe;
      final previous = List<_IngredientFields>.of(_ingredients);
      setState(() {
        _sourceUrl = selection.source;
        _name.text = recipe.name;
        _servings.text = recipe.servings?.toString() ?? '';
        _prep.text = recipe.prepMinutes?.toString() ?? '';
        _cook.text = recipe.cookMinutes?.toString() ?? '';
        _steps.text = recipe.steps.join('\n');
        _cookedWeight.clear();
        _emptyVessel.clear();
        _ingredients
          ..clear()
          ..addAll([
            for (final row in recipe.ingredients)
              _IngredientFields(null, pasted: row),
          ]);
        _invalid = false;
        _invalidWeight = false;
        _invalidPastedMeasure = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final row in previous) {
          row.dispose();
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteIngredients() async {
    var input = '';
    String? error;
    final available =
        TrustedRecipeParser.ingredientLimit -
        (_emptyStarter ? 0 : _ingredients.length);
    final pasted = await showDialog<List<PastedRecipeIngredient>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          String t(String text) => recipeEditorText(context, text);
          return BilPearlMaterialAlertDialog(
            scrollable: true,
            title: Text(t('Paste ingredients')),
            content: TextField(
              key: const Key('recipe-pasted-ingredients-text'),
              minLines: 3,
              maxLines: 6,
              keyboardType: TextInputType.multiline,
              onChanged: (value) {
                input = value;
                if (error != null) update(() => error = null);
              },
              decoration: InputDecoration(
                labelText: t('One ingredient per line'),
                hintText: t('150 g chicken'),
                errorText: error == null ? null : t(error!),
                errorMaxLines: 3,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(t('Cancel')),
              ),
              FilledButton(
                key: const Key('recipe-apply-pasted-ingredients'),
                onPressed: () {
                  try {
                    final rows = TrustedRecipeParser.pasteIngredientLines(
                      input,
                      availableRows: available,
                    );
                    if (rows.isEmpty) {
                      update(() => error = 'Enter at least one ingredient.');
                      return;
                    }
                    Navigator.pop(context, rows);
                  } on TrustedRecipeParseException {
                    update(
                      () => error = 'A recipe can have up to 100 ingredients.',
                    );
                  }
                },
                child: Text(t('Add ingredients')),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || pasted == null) return;
    final replaced = _emptyStarter ? _ingredients.single : null;
    setState(() {
      if (replaced != null) _ingredients.clear();
      _ingredients.addAll([
        for (final row in pasted) _IngredientFields(null, pasted: row),
      ]);
    });
    if (replaced != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => replaced.dispose());
    }
  }

  Future<void> _review() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _invalid = false;
      _invalidWeight = false;
      _invalidPastedMeasure = false;
    });
    try {
      if (_ingredients.any(
        (row) => row.pastedLine != null && _needsMeasure(row),
      )) {
        setState(() => _invalidPastedMeasure = true);
        return;
      }
      final weighed = _number(_cookedWeight.text);
      final tare = _emptyVessel.text.trim().isEmpty
          ? 0
          : _number(_emptyVessel.text);
      if ((_cookedWeight.text.trim().isNotEmpty ||
              _emptyVessel.text.trim().isNotEmpty) &&
          (weighed == null ||
              !weighed.isFinite ||
              tare == null ||
              !tare.isFinite ||
              tare < 0 ||
              weighed - tare < .001 ||
              weighed - tare > 100000)) {
        setState(() => _invalidWeight = true);
        return;
      }
      final ingredients = [
        for (final row in _ingredients)
          {
            'name': row.name.text.trim(),
            'quantity': _number(row.quantity.text),
            'unit': row.unit,
            'sourceRecordId': ?row.sourceRecordId,
            'reviewedCup': ?row
                .reviewedCupFor(_number(row.quantity.text))
                ?.toJson(),
          },
      ];
      // Source-backed nutrition is only retained when quantities and servings
      // are unchanged. Editing an ingredient must never retain stale macros.
      final unchanged =
          widget.initial != null &&
          _number(_servings.text) == widget.initial!.servings &&
          ingredients.length == widget.initial!.ingredients.length &&
          Iterable<int>.generate(ingredients.length).every((i) {
            final original = widget.initial!.ingredients[i];
            final edited = ingredients[i];
            return edited['name'] == original.name &&
                edited['quantity'] == original.quantity &&
                edited['unit'] == original.unit &&
                edited['sourceRecordId'] == original.sourceRecordId;
          });
      final draft = TrustedRecipeParser.parse(
        jsonEncode({
          'name': _name.text.trim(),
          'servings': _number(_servings.text),
          if (weighed != null) 'cookedWeightGrams': weighed - tare!,
          'prepMinutes': _number(_prep.text),
          'cookMinutes': _number(_cook.text),
          'ingredients': ingredients,
          'steps': _steps.text
              .split('\n')
              .map((v) => v.trim())
              .where((v) => v.isNotEmpty)
              .toList(),
          'sourceUrl': ?_sourceUrl?.toString(),
          if (unchanged) 'nutrition': ?widget.initial?.nutrition?.toJson(),
        }),
      );
      await widget.onReview(
        draft,
        pastedLines: {
          for (final (index, row) in _ingredients.indexed)
            index: ?row.pastedLine,
        },
      );
    } on Object {
      if (mounted) setState(() => _invalid = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String text) => recipeEditorText(context, text);
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    Widget field(
      String key,
      String label,
      TextEditingController controller, {
      bool number = false,
      int lines = 1,
    }) => TextField(
      key: Key(key),
      controller: controller,
      enabled: !_busy,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 12,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : lines > 1
          ? TextInputType.multiline
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: t(label),
        border: const OutlineInputBorder(),
      ),
    );
    return ListView(
      key: const Key('recipe-draft-form'),
      padding: const EdgeInsets.all(20),
      children: [
        if (widget.initial == null && widget.onImportLink != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('recipe-start-link-import'),
              onPressed: _busy ? null : _importLink,
              icon: const Icon(Icons.link_outlined),
              label: Text(t('Import a recipe link')),
            ),
          ),
        if (_sourceUrl != null && widget.onImportLink != null) ...[
          Text(_sourceUrl!.host, style: Theme.of(context).textTheme.bodySmall),
          if (widget.initial == null)
            Text(
              t('Fill in any missing servings, times, and ingredient amounts.'),
            ),
          const SizedBox(height: 12),
        ],
        field('recipe-name', 'Name', _name),
        const SizedBox(height: 12),
        field('recipe-servings', 'Servings', _servings, number: true),
        const SizedBox(height: 12),
        field(
          'recipe-cooked-weight',
          'Cooked weight on scale (g, optional)',
          _cookedWeight,
          number: true,
        ),
        const SizedBox(height: 12),
        field(
          'recipe-vessel-weight',
          'Empty vessel (g, if included on scale)',
          _emptyVessel,
          number: true,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: field(
                'recipe-prep',
                'Prep time (min)',
                _prep,
                number: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: field(
                'recipe-cook',
                'Cook time (min)',
                _cook,
                number: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(t('Ingredients'), style: Theme.of(context).textTheme.titleMedium),
        Text(
          locale.startsWith('ar')
              ? 'اختر كل مكوّن من سجل الطعام وحدد كميته وحالته بدقة. تُحسب القيم لكل حصة من المكونات المرتبطة؛ كتابة الاسم وحده لا تكفي.'
              : 'Link each ingredient to its food record and specify its amount and preparation. Nutrition is calculated per serving; a typed name alone is not nutritional evidence.',
        ),
        TextButton.icon(
          key: const Key('recipe-paste-ingredients'),
          onPressed:
              _busy ||
                  _ingredients.length >= TrustedRecipeParser.ingredientLimit
              ? null
              : _pasteIngredients,
          icon: const Icon(Icons.content_paste_outlined),
          label: Text(t('Paste ingredients')),
        ),
        for (var i = 0; i < _ingredients.length; i++) ...[
          const SizedBox(height: 12),
          if (_ingredients[i].pastedLine case final line?)
            Text(
              line,
              key: ValueKey('recipe-pasted-original-$i'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          field('recipe-ingredient-name-$i', 'Name', _ingredients[i].name),
          TextButton.icon(
            key: ValueKey('recipe-link-ingredient-$i'),
            onPressed: _busy
                ? null
                : () async {
                    final row = _ingredients[i];
                    final food = await selectNutritionFood(
                      context,
                      initialQuery: row.name.text,
                    );
                    if (!mounted ||
                        !context.mounted ||
                        food == null ||
                        _busy ||
                        !_ingredients.contains(row)) {
                      return;
                    }
                    if (RecipeIngredientEvidence.hasPreparationMismatch(
                      row.name.text,
                      food.name,
                      localizedSource: food.arabicName,
                    )) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(t(recipePreparationMismatchText)),
                        ),
                      );
                      return;
                    }
                    final label = FoodPresentationLocalizer.foodName(
                      name: food.name,
                      arabicName: food.arabicName,
                      localeTag: locale,
                      isCustom: food.isCustom,
                      source: food.source,
                    );
                    setState(
                      () => row.link(
                        label,
                        RegExp(r'^usda:\d+$').hasMatch(food.uuid)
                            ? food.uuid
                            : 'local:${food.uuid}',
                      ),
                    );
                  },
            icon: const Icon(Icons.link, size: 19),
            label: Text(
              locale.startsWith('ar')
                  ? 'اختيار الطعام وحساب قيمه'
                  : 'Choose food and calculate nutrition',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: field(
                  'recipe-ingredient-quantity-$i',
                  'Quantity',
                  _ingredients[i].quantity,
                  number: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey((_ingredients[i], _ingredients[i].unit)),
                  initialValue: _ingredients[i].unit,
                  isExpanded: true,
                  hint: Text(t('Choose a unit')),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final unit in TrustedRecipeParser.allowedUnits)
                      DropdownMenuItem(
                        value: unit,
                        child: Text(
                          FoodPresentationLocalizer.servingUnit(unit, locale),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _ingredients[i].unit = value);
                          }
                        },

                  icon: const BilCrystalArrow(
                    extent: 36,
                    child: Icon(Icons.keyboard_arrow_down_rounded),
                  ),
                ),
              ),
              IconButton(
                tooltip: t('Remove'),
                onPressed: _busy || _ingredients.length == 1
                    ? null
                    : () {
                        final removed = _ingredients[i];
                        setState(() => _ingredients.removeAt(i));
                        // Removed controllers are no longer referenced after this frame.
                        WidgetsBinding.instance.addPostFrameCallback(
                          (_) => removed.dispose(),
                        );
                      },
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
        ],
        TextButton.icon(
          onPressed:
              _busy ||
                  _ingredients.length >= TrustedRecipeParser.ingredientLimit
              ? null
              : () => setState(() => _ingredients.add(_IngredientFields(null))),
          icon: const Icon(Icons.add),
          label: Text(t('Add')),
        ),
        const SizedBox(height: 12),
        field('recipe-method', 'Method', _steps, lines: 4),
        if (_invalidPastedMeasure)
          Text(
            t('Check the quantity and unit for the pasted ingredients.'),
            key: const Key('recipe-pasted-ingredient-measure-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_invalidWeight)
          Text(
            t(
              'Check the cooked and vessel weights, or leave both empty to use servings.',
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_invalid)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              t(
                'Check the required fields, quantities, units, times, and steps.',
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('review-imported-recipe'),
          onPressed: _busy ? null : _review,
          child: Text(t('Review recipe')),
        ),
      ],
    );
  }
}

class _IngredientFields {
  _IngredientFields(
    TrustedRecipeIngredient? initial, {
    PastedRecipeIngredient? pasted,
    String? originalLine,
    this.isStarter = false,
  }) : name = TextEditingController(text: initial?.name ?? pasted?.name),
       quantity = TextEditingController(
         text: (initial?.quantity ?? pasted?.quantity)?.toString(),
       ),
       unit = initial?.unit ?? (pasted == null ? 'g' : pasted.unit),
       pastedLine = originalLine ?? pasted?.original,
       _linkedName = initial?.name,
       _sourceRecordId = initial?.sourceRecordId,
       _initialIngredient = initial;

  final TextEditingController name;
  final TextEditingController quantity;
  final String? pastedLine;
  final bool isStarter;
  String? unit;
  String? _linkedName;
  String? _sourceRecordId;
  final TrustedRecipeIngredient? _initialIngredient;

  ReviewedRecipeCup? reviewedCupFor(num? quantity) {
    final original = _initialIngredient;
    if (original == null ||
        original.name != name.text.trim() ||
        original.quantity != quantity ||
        original.unit != unit ||
        original.sourceRecordId != sourceRecordId) {
      return null;
    }
    return original.reviewedCup;
  }

  String? get sourceRecordId =>
      name.text.trim() == _linkedName ? _sourceRecordId : null;

  void link(String label, String recordId) {
    name.text = label;
    _linkedName = label;
    _sourceRecordId = recordId;
  }

  void dispose() {
    name.dispose();
    quantity.dispose();
  }
}
