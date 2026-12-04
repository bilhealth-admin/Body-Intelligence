import '../../../shared/widgets/bil_page_heading.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_formatter.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/runtime_copy_release_actions.dart';
import '../../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../commerce/domain/commerce_plan.dart';
import '../../commerce/domain/subscription_state.dart';
import '../../commerce/presentation/premium_collection_item_gate.dart';
import '../../commerce/presentation/premium_label_badge.dart';
import '../../commerce/presentation/premium_route_glass_gate.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../daily_log/providers/daily_log_provider.dart';
import '../../daily_log/providers/diary_day_policy_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../../nutrition/domain/dietary_preferences.dart';
import '../../nutrition/domain/macro_energy_shares.dart';
import '../../nutrition/presentation/nutrition_macro_palette.dart';
import '../../nutrition/presentation/diary_proposal_day.dart';
import '../../nutrition/presentation/nutrition_entry_fields.dart';
import '../../nutrition/presentation/recipe_diary_confirmation_page.dart';
import '../../nutrition/services/food_presentation_localizer.dart';
import '../../recipe_import/domain/trusted_recipe.dart';
import '../../recipe_import/services/catalog_recipe_draft.dart';
import '../../recipe_import/presentation/trusted_recipe_import_page.dart';
import '../repositories/recipe_favorites_repository.dart';
import '../repositories/recipe_release_repository.dart';
import '../services/recipe_image_delivery_client.dart';
import '../services/recipe_search_suggestions.dart';
import '../services/wellness_media_cache.dart';
import 'recipe_artwork_registry.dart';
import 'recipe_cuisine.dart';
import 'recipe_source_disclosure.dart';
import '../domain/recipe_source_copy.dart';
import 'wellness_copy.dart';
import '../../visual_2026/bil_calm_visual_scope.dart';

part 'recipe_library_helpers.dart';
part 'recipe_library_card.dart';
part 'recipe_library_fallback_artwork.dart';
part 'recipe_image_request_cache.dart';
part 'recipe_library_details.dart';
part 'recipe_library_detail_visit.dart';

/// A live Add Food visit. Its search text stays out of the route URL.
final class DiaryRecipeLibraryEntry {
  const DiaryRecipeLibraryEntry({
    required this.date,
    required this.mealType,
    required this.search,
    required this.isCurrent,
  });

  final DateTime date;
  final String mealType;
  final String search;
  final bool Function() isCurrent;
}

class RecipeLibraryPage extends ConsumerStatefulWidget {
  const RecipeLibraryPage({
    super.key,
    this.initialCatalog,
    this.initialCardFacts = const {},
    this.repository,
    this.imageClient,
    this.detailImageClient,
    this.remoteImageDeliveryEnabled = const bool.fromEnvironment(
      'BIL_RECIPE_IMAGE_DELIVERY_ENABLED',
      // The digest-pinned Cloudflare route passed staging and production
      // smoke tests on 2026-08-24. Keep an explicit build-time kill switch,
      // while shipping the verified delivery path in normal release builds.
      defaultValue: true,
    ),
    this.initialRecipeId,
    this.initialDiaryDate,
    this.initialDiaryMealType,
    this.diaryEntry,
  });

  final List<RecipeCatalogSummary>? initialCatalog;
  final Map<String, RecipeCatalogCardFacts> initialCardFacts;
  final RecipeReleaseRepository? repository;
  final RecipeImageResolver? imageClient;
  final RecipeDetailImageResolver? detailImageClient;
  final bool remoteImageDeliveryEnabled;
  final String? initialRecipeId;
  final DateTime? initialDiaryDate;
  final String? initialDiaryMealType;
  final DiaryRecipeLibraryEntry? diaryEntry;

  @override
  ConsumerState<RecipeLibraryPage> createState() => _RecipeLibraryPageState();
}

class _RecipeLibraryPageState extends ConsumerState<RecipeLibraryPage> {
  static const _sectionPreviewCount = 4;
  static const _filteredPageSize = 24;

