part of 'trusted_recipe_import_page.dart';

extension _TrustedRecipeIngredientSources on _TrustedRecipeImportPageState {
  Future<void> _ingredientSource(TrustedRecipeIngredient ingredient) async {
    final match = _matchFor(ingredient), id = ingredient.sourceRecordId;
    if (id != null && RegExp(r'^usda:\d+$').hasMatch(id)) {
      await _openSource(
        Uri.parse(
          'https://fdc.nal.usda.gov/food-details/${id.substring(5)}/nutrients',
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => BilPearlMaterialAlertDialog(
        title: Text(_text('Source')),
        content: SingleChildScrollView(
          child: SelectableText(
            '${match?.foodName ?? ingredient.name}\n${match?.food?.source ?? _text('No linked source')}\n'
            '${id ?? ''}\n${match?.food?.servingSize ?? ''} ${match?.food?.servingUnit ?? ''}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_text('Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _openSource(Uri uri) async {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return;
    }
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Object {
      /* Visible failure below. */
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_text('Could not open link.'))));
    }
  }

  String _ingredientStatus(TrustedRecipeIngredient ingredient) {
    final match = _matchFor(ingredient);
    if (match?.status == IngredientMatchStatus.preparationMismatch) {
      return _text(recipePreparationMismatchText);
    }
    if (match?.status != IngredientMatchStatus.exact) {
      return _text('Tap to choose the matching food');
    }
    if ((ingredient.reviewedCup ?? match?.reviewableCup) case final cup?) {
      final definition = cup.definition == 'cup'
          ? _unit('cup')
          : cup.definition;
      final basis = '1 $definition = ${_number(cup.gramsPerCup)} ${_unit('g')}';
      if (ingredient.reviewedCup != null) {
        return 'USDA · ${_number(cup.cups)} ${_unit('cup')} · $basis';
      }
      return 'USDA · $basis';
    }
    final food = match?.food;
    if (food != null &&
        RecipeNutritionCalculator.needsDocumentedWeight(
          ingredient.unit,
          food.servingUnit,
        )) {
      return _text(recipeMissingWeightText);
    }
    return _text('Linked food record');
  }
}
