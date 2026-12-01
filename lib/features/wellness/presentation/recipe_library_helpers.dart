part of 'recipe_library_page.dart';

const _recipeCardGap = 12.0;
const _recipeCardOriginFontSize = 12.0;
const _recipeCardOriginLineHeight = 1.2;
const _recipeCardOriginGap = 3.0;

({String dish, String? origin}) _recipeCardTitleParts(
  RecipeCatalogSummary recipe,
  String title,
) {
  // The authored generated titles use the same separator in every localized
  // title. Put the dish first so the repeated origin cannot hide the variant.
  const separator = ' — ';
  final split = title.indexOf(separator);
  if (!recipe.id.startsWith('bil-') ||
      split <= 0 ||
      split >= title.length - separator.length) {
    return (dish: title, origin: null);
  }
  return (
    dish: title.substring(split + separator.length),
    origin: title.substring(0, split),
  );
}

double _recipeCardImageExtent(double width) => (width * .64).clamp(86.0, 142.0);

double _recipeCardExtent(
  BuildContext context,
  double width, {
  required bool locked,
  required bool hasOrigin,
}) {
  final scale = MediaQuery.textScalerOf(context);
  final titleHeight = scale.scale(14) * 2.5;
  final originHeight = hasOrigin
      ? scale.scale(_recipeCardOriginFontSize) * _recipeCardOriginLineHeight +
            _recipeCardOriginGap
      : 0;
  final caloriesHeight = locked ? 0 : scale.scale(12) * 2.5 + 4;
  return _recipeCardImageExtent(width) +
      20 +
      titleHeight +
      originHeight +
      caloriesHeight +
      (locked ? 48 : 0);
}

double _recipePreviewWidth(double area) =>
    math.min((area - _recipeCardGap) / 2, 224.0);

int _recipeColumnCount(BuildContext context, double extent) {
  if (extent < 280 ||
      (extent < 320 && MediaQuery.textScalerOf(context).scale(14) > 23.8)) {
    return 1;
  }
  return ((extent + _recipeCardGap) / 232).floor().clamp(2, 6);
}

String _recipeCategoryLabel(BuildContext context, String category) {
  return switch (category) {
    'regional' => wellnessCopy(context, 'Regional', 'إقليمية'),
    'quick' => wellnessCopy(context, 'Quick', 'سريعة'),
    'plant' => wellnessCopy(context, 'Plant-forward', 'نباتية'),
    'saved' => wellnessCopy(context, 'Saved', 'محفوظة'),
    _ => wellnessCopy(context, 'All', 'الكل'),
  };
}

String _recipeCountLabel(BuildContext context, int visible, int total) {
  return context.strings
      .text('{visible} of {total} recipes')
      .replaceFirst('{visible}', context.strings.number(visible))
      .replaceFirst('{total}', context.strings.number(total));
}

String _recipeMinutesLabel(BuildContext context, int minutes) {
  return context.strings
      .text('{count} min')
      .replaceFirst('{count}', context.strings.number(minutes));
}

String _recipeServingsLabel(BuildContext context) {
  return switch (Localizations.localeOf(context).languageCode) {
    'ar' => 'الحصص',
    'fr' => 'Portions',
    'es' => 'Porciones',
    'tr' => 'Porsiyon',
    'en' => 'Servings',
    _ => context.strings.text('Servings'),
  };
}

class _RecipeDiscoveryHeader extends StatelessWidget {
  const _RecipeDiscoveryHeader({
    required this.searchController,
    required this.category,
    required this.cuisine,
    required this.visibleCount,
    required this.totalCount,
    required this.showPremiumMarker,
    required this.premiumSemanticLabel,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onChooseCuisine,
    required this.onCategorySelected,
    required this.onUpgrade,
  });