  late final RecipeReleaseRepository _repository;
  RecipeImageResolver? _imageClient;
  RecipeDetailImageResolver? _detailImageClient;
  RecipeImageDeliveryClient? _ownedImageClient;
  final _search = TextEditingController();
  late Future<List<RecipeCatalogSummary>> _catalog;
  Set<String> _favorites = const {};
  final Set<String> _favoriteBusy = <String>{};
  bool _favoritesLoading = true;
  Object? _favoritesError;
  String _category = 'all';
  String _cuisine = 'all';
  int _visibleLimit = _filteredPageSize;
  final Map<String, Future<RecipeCatalogCardFacts>> _cardFacts = {};
  final RecipeImageRequestCache _recipeImages = RecipeImageRequestCache();
  bool _initialRecipeHandled = false;
  bool _detailOpen = false;
  Animation<double>? _initialRecipeAnimation;
  AnimationStatusListener? _initialRecipeAnimationListener;

  @override
  void initState() {
    super.initState();
    final search = widget.diaryEntry?.search.trim();
    if (search != null) {
      _search.text = search.replaceFirst(RegExp(r'[.!?؟،。]+$'), '').trimRight();
    }
    _repository =
        widget.repository ?? ref.read(recipeReleaseRepositoryProvider);
    if (widget.remoteImageDeliveryEnabled) {
      _imageClient = widget.imageClient;
      if (_imageClient == null) {
        _ownedImageClient = RecipeImageDeliveryClient(repository: _repository);
        _imageClient = _ownedImageClient;
      }
      _detailImageClient =
          widget.detailImageClient ??
          (_imageClient is RecipeDetailImageResolver
              ? _imageClient as RecipeDetailImageResolver
              : null);
    }
    _catalog = widget.initialCatalog == null
        ? _repository.loadIndex()
        : Future.value(widget.initialCatalog);
    _loadFavorites();
  }

  @override
  void dispose() {
    final listener = _initialRecipeAnimationListener;
    if (listener != null) {
      _initialRecipeAnimation?.removeStatusListener(listener);
    }
    _search.dispose();
    _ownedImageClient?.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    if (mounted) {
      setState(() {
        _favoritesLoading = true;
        _favoritesError = null;
      });
    }
    try {
      final values = await RecipeFavoritesRepository(
        ref.read(preferencesRepositoryProvider),
      ).load();
      if (mounted) setState(() => _favorites = values);
    } catch (error) {
      if (mounted) setState(() => _favoritesError = error);
    } finally {
      if (mounted) setState(() => _favoritesLoading = false);
    }
  }

