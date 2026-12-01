import '../../shared/widgets/bil_page_heading.dart';
import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'presentation/food_translation_attribution.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../shared/widgets/bil_pinned_header_body.dart';
import '../../app/theme/bil_pearl_finish.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../data/database/app_database.dart';
import '../../data/database/food_basis_evidence.dart';
import '../../data/database/nutrient_evidence.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/localization/runtime_copy.dart';
import '../../app/localization/bil_locale_policy.dart';
import '../../app/services/runtime_permission_policy.dart';
import '../../app/theme/bil_flagship_tokens.dart';
import '../../app/theme/bil_semantic_icons.dart';
import '../foods/providers/food_provider.dart';
import '../community/presentation/product_review_submission_dialog.dart';
import '../commerce/presentation/premium_barcode_access.dart';
import '../daily_log/presentation/food_camera_permission.dart';
import '../commerce/presentation/premium_nutrition_glass.dart';
import '../commerce/presentation/premium_label_badge.dart';
import '../commerce/domain/commerce_plan.dart';
import '../commerce/domain/subscription_state.dart';
import '../commerce/providers/commerce_providers.dart';
import 'services/food_runtime_search_authority.dart';
import 'services/nutrition_picker_search_models.dart';
import 'services/food_search_assistance.dart';
import 'services/food_presentation_localizer.dart';
import 'domain/unified_food.dart';
import 'domain/barcode_identity.dart';
import 'domain/product_identity.dart';
import '../intelligence_center/domain/food_v2/coach_food_v2.dart';
import 'presentation/food_barcode_scanner_page.dart';
import 'presentation/product_identity_copy.dart';
import 'presentation/barcode_runtime_copy.dart';
import 'presentation/nutrition_copy.dart';
import 'presentation/custom_food_dialog.dart';
import 'presentation/meal_image_guide_page.dart';
import '../../shared/widgets/actionable_empty_state.dart';
import '../../shared/widgets/actionable_error_state.dart';
import '../../shared/widgets/bil_modal_bottom_sheet.dart';
import '../../shared/widgets/bil_pearl_alert_dialog.dart';

export 'presentation/custom_food_dialog.dart'
    show customFoodAuthoredValue, customFoodText;

part 'presentation/food_catalog_overview.dart';
part 'presentation/food_catalog_tile.dart';
part 'presentation/food_nutrient_values.dart';
part 'presentation/food_nutrient_locale_copy.dart';
part 'presentation/food_search_locale_copy.dart';
part 'presentation/food_page_actions.dart';

enum _CatalogView { all, favorites, recent }

enum _FoodAddMethod { scanBarcode, manualBarcode, mealPhoto, customFood }

enum _UnverifiedBarcodeAction {
  dismiss,
  createFood,
  submitReview,
  scanProductLabel,
}

enum _RuntimeSearchUiState {
  idle,
  searching,
  catalogAndLocal,
  localOnly,
  localFallback,
  remoteUnavailable,
}

class FoodPage extends ConsumerStatefulWidget {
  const FoodPage({
    super.key,
    this.embedded = false,
    this.userOwnedOnly = false,
  });

  final bool embedded;
  final bool userOwnedOnly;

  @override
  ConsumerState<FoodPage> createState() => _FoodPageState();
}

class _FoodPageState extends ConsumerState<FoodPage> {
  Widget _accessibleCatalogHeader(Widget child) {
    final metrics = MediaQuery.of(context);
    if (metrics.textScaler.scale(1) <= 1.3 &&
        metrics.viewInsets.bottom == 0 &&
        metrics.size.height >= 700) {
      return child;
    }
    return Flexible(
      flex: 2,
      fit: FlexFit.loose,
      child: SingleChildScrollView(child: child),
    );
  }

  final search = TextEditingController();
  // Hero, keyboard-safe header, and compact taskbar can reparent this field.
  // Keep the editing state and focus owned by this catalog visit.
  final _searchFieldAnchor = GlobalKey(debugLabel: 'food-catalog-search');
  List<NutritionPickerSearchRow>? results;
  StreamSubscription<NutritionPreviewSearchResult>? _progressiveSearch;
  int searchGeneration = 0;
  bool runtimeSearchPending = false;
  _CatalogView catalogView = _CatalogView.all;
  _RuntimeSearchUiState runtimeSearchState = _RuntimeSearchUiState.idle;
  static const FoodSearchAssistance _assistance = FoodSearchAssistance();
  String? correction;