  final TextEditingController searchController;
  final String category;
  final String cuisine;
  final int visibleCount;
  final int totalCount;
  final bool showPremiumMarker;
  final String premiumSemanticLabel;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onChooseCuisine;
  final ValueChanged<String> onCategorySelected;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heading = cuisine != 'all'
        ? recipeCuisineLabel(context, cuisine)
        : category == 'all'
        ? recipeCuisineLabel(context, 'all')
        : category == 'saved'
        ? wellnessCopy(context, 'Saved recipes', 'الوصفات المحفوظة')
        : _recipeCategoryLabel(context, category);
    const categories = ['all', 'regional', 'quick', 'plant', 'saved'];
    final isFiltered =
        cuisine != 'all' ||
        category != 'all' ||
        searchController.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('recipe-search-field'),
          controller: searchController,
          onChanged: onSearchChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: scheme.surfaceContainerHighest.withValues(alpha: .42),
            prefixIcon: Icon(Icons.search_rounded, color: scheme.onSurface),
            suffixIcon: searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: context.strings.text('Clear'),
                    onPressed: onClearSearch,
                    icon: const Icon(Icons.close_rounded),
                  ),
            hintText: wellnessCopy(
              context,
              'Search recipes or tags',
              'ابحث عن وصفة أو وسم',
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: .68),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: scheme.primary, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              key: const Key('recipe-cuisine-selector'),
              avatar: const Icon(Icons.public_rounded, size: 17),
              label: Text(recipeCuisineLabel(context, cuisine)),
              onPressed: onChooseCuisine,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              side: BorderSide(
                color: cuisine == 'all'
                    ? scheme.outlineVariant
                    : scheme.primary.withValues(alpha: .48),
              ),
              backgroundColor: cuisine == 'all'
                  ? scheme.surfaceContainerLow
                  : scheme.primaryContainer.withValues(alpha: .62),
            ),
            for (final value in categories)
              ChoiceChip(
                key: ValueKey('recipe-category-$value'),
                label: Text(_recipeCategoryLabel(context, value)),
                selected: category == value,
                showCheckmark: value != 'all',
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => onCategorySelected(value),
              ),
          ],
        ),
        if (isFiltered || showPremiumMarker) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: isFiltered
                    ? Text(
                        _recipeCountLabel(context, visibleCount, totalCount),
                        key: const Key('recipe-cuisine-heading'),
                        semanticsLabel:
                            '$heading. ${_recipeCountLabel(context, visibleCount, totalCount)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              if (showPremiumMarker)
                PremiumLabelBadge(
                  key: const Key('recipe-premium-page-label'),
                  semanticLabel: premiumSemanticLabel,
                  onTap: onUpgrade,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _RecipeEmptyState extends StatelessWidget {
  const _RecipeEmptyState({required this.onReset});

  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.secondaryContainer,
              ),
              child: Icon(
                Icons.search_off_rounded,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              wellnessCopy(
                context,
                'No matching recipes.',
                'لا توجد وصفات مطابقة.',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onReset,
              child: Text(wellnessCopy(context, 'All', 'الكل')),
            ),
          ],
        ),
      ),
    );
  }
}

TextDirection _directionForLocale(String locale) {
  final language = locale.split(RegExp('[-_]')).first.toLowerCase();
  return const {'ar', 'fa', 'ur'}.contains(language)
      ? TextDirection.rtl
      : TextDirection.ltr;
}

TextDirection _directionForText(String value) =>
    RegExp(r'[\u0600-\u06ff]').hasMatch(value)
    ? TextDirection.rtl
    : TextDirection.ltr;

String _localeForText(String value, String declaredLocale) {
  final declaredDirection = _directionForLocale(declaredLocale);
  return _directionForText(value) == declaredDirection ? declaredLocale : 'en';
}

class _CatalogUnavailable extends StatelessWidget {
  const _CatalogUnavailable({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 42),
            const SizedBox(height: 12),
            Text(
              wellnessCopy(
                context,
                'The recipe catalog is unavailable.',
                'دليل الوصفات غير متاح.',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(wellnessCopy(context, 'Retry', 'إعادة المحاولة')),
            ),
          ],
        ),
      ),
    );
  }
}

extension _RecipePremiumOffer on _RecipeLibraryPageState {
  /// Only a server-verified Free result may start a purchase journey.
  Future<void> _openRecipePremiumOffer(String tier) async {
    final rights = ref.read(verifiedSubscriptionAccessProvider);
    final subscription = rights.asData?.value;
    if (rights.isLoading ||
        rights.hasError ||
        subscription?.authority != EntitlementAuthority.verifiedServer) {
      if (!rights.isLoading) {
        ref.invalidate(verifiedSubscriptionStateProvider);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.strings.text(
              rights.isLoading
                  ? 'Checking subscription'
                  : 'Subscription check unavailable',
            ),
          ),
        ),
      );
      return;
    }
    if (subscription?.plan != CommercePlan.free) return;
    await showVerifiedFreeFeatureUpgradePreview(
      context,
      ref,
      feature: PremiumGateFeature.recipeLibrary,
      tier: tier,
      onVerifiedConfirm: () async {
        // A token top-up does not unlock the recipe library.
        await context.push<void>('/plans?focus=subscription');
      },
    );
  }
}
