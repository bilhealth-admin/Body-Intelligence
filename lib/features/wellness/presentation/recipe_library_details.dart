part of 'recipe_library_page.dart';

class _RecipeDetails extends StatelessWidget {
  const _RecipeDetails({
    required this.detail,
    required this.imageResult,
    required this.canReview,
    required this.dailyGoal,
    required this.onReviewPortion,
    required this.favorite,
    required this.onFavorite,
  });
  final bool Function() canReview;
  final ({DateTime date, NutritionGoalTarget target})? dailyGoal;
  final ValueChanged<TrustedRecipeDraft> onReviewPortion;
  final bool favorite;
  final VoidCallback? onFavorite;

  final RecipeCatalogDetail detail;
  final Future<WellnessMediaCacheResult>? imageResult;

  @override
  Widget build(BuildContext context) {
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final resolved = detail.resolveLocalization(locale);
    final displayTitle = detail.summary.resolveTitle(locale);
    final localization = resolved.value;
    final ingredients = (localization['ingredients'] as List).cast<String>();
    final sourceIngredients = (detail.record['ingredients'] as List)
        .cast<Map<String, dynamic>>();
    final steps = (localization['steps'] as List).cast<String>();
    final contentLanguageMismatch = [...ingredients, ...steps].any(
      (value) =>
          _directionForText(value) != _directionForLocale(resolved.locale),
    );
    final draft = CatalogRecipeDraft.fromDetail(detail, locale);
    final cardFacts = RecipeCatalogCardFacts.fromDetail(detail);
    final nutrition = draft.nutrition;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      key: const Key('recipe-detail-page'),
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: ListView(
          key: const Key('recipe-detail-content'),
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 16 / 10,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(22),
                    ),
                    child: _RecipeArtwork(
                      recipe: detail.summary,
                      title: displayTitle.text,
                      imageResult: imageResult,
                      useOriginalDecodeSize: true,
                    ),
                  ),
                ),
                const PositionedDirectional(
                  top: 12,
                  start: 12,
                  child: _RecipeDetailBackButton(),
                ),
                PositionedDirectional(
                  top: 12,
                  end: 12,
                  child: SizedBox.square(
                    dimension: 48,
                    child: Center(
                      child: IconButton(
                        key: const Key('recipe-detail-favorite'),
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(44),
                          minimumSize: const Size.square(44),
                          padding: EdgeInsets.zero,
                          shape: const CircleBorder(),
                          backgroundColor: scheme.surfaceContainerHighest,
                          foregroundColor: scheme.onSurface,
                        ),
                        tooltip: favorite
                            ? wellnessCopy(
                                context,
                                'Remove saved recipe',
                                'إزالة الوصفة المحفوظة',
                              )
                            : wellnessCopy(
                                context,
                                'Save recipe',
                                'حفظ الوصفة',
                              ),
                        onPressed: onFavorite,
                        icon: Icon(
                          favorite
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      displayTitle.text,
                      key: const Key('recipe-detail-title'),
                      locale: BilLocalePolicy.localeFromTag(
                        displayTitle.locale,
                      ),
                      textDirection: _directionForLocale(displayTitle.locale),
                      style: bilPageHeadingStyle(context),
                    ),
                  ),
                  if (resolved.isFallback || contentLanguageMismatch) ...[
                    const SizedBox(height: 6),
                    Text(
                      wellnessCopy(
                        context,
                        contentLanguageMismatch
                            ? 'Some recipe details remain in their source language; each line is displayed in its correct reading direction.'
                            : 'Shown in the original language (${resolved.locale.toUpperCase()}); this recipe is not translated into your app language.',
                        contentLanguageMismatch
                            ? 'بعض تفاصيل الوصفة ما زالت بلغتها المصدرية؛ يُعرض كل سطر باتجاه القراءة الصحيح.'
                            : 'تُعرض باللغة الأصلية (${resolved.locale.toUpperCase()})؛ هذه الوصفة غير مترجمة إلى لغة التطبيق.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  _RecipeDetailFacts(
                    minutes: detail.summary.totalMinutes,
                    servings: cardFacts.servings,
                    nutrition: nutrition,
                  ),
                  if (nutrition != null)
                    _RecipeNutritionDetails(
                      nutrition: nutrition,
                      dailyGoal: dailyGoal,
                    ),
                  const SizedBox(height: 14),
                  Text(
                    wellnessCopy(context, 'Ingredients', 'المكوّنات'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  for (
                    var ingredientIndex = 0;
                    ingredientIndex < ingredients.length;
                    ingredientIndex++
                  )
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Directionality(
                        textDirection: _directionForText(
                          ingredients[ingredientIndex],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '• ${ingredients[ingredientIndex]}',
                              locale: BilLocalePolicy.localeFromTag(
                                _localeForText(
                                  ingredients[ingredientIndex],
                                  resolved.locale,
                                ),
                              ),
                            ),
                            if (ingredientIndex < sourceIngredients.length)
                              Text(
                                '${context.strings.number(sourceIngredients[ingredientIndex]['grams'] as num)} '
                                '${FoodPresentationLocalizer.servingUnit('g', locale)} · '
                                '${RecipeSourceCopy.state(sourceIngredients[ingredientIndex]['sourcePreparation'] as String? ?? 'as-sold', locale)}',
                                style: Theme.of(context).textTheme.bodySmall,
                                textDirection: _directionForLocale(locale),
                              ),
                          ],
                        ),
                      ),
                    ),
                  RecipeSourceDisclosure(ingredients: sourceIngredients),
                  const SizedBox(height: 18),
                  Text(
                    wellnessCopy(context, 'Method', 'الطريقة'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  for (var index = 0; index < steps.length; index++)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Directionality(
                        textDirection: _directionForText(steps[index]),
                        child: Text(
                          '${index + 1}. ${steps[index]}',
                          locale: BilLocalePolicy.localeFromTag(
                            _localeForText(steps[index], resolved.locale),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  Text(
                    wellnessCopy(
                      context,
                      draft.nutrition != null
                          ? 'Calculated values with complete ingredient record links'
                          : 'Nutrition values need review.',
                      draft.nutrition != null
                          ? 'قيم محسوبة مع اكتمال روابط سجلات المكوّنات'
                          : 'القيم الغذائية تحتاج إلى مراجعة.',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    wellnessCopy(
                      context,
                      'Review ingredients and serving size before logging. User confirmation is not professional nutrition verification.',
                      'راجع المكوّنات وحجم الحصة قبل التسجيل. تأكيد المستخدم ليس تحققًا غذائيًا مهنيًا.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    key: const Key('recipe-detail-review-ingredients'),
                    onPressed: () {
                      if (!context.mounted || !canReview()) return;
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              TrustedRecipeImportPage(initialDraft: draft),
                        ),
                      );
                    },
                    icon: const Icon(Icons.fact_check_outlined),
                    label: Text(
                      wellnessCopy(
                        context,
                        'Review and save recipe',
                        'راجع الوصفة واحفظها',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: nutrition == null
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: FilledButton.icon(
                key: const ValueKey('recipe-review-and-log-portion'),
                onPressed: () {
                  if (canReview()) onReviewPortion(draft);
                },
                icon: const Icon(Icons.restaurant_outlined),
                label: Text(
                  context.strings.text(
                    ReleaseActionRuntimeCopy.reviewAndLogPortion,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
    );
  }
}

class _RecipeDetailBackButton extends StatelessWidget {
  const _RecipeDetailBackButton();

  @override
  Widget build(BuildContext context) => const BilCrystalArrow(
    extent: BilCrystalArrow.backDiameter,
    child: BackButton(key: Key('recipe-detail-back')),
  );
}

class _RecipeDetailStatusPage extends StatelessWidget {
  const _RecipeDetailStatusPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: const _RecipeDetailBackButton()),
    body: Center(
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    ),
  );
}

class _RecipeNutritionDetails extends StatelessWidget {
  const _RecipeNutritionDetails({
    required this.nutrition,
    required this.dailyGoal,
  });

  final TrustedRecipeNutrition nutrition;
  final ({DateTime date, NutritionGoalTarget target})? dailyGoal;

  @override
  Widget build(BuildContext context) {
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final entries = [
      (wellnessCopy(context, 'Fiber', 'الألياف'), nutrition.fiberG, 'g'),
      (wellnessCopy(context, 'Sugar', 'السكر'), nutrition.sugarG, 'g'),
      (wellnessCopy(context, 'Sodium', 'الصوديوم'), nutrition.sodiumMg, 'mg'),
      (
        wellnessCopy(context, 'Potassium', 'البوتاسيوم'),
        nutrition.potassiumMg,
        'mg',
      ),
    ];
    final goal = dailyGoal?.target.isValid == true ? dailyGoal : null;
    if (goal == null && entries.every((entry) => entry.$2 == null)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final linkInk = Color.alphaBlend(
      scheme.onSurface.withValues(alpha: .22),
      scheme.primary,
    );
    return ExpansionTile(
      key: const Key('recipe-detail-expand-nutrition'),
      iconColor: linkInk,
      collapsedIconColor: linkInk,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      title: Text(
        wellnessCopy(context, 'Nutrition details', 'تفاصيل التغذية'),
        style: theme.textTheme.labelLarge?.copyWith(
          color: linkInk,
          fontWeight: FontWeight.w700,
        ),
      ),
      children: [
        if (goal != null)
          _RecipeDailyGoalPercentages(
            nutrition: nutrition,
            goal: goal.target,
            date: goal.date,
            locale: locale,
          ),
        for (final (label, amount, unit) in entries)
          if (amount != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(label),
              subtitle: Text(
                _recipePortionAmount(context, amount, unit, locale),
              ),
            ),
      ],
    );
  }
}

class _RecipeDailyGoalPercentages extends StatelessWidget {
  const _RecipeDailyGoalPercentages({
    required this.nutrition,
    required this.goal,
    required this.date,
    required this.locale,
  });

  final TrustedRecipeNutrition nutrition;
  final NutritionGoalTarget goal;
  final DateTime date;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = context.strings;
    final formatter = BilLocaleFormatter(locale);
    final entries = [
      (
        'energy',
        strings.get('calories'),
        nutrition.caloriesKcal,
        goal.calories,
      ),
      (
        'carbs',
        strings.text('Carbs'),
        nutrition.carbohydrateG,
        goal.carbsGrams,
      ),
      ('fat', strings.text('Fat'), nutrition.fatG, goal.fatGrams),
      (
        'protein',
        strings.get('protein'),
        nutrition.proteinG,
        goal.proteinGrams,
      ),
    ];
    return Column(
      key: const Key('recipe-daily-goal-percentages'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.text('Share of daily nutrition goals'),
          style: theme.textTheme.titleSmall,
        ),
        Text(
          formatter.shortDate(date),
          key: const Key('recipe-daily-goal-date'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        for (final (id, label, amount, target) in entries)
          if (amount.isFinite &&
              amount >= 0 &&
              target.isFinite &&
              target > 0 &&
              (amount / target).isFinite)
            Padding(
              key: ValueKey('recipe-daily-goal-$id'),
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(label)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          formatter.percent(amount / target),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: LinearProgressIndicator(
                      value: (amount / target).clamp(0.0, 1.0).toDouble(),
                      backgroundColor: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 12),
      ],
    );
  }
}