  Future<bool?> _toggleFavorite(String id) async {
    if (_favoritesLoading ||
        _favoritesError != null ||
        _favoriteBusy.contains(id)) {
      return null;
    }
    final preferences = ref.read(preferencesRepositoryProvider);
    setState(() => _favoriteBusy.add(id));
    try {
      final values = await RecipeFavoritesRepository(preferences).toggle(id);
      if (!mounted ||
          !identical(preferences, ref.read(preferencesRepositoryProvider))) {
        return null;
      }
      setState(() => _favorites = values);
      return values.contains(id);
    } catch (error) {
      if (!mounted ||
          !identical(preferences, ref.read(preferencesRepositoryProvider))) {
        return null;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            wellnessCopy(
              context,
              'Saved recipes could not be updated. Try again.',
              'تعذر تحديث الوصفات المحفوظة. حاول مرة أخرى.',
            ),
          ),
        ),
      );
      return null;
    } finally {
      if (mounted) setState(() => _favoriteBusy.remove(id));
    }
  }

  void _retry() => setState(() => _catalog = _repository.loadIndex());

  @override
  Widget build(BuildContext context) {
    return BilCalmVisualScope(
      builder: (context) => Scaffold(
        appBar: AppBar(
          centerTitle: false,
          scrolledUnderElevation: 0,
          leading: IconButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/dashboard'),
            icon: const BilCrystalArrow(child: BackButtonIcon()),
          ),
          title: Text(wellnessCopy(context, 'BIL recipes', 'وصفات BIL')),
          actions: [
            IconButton(
              tooltip: wellnessCopy(
                context,
                'Saved recipes',
                'الوصفات المحفوظة',
              ),
              onPressed: () => setState(() {
                _search.clear();
                _category = 'saved';
                _cuisine = 'all';
                _visibleLimit = _filteredPageSize;
              }),
              icon: Icon(
                _category == 'saved'
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_outline_rounded,
              ),
            ),
          ],
        ),
        body: FutureBuilder<List<RecipeCatalogSummary>>(
          future: _catalog,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: BilFeatureWelcomeStatus());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return _CatalogUnavailable(onRetry: _retry);
            }
            return _buildCatalog(snapshot.requireData);
          },
        ),
      ),
    );
  }

  Widget _buildCatalog(List<RecipeCatalogSummary> source) {
    if (_favoritesLoading) {
      return const Center(child: BilFeatureWelcomeStatus());
    }
    if (_favoritesError != null) {
      return _CatalogUnavailable(onRetry: _loadFavorites);
    }
    final query = _search.text.trim().toLowerCase();
    final dietary = ref.watch(dietaryPreferencesProvider);
    if (dietary.hasError) {
      return _CatalogUnavailable(
        onRetry: () => ref.invalidate(dietaryPreferencesProvider),
      );
    }
    final dietaryPreferences = _resolvedRecipePreferences(dietary);
    if (dietaryPreferences == null) {
      return const Center(child: BilFeatureWelcomeStatus());
    }
    final compatibleSource = source
        .where((recipe) => recipe.isCompatibleWith(dietaryPreferences))
        .toList(growable: false);
    _scheduleInitialRecipe(compatibleSource);
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final rights = ref.watch(verifiedSubscriptionAccessProvider);
    final subscription = rights.asData?.value;
    final verifiedRights =
        subscription?.authority == EntitlementAuthority.verifiedServer;
    final premiumUnlocked =
        verifiedRights && subscription?.plan != CommercePlan.free;
    final storefrontPlan = ref.watch(storefrontTargetPlanProvider).value;
    final premiumTier = storefrontPlan == CommercePlan.premiumAiCoach
        ? 'BIL PREMIUM AI COACH'
        : 'BIL PREMIUM';
    void openPremium() => unawaited(_openRecipePremiumOffer(premiumTier));
    final availableCuisines = recipeCuisineOrder
        .where(
          (key) =>
              compatibleSource.any((recipe) => recipeCuisineKey(recipe) == key),
        )
        .toList(growable: false);
    final visible =
        compatibleSource.where((recipe) {
          if (_cuisine != 'all' && recipeCuisineKey(recipe) != _cuisine) {
            return false;
          }
          final categoryMatches = switch (_category) {
            'all' => true,
            'saved' => _favorites.contains(recipe.id),
            _ => recipe.category == _category,
          };
          if (!categoryMatches) return false;
          if (query.isEmpty) return true;
          return recipe.localizedTitles.values.any(
                (title) => title.toLowerCase().contains(query),
              ) ||
              recipe.id.contains(query) ||
              recipe.mealTypes.any(
                (value) => value.toLowerCase().contains(query),
              ) ||
              recipe.dietTags.any(
                (value) => value.toLowerCase().contains(query),
              );
        }).toList()..sort((a, b) {
          final aFallback = a.resolveTitle(locale).isFallback ? 1 : 0;
          final bFallback = b.resolveTitle(locale).isFallback ? 1 : 0;
          final byAvailability = aFallback.compareTo(bFallback);
          return byAvailability != 0 ? byAvailability : a.id.compareTo(b.id);
        });
    final groupedHome =
        query.isEmpty && _category == 'all' && _cuisine == 'all';
    final sections = groupedHome
        ? [
                for (final key in availableCuisines)
                  (
                    key: key,
                    recipes: visible
                        .where((recipe) => recipeCuisineKey(recipe) == key)
                        .take(_sectionPreviewCount)
                        .toList(growable: false),
                  ),
              ]
              .where((section) => section.recipes.isNotEmpty)
              .toList(growable: false)
        : const <({String key, List<RecipeCatalogSummary> recipes})>[];
    final homeDisplayOrder = [
      for (final section in sections) ...section.recipes,
    ];
    final homeDisplayIndex = {
      for (var index = 0; index < homeDisplayOrder.length; index++)
        homeDisplayOrder[index].id: index,
    };
    final pagedVisible = visible.take(_visibleLimit).toList(growable: false);
    final imagePrefetchOrder = groupedHome ? homeDisplayOrder : pagedVisible;
    // Start only the first screenful of remote thumbnail futures. Detail
    // surfaces have a separate request identity and load the original v3
    // pixels only after the user opens a recipe.
    _prefetchVisibleImages(imagePrefetchOrder);

    bool recipeLocked(int displayIndex) =>
        !premiumUnlocked && displayIndex >= 2;

    double cardHeight(RecipeCatalogSummary recipe, int index, double width) =>
        _recipeCardExtent(
          context,
          width,
          locked: recipeLocked(index),
          hasOrigin:
              _recipeCardTitleParts(recipe, recipe.titleFor(locale)).origin !=
              null,
        );

    Widget recipeCard(RecipeCatalogSummary recipe, int displayIndex) {
      final resolvedTitle = recipe.resolveTitle(locale);
      final locked = recipeLocked(displayIndex);
      final initialFacts = locked ? null : widget.initialCardFacts[recipe.id];
      final facts =
          !locked &&
              initialFacts == null &&
              (widget.initialCatalog == null || widget.repository != null)
          ? _cardFacts.putIfAbsent(
              recipe.id,
              () => _repository.loadCardFacts(recipe.id),
            )
          : null;
      final imageResult = _imageResultFor(recipe);
      // The first two cards remain a real, playable sample. Every following
      // recipe stays visible behind verified-plan glass.
      return PremiumCollectionItemGate(
        key: ValueKey('recipe-premium-gate-${recipe.id}'),
        locked: locked,
        tier: premiumTier,
        onUpgrade: openPremium,
        showLabel: false,
        child: _RecipeCard(
          recipe: recipe,
          title: resolvedTitle.text,
          titleLocale: resolvedTitle.locale,
          isFallback: resolvedTitle.isFallback,
          initialFacts: initialFacts,
          facts: facts,
          imageResult: imageResult,
          favorite: _favorites.contains(recipe.id),
          onFavorite: locked || _favoriteBusy.contains(recipe.id)
              ? null
              : () => _toggleFavorite(recipe.id),
          onOpen: locked ? null : () => _open(recipe),
          protectNutrition: locked,
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          sliver: SliverToBoxAdapter(
            child: _RecipeDiscoveryHeader(
              onUpgrade: openPremium,
              searchController: _search,
              category: _category,
              cuisine: _cuisine,
              visibleCount: visible.length,
              totalCount: compatibleSource.length,
              showPremiumMarker:
                  verifiedRights &&
                  !premiumUnlocked &&
                  compatibleSource.length > 2,
              premiumSemanticLabel: premiumTier,
              onSearchChanged: (_) =>
                  setState(() => _visibleLimit = _filteredPageSize),
              onClearSearch: () => setState(() {
                _search.clear();
                _visibleLimit = _filteredPageSize;
              }),
              onChooseCuisine: () => _chooseCuisine(availableCuisines),
              onCategorySelected: (value) => setState(() {
                _category = value;
                _visibleLimit = _filteredPageSize;
              }),
            ),
          ),
        ),
        if (visible.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _RecipeEmptyState(
              onReset: () => setState(() {
                _search.clear();
                _category = 'all';
                _cuisine = 'all';
                _visibleLimit = _filteredPageSize;
              }),
            ),
          )
        else if (groupedHome)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.builder(
              key: const Key('recipe-cuisine-sections'),
              itemCount: sections.length,
              itemBuilder: (context, sectionIndex) {
                final section = sections[sectionIndex];
                return Padding(
                  key: ValueKey('recipe-cuisine-section-${section.key}'),
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              recipeCuisineLabel(context, section.key),
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          IconButton(
                            key: ValueKey(
                              'recipe-cuisine-section-open-${section.key}',
                            ),
                            tooltip: recipeCuisineLabel(context, section.key),
                            onPressed: () => setState(() {
                              _cuisine = section.key;
                              _visibleLimit = _filteredPageSize;
                            }),
                            icon: const BilNavigationFeedback(
                              child: Icon(Icons.arrow_forward_rounded),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final width = _recipePreviewWidth(
                            constraints.maxWidth,
                          );
                          double heightFor(RecipeCatalogSummary recipe) =>
                              cardHeight(
                                recipe,
                                homeDisplayIndex[recipe.id]!,
                                width,
                              );
                          return SizedBox(
                            height: section.recipes
                                .map(heightFor)
                                .reduce(math.max),
                            child: ListView.separated(
                              key: ValueKey(
                                'recipe-cuisine-section-list-${section.key}',
                              ),
                              scrollDirection: Axis.horizontal,
                              itemCount: section.recipes.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: _recipeCardGap),
                              itemBuilder: (context, index) {
                                final recipe = section.recipes[index];
                                return SizedBox(
                                  width: width,
                                  child: Align(
                                    alignment: AlignmentDirectional.topStart,
                                    child: SizedBox(
                                      width: width,
                                      height: heightFor(recipe),
                                      child: recipeCard(
                                        recipe,
                                        homeDisplayIndex[recipe.id]!,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          )
        else ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final columns = _recipeColumnCount(
                  context,
                  constraints.crossAxisExtent,
                );
                final width =
                    (constraints.crossAxisExtent -
                        _recipeCardGap * (columns - 1)) /
                    columns;
                final heights = [
                  for (var index = 0; index < pagedVisible.length; index++)
                    cardHeight(pagedVisible[index], index, width),
                ];
                return SliverGrid.builder(
                  key: const Key('recipe-results-grid'),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: _recipeCardGap,
                    mainAxisSpacing: _recipeCardGap,
                    mainAxisExtent: heights.reduce(math.max),
                  ),
                  itemCount: pagedVisible.length,
                  itemBuilder: (context, index) {
                    final recipe = pagedVisible[index];
                    return Align(
                      alignment: AlignmentDirectional.topStart,
                      child: SizedBox(
                        width: width,
                        height: heights[index],
                        child: recipeCard(recipe, index),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (pagedVisible.length < visible.length)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              sliver: SliverToBoxAdapter(
                child: OutlinedButton.icon(
                  key: const Key('recipe-show-more'),
                  onPressed: () =>
                      setState(() => _visibleLimit += _filteredPageSize),
                  icon: const BilNavigationFeedback(
                    child: Icon(Icons.expand_more_rounded),
                  ),
                  label: Text(wellnessCopy(context, 'More', 'المزيد')),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _chooseCuisine(List<String> cuisines) async {
    final selected = await showBilPearlBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    wellnessCopy(sheetContext, 'Choose cuisine', 'اختر المطبخ'),
                    style: Theme.of(sheetContext).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final key in ['all', ...cuisines])
                      ListTile(
                        selected: key == _cuisine,
                        title: Text(recipeCuisineLabel(sheetContext, key)),
                        trailing: key == _cuisine
                            ? const Icon(Icons.check_circle_rounded)
                            : null,
                        onTap: () => Navigator.pop(sheetContext, key),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && selected != _cuisine && mounted) {
      setState(() {
        _cuisine = selected;
        _visibleLimit = _filteredPageSize;
      });
    }
  }

  Future<WellnessMediaCacheResult>? _imageResultFor(
    RecipeCatalogSummary recipe,
  ) {
    if (!widget.remoteImageDeliveryEnabled ||
        bundledRecipeImageAssets.containsKey(recipe.id)) {
      return null;
    }
    return _recipeImages.resolve(recipe.id, _imageClient!);
  }

  Future<WellnessMediaCacheResult>? _detailImageResultFor(
    RecipeCatalogSummary recipe,
  ) {
    if (!widget.remoteImageDeliveryEnabled ||
        bundledRecipeImageAssets.containsKey(recipe.id) ||
        _detailImageClient == null) {
      return null;
    }
    return _recipeImages.resolveDetail(recipe.id, _detailImageClient!);
  }

  void _prefetchVisibleImages(Iterable<RecipeCatalogSummary> recipes) {
    for (final recipe in recipes.take(8)) {
      final future = _imageResultFor(recipe);
      if (future == null) continue;
      // The card may be below the first viewport even though it is part of the
      // initial display order. Attach a sink so a prefetch failure cannot
      // become an unhandled future while the card remains unbuilt.
      unawaited(
        future.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
  }

  Future<void> _open(RecipeCatalogSummary summary) async {
    final dietary = _resolvedRecipePreferences(
      ref.read(dietaryPreferencesProvider),
    );
    if (dietary == null || !summary.isCompatibleWith(dietary)) return;
    final entry = widget.diaryEntry;
    if (_detailOpen || entry?.isCurrent() == false) return;
    final initialRecipe = widget.initialRecipeId;
    final useDiaryDestination =
        initialRecipe == null || summary.id == initialRecipe;
    final openingOwner = ref.read(verifiedEntitlementOwnerIdProvider);
    final openingVisit = ref.read(verifiedEntitlementOwnerVisitProvider);
    _detailOpen = true;
    try {
      final detailRoute = MaterialPageRoute<bool>(
        builder: (_) => PremiumRouteGlassGate(
          key: const ValueKey('recipe-detail-access-gate'),
          feature: PremiumGateFeature.recipeLibrary,
          child: _RecipeLibraryDetailVisit(
            owner: openingOwner,
            ownerVisit: openingVisit,
            load: () => _repository.loadDetail(summary),
            image: () => _detailImageResultFor(summary),
            diaryDate:
                entry?.date ??
                (useDiaryDestination ? widget.initialDiaryDate : null),
            diaryMealType:
                entry?.mealType ??
                (useDiaryDestination ? widget.initialDiaryMealType : null),
            diaryEntry: entry,
            favorite: _favorites.contains(summary.id),
            onToggleFavorite: () => _toggleFavorite(summary.id),
          ),
        ),
      );
      final confirmed = await Navigator.of(context).push(detailRoute);
      if (confirmed != true || entry == null) return;
      await detailRoute.completed;
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        context.pop(true);
      }
    } finally {
      _detailOpen = false;
    }
  }

  void _scheduleInitialRecipe(List<RecipeCatalogSummary> recipes) {
    if (_initialRecipeHandled) return;
    final requested = widget.initialRecipeId?.trim();
    if (requested == null || requested.isEmpty) {
      _initialRecipeHandled = true;
      return;
    }
    final matches = recipes.where((recipe) => recipe.id == requested);
    if (matches.isEmpty) {
      _initialRecipeHandled = true;
      return;
    }
    _initialRecipeHandled = true;
    final recipe = matches.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // A deep link has the same authority boundary as a manual recipe open.
      // The shared gate owns loading, failure/retry, expiry and verified Free;
      // an unresolved lookup is never a reason to redirect a paid member.
      final route = ModalRoute.of(context);
      final animation = route?.animation;
      if (animation == null || animation.status == AnimationStatus.completed) {
        if (route?.isCurrent ?? true) _open(recipe);
        return;
      }
      // A popup pushed during the page's entrance can freeze its predecessor
      // before that outgoing route disposes. Wait on the actual route signal.
      void settled(AnimationStatus status) {
        if (status != AnimationStatus.completed &&
            status != AnimationStatus.dismissed) {
          return;
        }
        animation.removeStatusListener(settled);
        _initialRecipeAnimation = null;
        _initialRecipeAnimationListener = null;
        if (mounted &&
            route!.isCurrent &&
            status == AnimationStatus.completed) {
          _open(recipe);
        }
      }

      _initialRecipeAnimation = animation;
      _initialRecipeAnimationListener = settled;
      animation.addStatusListener(settled);
    });
  }
}