  /// Keeps state mutations owned by the [State] subclass when presentation
  /// actions are split into a part-file extension.
  void _mutateFoodPage(VoidCallback mutation) {
    if (mounted) setState(mutation);
  }

  @override
  void initState() {
    super.initState();
    if (!widget.userOwnedOnly) {
      unawaited(
        ref.read(activeMobileCatalogResolverProvider).prepareBundledCore(),
      );
    }
  }

  @override
  void dispose() {
    _progressiveSearch?.cancel();
    // Let the current detach frame finish before disposing the controller.
    // A wall-clock delay leaked a pending timer into widget tests and kept the
    // controller alive needlessly after the route had settled.
    final retiredSearch = search;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => retiredSearch.dispose(),
    );
    super.dispose();
  }

  Future<void> _runSearch(String value) async {
    final generation = ++searchGeneration;
    final trimmed = value.trim();

    if (mounted) {
      setState(() {
        runtimeSearchPending = trimmed.isNotEmpty;
        runtimeSearchState = trimmed.isEmpty
            ? _RuntimeSearchUiState.idle
            : _RuntimeSearchUiState.searching;
      });
    }

    final repository = ref.read(foodRepositoryProvider);
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final retained = authority.retainPickerMatches(
      results ?? const <NutritionPickerSearchRow>[],
      trimmed,
    );
    NutritionPreviewSearchResult? lastResult;
    bool current() =>
        mounted &&
        generation == searchGeneration &&
        identical(repository, ref.read(foodRepositoryProvider)) &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider));
    void accept(NutritionPreviewSearchResult outcome) {
      if (!current()) return;
      setState(() {
        lastResult = outcome;
        final incoming = outcome.rows;
        if (widget.userOwnedOnly) {
          results = incoming;
        } else if (incoming.isNotEmpty) {
          results = mergeRetainedNutritionPreviewRows(
            incoming,
            retained,
            limit: 50,
          );
        }
        if (widget.userOwnedOnly) runtimeSearchPending = false;
        correction = (results?.isEmpty ?? true)
            ? _assistance.explicitCorrectionFor(trimmed)
            : null;
        runtimeSearchState = outcome.trustedNetworkUnavailable
            ? _RuntimeSearchUiState.remoteUnavailable
            : switch (outcome.source) {
                FoodRuntimeSearchSource.catalogAndLocal =>
                  _RuntimeSearchUiState.catalogAndLocal,
                FoodRuntimeSearchSource.localOnly =>
                  trimmed.isEmpty
                      ? _RuntimeSearchUiState.idle
                      : _RuntimeSearchUiState.localOnly,
                FoodRuntimeSearchSource.localFallback =>
                  _RuntimeSearchUiState.localFallback,
              };
      });
    }

    final previousSearch = _progressiveSearch;
    _progressiveSearch = null;
    if (previousSearch != null) unawaited(previousSearch.cancel());
    if (!current()) return;
    if (widget.userOwnedOnly) {
      try {
        accept(
          NutritionPreviewSearchResult(
            rows: _savedRows(await repository.searchCustomFoods(value)),
            source: FoodRuntimeSearchSource.localOnly,
          ),
        );
      } on Object {
        if (current()) {
          setState(() {
            runtimeSearchPending = false;
            runtimeSearchState = _RuntimeSearchUiState.localFallback;
          });
        }
      }
    } else {
      _progressiveSearch = authority
          .searchWithPreviewsProgressively(value, limit: 50)
          .listen(
            accept,
            onError: (Object _) {
              if (current()) {
                setState(() {
                  runtimeSearchPending = false;
                  runtimeSearchState = _RuntimeSearchUiState.localFallback;
                });
              }
            },
            onDone: () {
              if (!current()) return;
              setState(() {
                runtimeSearchPending = false;
                if (lastResult case final outcome? when !outcome.degraded) {
                  final resolved = outcome.rows;
                  results = resolved;
                  correction = resolved.isEmpty
                      ? _assistance.explicitCorrectionFor(trimmed)
                      : null;
                }
              });
            },
          );
    }
  }

  void _scheduleSearch(String value) {
    final trimmed = value.trim();
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    setState(() {
      runtimeSearchPending = trimmed.isNotEmpty;
      runtimeSearchState = trimmed.isEmpty
          ? _RuntimeSearchUiState.idle
          : _RuntimeSearchUiState.searching;
      results = trimmed.isEmpty
          ? null
          : authority.retainPickerMatches(
              results ?? const <NutritionPickerSearchRow>[],
              trimmed,
            );
      correction = null;
    });
    if (trimmed.isEmpty) {
      _retireCatalogSearch();
      return;
    }
    unawaited(_runSearch(value));
  }

  void _retireCatalogSearch() {
    searchGeneration++;
    final previousSearch = _progressiveSearch;
    _progressiveSearch = null;
    if (previousSearch != null) unawaited(previousSearch.cancel());
  }

  List<NutritionPickerSearchRow> _savedRows(Iterable<Food> foods) =>
      _foodsInScope(
        foods,
      ).map(SavedNutritionPickerRow.new).toList(growable: false);

  List<Food> _foodsInScope(Iterable<Food> foods) => widget.userOwnedOnly
      ? foods.where((food) => food.isCustom).toList(growable: false)
      : foods.toList(growable: false);

  @override
  Widget build(BuildContext context) {
    ref.listen(foodRuntimeSearchAuthorityProvider, (previous, next) {
      _retireCatalogSearch();
      results = null;
      if (mounted) unawaited(_runSearch(search.text));
    });
    final t = context.strings.text;
    final allFoods = ref.watch(foodsProvider);
    final favorites = ref.watch(favoriteFoodsProvider);
    final recent = ref.watch(recentFoodsProvider);
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: Text(nutritionText(context, 'Food', 'الغذاء'))),
      floatingActionButton: widget.embedded
          ? null
          : FloatingActionButton.extended(
              onPressed: _showAddFoodActions,
              elevation: 0,
              highlightElevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              icon: const Icon(Icons.add),
              label: Text(context.strings.text('Add food')),
            ),
      body: BilPearlBackdrop(
        child: Column(
          children: [
            _accessibleCatalogHeader(
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.embedded ? 16 : 20,
                  widget.embedded ? 10 : 12,
                  widget.embedded ? 16 : 20,
                  8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!widget.embedded && search.text.trim().isEmpty) ...[
                      _NutritionHero(
                        languageCode: Localizations.localeOf(
                          context,
                        ).languageCode,
                      ),
                      const SizedBox(height: 14),
                      _NutritionQuickActions(
                        languageCode: Localizations.localeOf(
                          context,
                        ).languageCode,
                        onScan: _cameraBarcodeLookup,
                        onManualBarcode: _barcodeLookup,
                        onCustomFood: _createFood,
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () => context.push('/wellness-library'),
                        icon: const Icon(Icons.explore_outlined),
                        label: Text(
                          nutritionText(
                            context,
                            'Explore sleep, movement, and daily rhythm',
                            'استكشف النوم والحركة والإيقاع اليومي',
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (widget.embedded && widget.userOwnedOnly) ...[
                      Text(
                        nutritionText(
                          context,
                          'My foods stores individual foods with their label values. Meals combine foods; recipes calculate ingredients per serving.',
                          'أطعمتي تحفظ الطعام المفرد بقيم ملصقه. الوجبة تجمع أطعمة، والوصفة تحسب مكوّناتها لكل حصة.',
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const Key('my-foods-create-custom'),
                        onPressed: _createFood,
                        icon: const Icon(Icons.add),
                        label: Text(
                          nutritionText(
                            context,
                            'Create custom food',
                            'إنشاء طعام مخصص',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    _NutritionTaskBar(
                      searchField: KeyedSubtree(
                        key: _searchFieldAnchor,
                        child: SearchBar(
                          key: const Key('food-primary-search'),
                          controller: search,
                          hintText: nutritionText(
                            context,
                            'Search foods',
                            'البحث عن الأطعمة',
                          ),
                          leading: const Icon(Icons.search),
                          elevation: const WidgetStatePropertyAll(0),
                          backgroundColor: WidgetStatePropertyAll(
                            Theme.of(context).colorScheme.surface,
                          ),
                          side: WidgetStatePropertyAll(
                            BorderSide(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                          ),
                          shape: WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          trailing: search.text.trim().isEmpty
                              ? const <Widget>[]
                              : <Widget>[
                                  IconButton(
                                    key: const Key('food-search-clear'),
                                    tooltip: t('Clear'),
                                    onPressed: () {
                                      search.clear();
                                      _scheduleSearch('');
                                    },
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ],
                          onChanged: _scheduleSearch,
                        ),
                      ),
                      onAddFood: _showAddFoodActions,
                    ),
                    if (runtimeSearchState != _RuntimeSearchUiState.idle) ...[
                      const SizedBox(height: 8),
                      _RuntimeSearchStatus(
                        state: runtimeSearchPending
                            ? _RuntimeSearchUiState.searching
                            : runtimeSearchState,
                        languageCode: Localizations.localeOf(
                          context,
                        ).languageCode,
                      ),
                    ],
                    if (correction != null) ...[
                      const SizedBox(height: 8),
                      ActionChip(
                        avatar: const Icon(Icons.auto_fix_high, size: 18),
                        label: Text(
                          '${nutritionText(context, 'Did you mean:', 'هل تقصد:')} $correction?',
                        ),
                        onPressed: () {
                          search.text = correction!;
                          _runSearch(correction!);
                        },
                      ),
                    ],
                    if (search.text.trim().isEmpty) ...[
                      const SizedBox(height: 12),
                      SegmentedButton<_CatalogView>(
                        key: const Key('food-browse-filters'),
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: _CatalogView.all,
                            label: Text(nutritionText(context, 'All', 'الكل')),
                          ),
                          ButtonSegment(
                            value: _CatalogView.favorites,
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                nutritionText(context, 'Favorites', 'المفضلة'),
                                maxLines: 1,
                              ),
                            ),
                            icon: const Icon(Icons.favorite_outline),
                          ),
                          ButtonSegment(
                            value: _CatalogView.recent,
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                nutritionText(context, 'Recent', 'الأخيرة'),
                                maxLines: 1,
                              ),
                            ),
                            icon: const Icon(Icons.history),
                          ),
                        ],
                        selected: {catalogView},
                        onSelectionChanged: (selection) =>
                            setState(() => catalogView = selection.first),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              child: Builder(
                builder: (context) {
                  List<Food> available(AsyncValue<List<Food>> value) =>
                      value.isLoading
                      ? const <Food>[]
                      : value.asData?.value ?? const <Food>[];
                  final seen = <int>{};
                  final landing =
                      _foodsInScope([
                            ...available(favorites).take(5),
                            ...available(recent).take(5),
                            ...available(allFoods),
                          ])
                          .where(
                            (food) =>
                                food.deletedAt == null && seen.add(food.id),
                          )
                          .toList(growable: false);
                  final selectedAsync = switch (catalogView) {
                    _CatalogView.all => allFoods,
                    _CatalogView.favorites => favorites,
                    _CatalogView.recent => recent,
                  };
                  if (search.text.trim().isEmpty &&
                      (catalogView != _CatalogView.all || landing.isEmpty) &&
                      selectedAsync.isLoading) {
                    return const Center(child: BilFeatureWelcomeStatus());
                  }
                  if (search.text.trim().isEmpty &&
                      (catalogView != _CatalogView.all || landing.isEmpty) &&
                      selectedAsync.hasError) {
                    return ActionableErrorState(
                      title: nutritionText(
                        context,
                        'This local food list could not be loaded.',
                        'تعذر تحميل هذه القائمة المحلية.',
                      ),
                      onRetry: () {
                        ref.invalidate(foodsProvider);
                        ref.invalidate(favoriteFoodsProvider);
                        ref.invalidate(recentFoodsProvider);
                      },
                    );
                  }
                  final selectedRows = _foodsInScope(switch (catalogView) {
                    _CatalogView.all => landing,
                    _CatalogView.favorites => available(favorites),
                    _CatalogView.recent => available(recent),
                  });
                  final activeQuery = search.text.trim();
                  final resultLocale =
                      FoodPresentationLocalizer.resultLocaleForQuery(
                        query: activeQuery,
                        interfaceLocaleTag: Localizations.localeOf(
                          context,
                        ).toLanguageTag(),
                      );
                  final visible = activeQuery.isNotEmpty
                      ? (results ?? const <NutritionPickerSearchRow>[])
                            .where(
                              (food) =>
                                  FoodPresentationLocalizer.hasSafeSearchDisplayName(
                                    name: food.name,
                                    arabicName: food.arabicName,
                                    localeTag: resultLocale,
                                    isCustom: food.isCustom,
                                    source: food.sourceLabel,
                                  ),
                            )
                            .toList(growable: false)
                      : _savedRows(selectedRows);
                  if (activeQuery.isNotEmpty &&
                      runtimeSearchPending &&
                      visible.isEmpty) {
                    return const Center(
                      key: Key('food-search-results-loading'),
                      child: BilFeatureWelcomeStatus(),
                    );
                  }
                  if (visible.isEmpty) {
                    final isBrowsing = activeQuery.isEmpty;
                    final favoritesEmpty =
                        isBrowsing && catalogView == _CatalogView.favorites;
                    final recentEmpty =
                        isBrowsing && catalogView == _CatalogView.recent;
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: widget.embedded ? 0 : 96,
                      ),
                      child: ActionableEmptyState(
                        key: const Key('food-search-empty-state'),
                        compact: widget.embedded,
                        icon: favoritesEmpty
                            ? Icons.favorite_outline
                            : recentEmpty
                            ? Icons.history
                            : Icons.search_off,
                        title: favoritesEmpty || recentEmpty
                            ? t(
                                favoritesEmpty
                                    ? 'Your favorites will stay one tap away'
                                    : 'Recent foods appear after your first log',
                              )
                            : _foodSearchText(
                                context,
                                'No local food matches this search',
                              ),
                        body: favoritesEmpty || recentEmpty
                            ? t(
                                favoritesEmpty
                                    ? 'Favorite any food you trust to make future logging faster.'
                                    : 'BIL ranks foods you actually use without uploading your history.',
                              )
                            : _foodSearchText(
                                context,
                                'BIL will not invent a match. Create a custom food from verified label evidence.',
                              ),
                        actionLabel: t(
                          widget.embedded
                              ? 'Custom food'
                              : favoritesEmpty || recentEmpty
                              ? 'Browse all foods'
                              : 'Custom food',
                        ),
                        onAction: widget.embedded
                            ? _createFood
                            : favoritesEmpty || recentEmpty
                            ? () =>
                                  setState(() => catalogView = _CatalogView.all)
                            : _createFood,
                      ),
                    );
                  }
                  final generation = searchGeneration;
                  final authority = ref.read(
                    foodRuntimeSearchAuthorityProvider,
                  );
                  bool current() =>
                      mounted &&
                      generation == searchGeneration &&
                      identical(
                        authority,
                        ref.read(foodRuntimeSearchAuthorityProvider),
                      );
                  return ListView.builder(
                    padding: const EdgeInsets.only(bottom: 96),
                    itemCount: visible.length,
                    itemBuilder: (_, index) => _FoodTile(
                      key: ValueKey(visible[index].id),
                      row: visible[index],
                      isCurrent: current,
                      displayLocaleTag: activeQuery.isEmpty
                          ? null
                          : resultLocale,
                      onChanged: () => _runSearch(search.text),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManualBarcodeDialog extends StatefulWidget {
  const _ManualBarcodeDialog({
    required this.t,
    required this.onCancel,
    required this.onSubmit,
  });

  final String Function(String) t;
  final VoidCallback onCancel;
  final ValueChanged<String> onSubmit;

  @override
  State<_ManualBarcodeDialog> createState() => _ManualBarcodeDialogState();
}

class _ManualBarcodeDialogState extends State<_ManualBarcodeDialog> {
  String _value = '';
  String? _validationMessage;
  bool _submitting = false;

  @override
  Widget build(BuildContext context) => BilPearlMaterialAlertDialog(
    scrollable: true,
    title: Text(widget.t('Manual barcode lookup')),
    content: TextField(
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 14,
      decoration: InputDecoration(
        labelText: widget.t('Barcode digits'),
        errorText: _validationMessage,
        helperText: widget.t(
          'Enter an 8, 12, 13, or 14 digit GTIN. You can also use the camera scanner from the quick actions above.',
        ),
      ),
      onChanged: (value) {
        _value = value;
        if (_validationMessage != null) {
          setState(() => _validationMessage = null);
        }
      },
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(onPressed: widget.onCancel, child: Text(widget.t('Cancel'))),
      FilledButton(
        onPressed: _submitting ? null : _submit,
        child: Text(widget.t('Search')),
      ),
    ],
  );

  Future<void> _submit() async {
    final value = _value.trim();
    if (value.isEmpty) {
      setState(() => _validationMessage = widget.t('Enter a barcode first'));
      return;
    }
    setState(() => _submitting = true);
    FocusManager.instance.primaryFocus?.unfocus();
    // Keep the dialog alive while Android detaches the numeric IME from
    // TextField's internal controller. Closing both in the same frame races
    // Flutter's transition listeners and can trigger `_dependents.isEmpty`.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    widget.onSubmit(value);
  }
}
