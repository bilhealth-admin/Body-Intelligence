part of 'food_log_page.dart';

typedef _FoodLogPopularOptions = ({
  bool currentMealOnly,
  FoodLogPopularSort sort,
});

const _defaultPopularOptions = (
  currentMealOnly: false,
  sort: FoodLogPopularSort.frequent,
);

final _sortedPopularFoodsProvider = StreamProvider.autoDispose
    .family<
      List<Food>,
      ({String? mealType, FoodLogPopularSort sort, String localeTag})
    >((ref, options) {
      final repository = ref.watch(foodRepositoryProvider);
      return repository.watchPopularFoods(
        sort: options.sort,
        mealType: options.mealType,
        displayName: (food) => FoodPresentationLocalizer.foodName(
          name: food.name,
          arabicName: food.arabicName,
          localeTag: options.localeTag,
          isCustom: food.isCustom,
          source: food.source,
        ),
      );
    });

String _popularOptionsLabel(BuildContext context) =>
    nutritionEntryText(context, 'Sort & filter foods', 'فرز الأطعمة وتصفيتها');

String _popularSortLabel(BuildContext context, FoodLogPopularSort sort) =>
    switch (sort) {
      FoodLogPopularSort.frequent => nutritionEntryText(
        context,
        'Most frequent',
        'الأكثر تكرارًا',
      ),
      FoodLogPopularSort.recent => nutritionEntryText(
        context,
        'Most recent',
        'الأحدث تسجيلًا',
      ),
      FoodLogPopularSort.alphabetical => nutritionEntryText(
        context,
        'A to Z',
        'من أ إلى ي',
      ),
      FoodLogPopularSort.reverseAlphabetical => nutritionEntryText(
        context,
        'Z to A',
        'من ي إلى أ',
      ),
    };

extension _FoodLogPopularActions on _FoodLogPageState {
  Future<void> _choosePopularOptions() async {
    FocusScope.of(context).unfocus();
    final repository = ref.read(foodRepositoryProvider);
    final currentMeal = mealType;
    var draft = _popularOptions;
    final result = await showBilPearlBottomSheet<_FoodLogPopularOptions>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          key: const Key('food-log-popular-sheet'),
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 6),
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(bottom: 12),
                      child: Text(
                        _popularOptionsLabel(context),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    Text(
                      nutritionEntryText(
                        context,
                        'Filter by meal',
                        'التصفية حسب الوجبة',
                      ),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    _PopularOptionTile(
                      key: const Key('food-log-popular-all-meals'),
                      label: nutritionEntryText(
                        context,
                        'All meals',
                        'كل الوجبات',
                      ),
                      selected: !draft.currentMealOnly,
                      onTap: () => setSheetState(
                        () =>
                            draft = (currentMealOnly: false, sort: draft.sort),
                      ),
                    ),
                    _PopularOptionTile(
                      key: const Key('food-log-popular-current-meal'),
                      label: _mealTitle(context, currentMeal),
                      selected: draft.currentMealOnly,
                      onTap: () => setSheetState(
                        () => draft = (currentMealOnly: true, sort: draft.sort),
                      ),
                    ),
                    const Divider(),
                    Text(
                      nutritionEntryText(context, 'Sort order', 'ترتيب العرض'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    for (final sort in const [
                      FoodLogPopularSort.recent,
                      FoodLogPopularSort.frequent,
                      FoodLogPopularSort.alphabetical,
                      FoodLogPopularSort.reverseAlphabetical,
                    ])
                      _PopularOptionTile(
                        key: Key('food-log-popular-sort-${sort.name}'),
                        label: _popularSortLabel(context, sort),
                        selected: draft.sort == sort,
                        onTap: () => setSheetState(
                          () => draft = (
                            currentMealOnly: draft.currentMealOnly,
                            sort: sort,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 12),
                child: BilDialogDecisionActions(
                  secondaryAction: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: Text(_t(context, 'Cancel')),
                  ),
                  primaryAction: FilledButton(
                    key: const Key('food-log-popular-apply'),
                    onPressed: () => Navigator.pop(sheetContext, draft),
                    child: Text(nutritionEntryText(context, 'Apply', 'تطبيق')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted ||
        result == null ||
        result == _popularOptions ||
        !identical(repository, ref.read(foodRepositoryProvider))) {
      return;
    }
    _updateState(() {
      _popularOptions = result;
      _resetFoodRowVisit();
    });
  }

  Widget _buildPopularStatus(
    BuildContext context, {
    required bool unavailable,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Text(
      unavailable
          ? nutritionEntryText(
              context,
              'Popular foods are unavailable.',
              'الأطعمة الشائعة غير متاحة.',
            )
          : nutritionEntryText(
              context,
              'No popular foods match this filter. You can still search for a food.',
              'لا توجد أطعمة شائعة تطابق هذه التصفية. يمكنك البحث عن طعام.',
            ),
      textAlign: TextAlign.center,
    ),
  );
}

class _PopularOptionTile extends StatelessWidget {
  const _PopularOptionTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: ListTile(
      title: Text(label),
      selected: selected,
      trailing: selected ? const Icon(Icons.check_rounded) : null,
      onTap: onTap,
    ),
  );
}
