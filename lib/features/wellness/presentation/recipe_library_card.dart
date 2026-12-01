part of 'recipe_library_page.dart';

class _RecipeCard extends StatelessWidget {
  const _RecipeCard({
    required this.recipe,
    required this.title,
    required this.titleLocale,
    required this.isFallback,
    required this.initialFacts,
    required this.facts,
    required this.imageResult,
    required this.favorite,
    required this.onFavorite,
    required this.onOpen,
    this.protectNutrition = false,
  });

  final RecipeCatalogSummary recipe;
  final String title;
  final String titleLocale;
  final bool isFallback;
  final RecipeCatalogCardFacts? initialFacts;
  final Future<RecipeCatalogCardFacts>? facts;
  final Future<WellnessMediaCacheResult>? imageResult;
  final bool favorite;
  final VoidCallback? onFavorite;
  final VoidCallback? onOpen;
  final bool protectNutrition;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleParts = _recipeCardTitleParts(recipe, title);
    final titleDirection = _directionForLocale(titleLocale);
    final locale = BilLocalePolicy.localeFromTag(titleLocale);
    final dishTitle = Text(
      titleParts.dish,
      locale: locale,
      textDirection: titleDirection,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        color: scheme.onSurface,
        height: 1.2,
      ),
    );
    final origin = titleParts.origin;
    return Semantics(
      container: true,
      child: BilPearlMaterialCard(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .65)),
        ),
        child: InkWell(
          onTap: onOpen,
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: _recipeCardImageExtent(constraints.maxWidth),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _RecipeArtwork(
                        recipe: recipe,
                        title: title,
                        imageResult: imageResult,
                      ),
                      if (isFallback)
                        PositionedDirectional(
                          start: 7,
                          bottom: 7,
                          child: _RecipeLocalePill(locale: titleLocale),
                        ),
                      if (!protectNutrition)
                        PositionedDirectional(
                          end: 5,
                          top: 5,
                          child: IconButton.filledTonal(
                            key: ValueKey('recipe-save-${recipe.id}'),
                            tooltip: wellnessCopy(
                              context,
                              favorite ? 'Remove saved recipe' : 'Save recipe',
                              favorite ? 'إزالة الوصفة المحفوظة' : 'حفظ الوصفة',
                            ),
                            onPressed: onFavorite,
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              backgroundColor: scheme.surface.withValues(
                                alpha: .94,
                              ),
                              foregroundColor: favorite
                                  ? scheme.primary
                                  : scheme.onSurface,
                            ),
                            icon: Icon(
                              favorite
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_outline_rounded,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Tooltip(
                        message: title,
                        excludeFromSemantics: origin != null,
                        child: origin == null
                            ? dishTitle
                            : Semantics(
                                label: title,
                                textDirection: titleDirection,
                                excludeSemantics: true,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: _recipeCardOriginGap,
                                  children: [
                                    dishTitle,
                                    Text(
                                      origin,
                                      locale: locale,
                                      textDirection: titleDirection,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            fontSize: _recipeCardOriginFontSize,
                                            height: _recipeCardOriginLineHeight,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      if (!protectNutrition) ...[
                        const SizedBox(height: 4),
                        _RecipeCardCalories(
                          initialFacts: initialFacts,
                          facts: facts,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecipeCardCalories extends StatelessWidget {
  const _RecipeCardCalories({required this.initialFacts, required this.facts});

  final RecipeCatalogCardFacts? initialFacts;
  final Future<RecipeCatalogCardFacts>? facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final unit = FoodPresentationLocalizer.servingUnit('kcal', locale);
    return FutureBuilder<RecipeCatalogCardFacts>(
      future: facts,
      initialData: initialFacts,
      builder: (context, snapshot) {
        final value = snapshot.data;
        if (value == null || value.nutritionNeedsReview) {
          return const SizedBox.shrink();
        }
        final calories = context.strings.number(value.kcalPerServing.round());
        final serving = context.strings.text('Per serving');
        return Text(
          '$calories $unit · $serving',
          key: const Key('recipe-card-calories-per-serving'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 12,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
      },
    );
  }
}

String _recipePortionNumber(BuildContext context, double amount) => context
    .strings
    .number(amount, decimalDigits: amount == amount.roundToDouble() ? 0 : 1);

String _recipePortionAmount(
  BuildContext context,
  double? amount,
  String unit,
  String locale,
) {
  if (amount == null) return '—';
  final suffix = FoodPresentationLocalizer.servingUnit(unit, locale);
  return '${_recipePortionNumber(context, amount)} $suffix';
}

class _RecipeDetailFacts extends StatelessWidget {
  const _RecipeDetailFacts({
    required this.minutes,
    required this.servings,
    required this.nutrition,
  });

  final int minutes;
  final int servings;
  final TrustedRecipeNutrition? nutrition;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final metadataStyle = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final kcal = FoodPresentationLocalizer.servingUnit('kcal', locale);
    final calories = nutrition?.caloriesKcal;
    final shares = macroEnergyShares(
      carbs: nutrition?.carbohydrateG,
      fat: nutrition?.fatG,
      protein: nutrition?.proteinG,
    );
    final macroColors = DailyMealMacroPalette.forBrightness(theme.brightness);
    final formatter = BilLocaleFormatter(locale);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          key: const Key('recipe-detail-servings-count'),
          TextSpan(
            children: [
              TextSpan(
                text:
                    '${_recipeServingsLabel(context)} ${context.strings.number(servings)}',
              ),
              const TextSpan(text: ' · '),
              TextSpan(text: _recipeMinutesLabel(context, minutes)),
            ],
          ),
          style: metadataStyle,
        ),
        const SizedBox(height: 16),
        Text(
          context.strings.text('Per serving'),
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (shares != null)
          Text(
            wellnessCopy(
              context,
              'Share of macro energy',
              'النسبة من طاقة المغذيات الكبرى',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 10),
        LayoutBuilder(
          key: const Key('recipe-detail-per-serving'),
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14);
            final inline = constraints.maxWidth >= 340 && scale <= 18;
            final singleColumn = constraints.maxWidth < 250 || scale > 22;
            final metrics = [
              for (final (index, id, label, amount, share) in [
                (
                  0,
                  'carbs',
                  context.strings.text('Carbs'),
                  nutrition?.carbohydrateG,
                  shares?.carbs,
                ),
                (
                  1,
                  'fat',
                  context.strings.text('Fat'),
                  nutrition?.fatG,
                  shares?.fat,
                ),
                (
                  2,
                  'protein',
                  context.strings.get('protein'),
                  nutrition?.proteinG,
                  shares?.protein,
                ),
              ])
                _RecipeServingMetric(
                  key: ValueKey('recipe-detail-serving-$id'),
                  label: label,
                  value: _recipePortionAmount(context, amount, 'g', locale),
                  color: macroColors[index],
                  share: share == null ? null : formatter.percent(share),
                  shareKey: ValueKey('recipe-detail-macro-energy-$id'),
                ),
            ];
            final Widget energy;
            if (constraints.maxWidth >= 104) {
              energy = _RecipeCalorieRing(
                key: const Key('recipe-detail-serving-calories'),
                amount: calories,
                unit: kcal,
                shares: shares,
                colors: macroColors,
                dimension: math.min(
                  constraints.maxWidth,
                  (76.0 * scale / 14).clamp(76.0, 160.0).toDouble(),
                ),
              );
            } else {
              energy = _RecipeServingMetric(
                key: const Key('recipe-detail-serving-calories'),
                label: context.strings.get('calories'),
                value: _recipePortionAmount(context, calories, 'kcal', locale),
              );
            }
            if (inline) {
              return Row(
                spacing: 8,
                children: [
                  energy,
                  for (final metric in metrics) Expanded(child: metric),
                ],
              );
            }
            const gap = 8.0;
            final width = singleColumn
                ? constraints.maxWidth
                : (constraints.maxWidth - gap * 2) / 3;
            return Column(
              spacing: gap,
              children: [
                energy,
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final metric in metrics)
                      SizedBox(width: width, child: metric),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RecipeCalorieRing extends StatelessWidget {
  const _RecipeCalorieRing({
    required this.amount,
    required this.unit,
    required this.shares,
    required this.colors,
    required this.dimension,
    super.key,
  });

  final double? amount;
  final String unit;
  final ({double carbs, double fat, double protein})? shares;
  final List<Color> colors;
  final double dimension;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final calories = amount;
    final number = calories == null
        ? '—'
        : _recipePortionNumber(context, calories);
    return Semantics(
      excludeSemantics: true,
      label: context.strings.get('calories'),
      value: calories == null
          ? context.strings.text('Unavailable')
          : '$number $unit',
      child: SizedBox.square(
        dimension: dimension,
        child: CustomPaint(
          painter: _RecipeEnergyRingPainter(
            shares: shares,
            colors: colors,
            track: scheme.outlineVariant,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    number,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (calories != null)
                  Text(
                    unit,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecipeEnergyRingPainter extends CustomPainter {
  const _RecipeEnergyRingPainter({
    required this.shares,
    required this.colors,
    required this.track,
  });

  final ({double carbs, double fat, double protein})? shares;
  final List<Color> colors;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0;
    final radius = (size.shortestSide - stroke) / 2;
    final bounds = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final split = shares;
    if (split == null) {
      canvas.drawOval(bounds, paint..color = track);
      return;
    }
    final fractions = [split.carbs, split.fat, split.protein];
    final hasMultipleSlices = fractions.where((value) => value > 0).length > 1;
    var start = -math.pi / 2;
    for (var index = 0; index < fractions.length; index++) {
      final sweep = fractions[index] * math.pi * 2;
      if (sweep == 0) continue;
      final gap = hasMultipleSlices ? math.min(sweep / 3, .045) : 0.0;
      canvas.drawArc(
        bounds,
        start + gap / 2,
        sweep - gap,
        false,
        paint..color = colors[index],
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _RecipeEnergyRingPainter oldDelegate) =>
      oldDelegate.shares != shares ||
      oldDelegate.colors != colors ||
      oldDelegate.track != track;
}

class _RecipeServingMetric extends StatelessWidget {
  const _RecipeServingMetric({
    required this.label,
    required this.value,
    this.color,
    this.share,
    this.shareKey,
    super.key,
  });

  final String label;
  final String value;
  final Color? color;
  final String? share;
  final Key? shareKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final share = this.share;
    final color = this.color;
    final ink = color == null
        ? scheme.onSurfaceVariant
        : Color.alphaBlend(scheme.onSurface.withValues(alpha: .35), color);
    return Semantics(
      excludeSemantics: true,
      label: label,
      value: share != null
          ? '$value · ${wellnessCopy(context, '{percent} of macro energy', '{percent} من طاقة المغذيات الكبرى').replaceFirst('{percent}', share)}'
          : (value == '—' ? context.strings.text('Unavailable') : value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
        child: Column(
          children: [
            if (share != null)
              Text(
                share,
                key: shareKey,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            Text(
              value,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 3),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (color != null) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 6),
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecipeArtwork extends StatelessWidget {
  const _RecipeArtwork({
    required this.recipe,
    required this.title,
    required this.imageResult,
    this.useOriginalDecodeSize = false,
  });

  final RecipeCatalogSummary recipe;
  final String title;
  final Future<WellnessMediaCacheResult>? imageResult;
  final bool useOriginalDecodeSize;

  @override
  Widget build(BuildContext context) {
    final asset = bundledRecipeImageAssets[recipe.id];
    if (asset != null) {
      return Image.asset(
        asset,
        key: ValueKey('recipe-image-${recipe.id}'),
        fit: BoxFit.cover,
        cacheWidth: useOriginalDecodeSize ? null : 720,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => _RecipeFallbackArtwork(recipe: recipe),
      );
    }
    final future = imageResult;
    if (future == null) return _RecipeFallbackArtwork(recipe: recipe);
    return FutureBuilder<WellnessMediaCacheResult>(
      future: future,
      builder: (context, snapshot) {
        final result = snapshot.data;
        final file = result?.isReady == true ? result?.file : null;
        if (file == null) return _RecipeFallbackArtwork(recipe: recipe);
        return Image.file(
          file,
          key: ValueKey('recipe-remote-image-${recipe.id}'),
          fit: BoxFit.cover,
          cacheWidth: useOriginalDecodeSize ? null : 720,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => _RecipeFallbackArtwork(recipe: recipe),
        );
      },
    );
  }
}

class _RecipeLocalePill extends StatelessWidget {
  const _RecipeLocalePill({required this.locale});

  final String locale;

  @override
  Widget build(BuildContext context) {
    final label = wellnessCopy(
      context,
      'Original · {language}',
      'الأصلية · {language}',
    ).replaceAll('{language}', locale.toUpperCase());
    return Semantics(
      excludeSemantics: true,
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.scrim.withValues(alpha: .62),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(
            locale.toUpperCase(),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 10,
              letterSpacing: .4,
            ),
          ),
        ),
      ),
    );
  }
}
