import '../../shared/widgets/bil_page_heading.dart';
import '../../data/database/database_provider.dart';
import '../nutrition/presentation/gemini_vision_capture.dart';
import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import '../commerce/presentation/optional_access_offer.dart';
import '../../shared/widgets/first_use_target_guide.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;
import 'package:uuid/uuid.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/analytics/bil_local_launch_preview_runtime.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/localization/runtime_copy_food_log.dart';
import '../../app/localization/runtime_copy_food_log.dart';
import '../../app/localization/bil_locale_policy.dart';
import '../../app/theme/bil_semantic_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../data/database/app_database.dart';
import '../../data/database/database_scope.dart';
import '../../data/database/date_keys.dart';
import '../../data/repositories/food_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../commerce/presentation/premium_barcode_access.dart';
import '../dashboard/widgets/first_use_context_coachmark.dart';
import '../dashboard/widgets/first_meal_celebration.dart';
import '../profile/providers/user_profile_provider.dart';
import '../commerce/providers/commerce_providers.dart';
import '../foods/providers/food_provider.dart';
import '../nutrition/domain/unified_food.dart';
import '../nutrition/domain/serving_measure.dart';
import '../nutrition/presentation/barcode_food_review_dialog.dart';
import '../nutrition/presentation/meal_image_review_dialog.dart';
import '../nutrition/presentation/meal_photo_capture.dart';
import '../nutrition/presentation/meal_vision_ui_copy.dart';
import '../nutrition/presentation/voice_meal_review.dart';
import '../nutrition/presentation/nutrition_entry_fields.dart';
import '../nutrition/presentation/meals_recipes_foods_page.dart';
import '../nutrition/presentation/meal_vision_consent_gate.dart';
import '../nutrition/services/bil_speech_to_text.dart';
import '../nutrition/services/food_presentation_localizer.dart';
import '../nutrition/services/nutrition_picker_search_models.dart';
import '../nutrition/services/meal_image_analysis_service.dart';
import '../nutrition/services/meal_voice_candidate.dart';
import '../nutrition/services/meal_voice_input_service.dart';
import '../nutrition/services/food_unit_engine.dart';
import '../../shared/widgets/bil_pearl_alert_dialog.dart';
import 'domain/food_log_meal_selector.dart';
import 'daily_log_capture_providers.dart';
import 'presentation/quick_macro_entry_dialog.dart';
import 'presentation/diary_food_search_status.dart';
import 'presentation/meal_item_evidence_presenter.dart';
import 'domain/saved_serving_nutrition_badge.dart';
import 'presentation/saved_meal_confirmation.dart';
import 'presentation/food_camera_permission.dart';
import 'providers/daily_log_provider.dart';

part 'food_log_actions.dart';
part 'food_log_basket.dart';
part 'food_log_quick_add.dart';
part 'food_log_photo_actions.dart';
part 'food_log_popular_actions.dart';
part 'food_log_tile_widgets.dart';
part 'food_log_action_tile.dart';
part 'food_log_browse_body.dart';

/// Ranked foods shown by the standalone Food Log browse surface.
///
/// The authority already owns the local ranking contract (favorites, usage
/// count, and recency). Keeping this provider here means the new surface uses
/// that existing path without changing the Daily Log pages or their streams.
final foodLogPopularFoodsProvider = FutureProvider.autoDispose<List<Food>>((
  ref,
) async {
  // The standalone surface promotes a food only after more than three
  // confirmed selections. The ordinary Food Log search remains owned by the
  // runtime authority below and is not changed by this browse ranking.
  final repository = ref.watch(foodRepositoryProvider);
  return repository.popularFoods(limit: 30);
});

/// Standalone Food Log entry surface based on the supplied reference flow.
///
/// This surface intentionally owns only the Food Log entry experience. The
/// existing Daily Log meal pages remain on their original route and continue
/// to use their original search and capture flows.
class FoodLogPage extends ConsumerStatefulWidget {
  const FoodLogPage({
    super.key,
    this.initialMealType,
    this.initialQuery = '',
    this.startGuide = false,
    this.initialAction,
    this.directPhotoCapture = false,
    this.initialImage,
    this.returnPath,
    this.preferNavigatorPop = false,
  });

  final String? initialMealType;
  final String initialQuery;
  final bool startGuide;
  final String? initialAction;
  final bool directPhotoCapture;
  final XFile? initialImage;
  final String? returnPath;
  final bool preferNavigatorPop;

  @override
  ConsumerState<FoodLogPage> createState() => _FoodLogPageState();
}

class _FoodLogPageState extends ConsumerState<FoodLogPage> {
  final search = TextEditingController();
  final voiceDraft = MealVoiceSearchDraft();
  final _searchGuideIcon = GlobalKey();
  String mealType = 'breakfast';
  bool? _multiAddOverride;
  bool _basketExpanded = false;
  SavedNutritionLibraryTab? _savedLibraryTab;
  _FoodLogPopularOptions _popularOptions = _defaultPopularOptions;
  StreamSubscription<NutritionPreviewSearchResult>? _progressiveSearch;
  List<NutritionPickerSearchRow>? searchResults;
  final _openedPreviewFoods = <String, Food>{};
  ({String id, Object token})? _openingPreview;
  bool searchLoading = false;
  bool searchIncomplete = false;
  bool mealImageBusy = false;
  // Blocks duplicate capture attempts without hiding Food Log before selection.
  bool mealPhotoRequestInFlight = false;
  bool barcodeBusy = false;
  bool mealPhraseBusy = false;
  bool quickAddBusy = false;
  final Map<int, GlobalKey> _foodTargets = <int, GlobalKey>{};
  bool _postSaveGuide = false;
  String? _postSaveOwner;
  final Set<int> addingFoodIds = <int>{};
  int _activeServingReviews = 0;
  bool initialCaptureActionApplied = false;
  String? initialCaptureActionInFlight;
  int _searchGeneration = 0;
  bool _firstFoodTour = false;
  String? _tourOwner;
  SavedMealConfirmation? _savedMealReceipt;
  SavedMealFoodSummary? _inlineSavedFood;
  Timer? _savedMealReceiptTimer;
  Set<int> _recentlySavedFoodIds = <int>{};
  var _savedMealReceiptSequence = 0;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(activeMobileCatalogResolverProvider).prepareBundledCore(),
    );
    search.addListener(() => voiceDraft.queryChanged(search.text));
    mealType = normalizeFoodLogMealType(widget.initialMealType);
    if (widget.initialQuery.trim().isNotEmpty) {
      search.text = widget.initialQuery;
      _scheduleSearch(search.text);
    }
    _scheduleInitialCaptureAction();
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreFoodTour());
  }

  @override
  void didUpdateWidget(covariant FoodLogPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMealType != widget.initialMealType) {
      mealType = normalizeFoodLogMealType(widget.initialMealType);
      _openingPreview = null;
      voiceDraft.invalidate();
      _clearSavedMealReceipt();
    }
    if (oldWidget.startGuide != widget.startGuide) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _restoreFoodTour());
    }
    if (oldWidget.initialAction != widget.initialAction ||
        oldWidget.directPhotoCapture != widget.directPhotoCapture) {
      initialCaptureActionApplied = false;
      if (initialCaptureActionInFlight == null) {
        _scheduleInitialCaptureAction();
      }
    }
  }

  String _tourKey(String? owner) =>
      'experience.dashboard_food_guide.v1.${owner ?? 'local'}';

  bool get _tourVisible =>
      _firstFoodTour &&
      _tourOwner == ref.read(preferencesRepositoryProvider).localOwnerId;

  Future<void> _restoreFoodTour() async {
    if (!mounted) return;
    final preferences = ref.read(preferencesRepositoryProvider);
    final owner = preferences.localOwnerId;
    String? state;
    try {
      state = await preferences.get(_tourKey(owner));
    } on Object {
      // Keep the explicitly requested tutorial usable this visit even if
      // local preference reads are temporarily unavailable.
      if (!mounted ||
          ref.read(preferencesRepositoryProvider).localOwnerId != owner) {
        return;
      }
      setState(() {
        _tourOwner = owner;
        _firstFoodTour = widget.startGuide;
      });
      return;
    }
    if (!mounted ||
        ref.read(preferencesRepositoryProvider).localOwnerId != owner) {
      return;
    }
    setState(() {
      _tourOwner = owner;
      _firstFoodTour =
          state == 'started' || (widget.startGuide && state == null);
    });
  }

  Future<void> _dismissFoodTour({bool completed = false}) async {
    if (!_tourVisible) return;
    final preferences = ref.read(preferencesRepositoryProvider);
    final owner = preferences.localOwnerId;
    setState(() => _firstFoodTour = false);
    try {
      await preferences.set(
        _tourKey(owner),
        completed ? 'completed' : 'dismissed',
      );
    } on Object {
      // Skip works immediately, even when local preferences are unavailable.
    }
  }

  void _scheduleInitialCaptureAction() {
    final action = widget.initialAction;
    if (!const {'barcode', 'voice', 'photo'}.contains(action) ||
        initialCaptureActionApplied ||
        initialCaptureActionInFlight != null) {
      return;
    }
    initialCaptureActionApplied = true;
    initialCaptureActionInFlight = action;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || widget.initialAction != action) {
        initialCaptureActionInFlight = null;
        if (mounted &&
            const {
              'barcode',
              'voice',
              'photo',
            }.contains(widget.initialAction) &&
            !initialCaptureActionApplied) {
          _scheduleInitialCaptureAction();
        }
        return;
      }
      try {
        final completed = switch (action) {
          'barcode' => await _scanBarcode(),
          'voice' => await _captureMealPhrase(),
          _ => await _runInitialPhotoCapture(),
        };
        // Quick Add is a one-shot task. Cancelling the native scanner, voice
        // sheet, or photo picker returns to the validated caller instead of
        // silently dropping the member on Today/Food Log.
        if (mounted && !completed) _close(context);
      } finally {
        if (initialCaptureActionInFlight == action) {
          initialCaptureActionInFlight = null;
          if (mounted &&
              const {
                'barcode',
                'voice',
                'photo',
              }.contains(widget.initialAction) &&
              !initialCaptureActionApplied) {
            _scheduleInitialCaptureAction();
          }
        }
      }
    });
  }

  Future<bool> _runInitialPhotoCapture() async {
    await _analyzeMealImage(
      directCamera: widget.directPhotoCapture,
      initialImage: widget.initialImage,
    );
    // Photo capture owns its existing review/consent flow. It may remain on
    // Food Log after a handled result; only barcode/voice expose a definitive
    // null cancellation result at this boundary.
    return true;
  }

  @override
  void dispose() {
    _progressiveSearch?.cancel();
    _savedMealReceiptTimer?.cancel();
    search.dispose();
    super.dispose();
  }

  String _t(BuildContext context, String value) => context.strings.text(value);

  String _mealTitle(
    BuildContext context,
    String type, [
    AsyncValue<List<String?>>? names,
  ]) {
    final AsyncValue<List<String?>> current =
        names ?? ref.read(diaryMealNamesProvider);
    return configuredFoodLogMealName(
          type,
          current.isLoading ? null : current.asData?.value,
        ) ??
        _t(context, foodLogMealTitle(type));
  }

  void _updateState(VoidCallback update) => setState(update);

  void _showSavedMealReceipt({
    required DateTime date,
    required String mealType,
    required List<SavedMealFoodSummary> items,
    Iterable<int> highlightedFoodIds = const <int>[],
    bool inlineOnly = false,
  }) {
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent == false ||
        items.isEmpty) {
      return;
    }
    _savedMealReceiptTimer?.cancel();
    final sequence = ++_savedMealReceiptSequence;
    _updateState(() {
      _inlineSavedFood = inlineOnly ? items.single : null;
      _savedMealReceipt = inlineOnly
          ? null
          : SavedMealConfirmation(
              meal: _mealTitle(context, mealType),
              date: MaterialLocalizations.of(context).formatMediumDate(date),
              items: List<SavedMealFoodSummary>.unmodifiable(items),
            );
      _recentlySavedFoodIds = Set<int>.unmodifiable(highlightedFoodIds);
    });
    _savedMealReceiptTimer = Timer(const Duration(seconds: 8), () {
      if (!mounted || sequence != _savedMealReceiptSequence) return;
      _updateState(() {
        _savedMealReceipt = null;
        _inlineSavedFood = null;
        _recentlySavedFoodIds = <int>{};
      });
      _savedMealReceiptTimer = null;
    });
  }

  void _clearSavedMealReceipt() {
    _savedMealReceiptSequence++;
    _savedMealReceiptTimer?.cancel();
    _savedMealReceiptTimer = null;
    if (!mounted ||
        (_savedMealReceipt == null && _recentlySavedFoodIds.isEmpty)) {
      return;
    }
    _updateState(() {
      _savedMealReceipt = null;
      _inlineSavedFood = null;
      _recentlySavedFoodIds = <int>{};
    });
  }

  @override
  Widget build(BuildContext context) {
    final names = ref.watch(diaryMealNamesProvider);
    final basket = ref.watch(_foodBasketProvider(_basketScope));
    final defaultMode = ref.watch(_multiAddByDefaultProvider);
    final multiAdd =
        basket.rows.isNotEmpty ||
        (_multiAddOverride ??
            (!defaultMode.isLoading && defaultMode.asData?.value == true));
    final foods = ref.watch(foodsProvider);
    final favorites = ref.watch(favoriteFoodsProvider);
    final recents = ref.watch(recentFoodsProvider);
    final popularFoods = _popularOptions == _defaultPopularOptions
        ? ref.watch(foodLogPopularFoodsProvider)
        : ref.watch(
            _sortedPopularFoodsProvider((
              mealType: _popularOptions.currentMealOnly ? mealType : null,
              sort: _popularOptions.sort,
              localeTag: BilLocalePolicy.canonicalTag(
                Localizations.localeOf(context),
              ),
            )),
          );
    ref.listen(databaseProvider, (previous, next) {
      if (!identical(previous, next)) {
        _multiAddOverride = null;
        voiceDraft.invalidate();
        search.clear();
        _scheduleSearch('');
        _clearSavedMealReceipt();
      }
    });
    ref.listen(selectedLogDateProvider, (previous, next) {
      if (previous != next) {
        voiceDraft.invalidate();
        _clearSavedMealReceipt();
        if (_openingPreview != null) {
          setState(() => _openingPreview = null);
        }
      }
    });
    final date = ref.watch(selectedLogDateProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 16,
        title: Row(
          children: [
            IconButton(
              key: const Key('food-log-close'),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: () => _close(context),
              icon: const Icon(Icons.close_rounded),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  key: const Key('food-log-select-meal'),
                  value: mealType,
                  isExpanded: true,
                  icon: const BilNavigationFeedback(
                    child: Icon(Icons.arrow_drop_down_rounded),
                  ),
                  style: bilPageHeadingStyle(context, color: scheme.primary),
                  onChanged: (value) {
                    if (value == null || value == mealType) return;
                    _savedMealReceiptSequence++;
                    _savedMealReceiptTimer?.cancel();
                    _savedMealReceiptTimer = null;
                    setState(() {
                      mealType = value;
                      _openingPreview = null;
                      _savedMealReceipt = null;
                      _inlineSavedFood = null;
                      _recentlySavedFoodIds = <int>{};
                    });
                  },
                  items: [
                    for (final type in foodLogMealTypes)
                      DropdownMenuItem(
                        value: type,
                        child: Text(
                          _mealTitle(context, type, names),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Text(
              '${date.day}/${date.month}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            IconButton(
              key: const Key('food-log-basket-mode'),
              tooltip: _basketLabel(context),
              isSelected: multiAdd,
              selectedIcon: const Icon(Icons.shopping_basket),
              icon: const Icon(Icons.shopping_basket_outlined),
              onPressed:
                  basket.busy ||
                      basket.rows.isNotEmpty ||
                      addingFoodIds.isNotEmpty
                  ? null
                  : () => setState(() => _multiAddOverride = !multiAdd),
            ),
          ],
        ),
      ),
      bottomNavigationBar: multiAdd || basket.receipt != null
          ? _basketBar(context, basket, multiAdd)
          : null,
      body: mealImageBusy
          ? Center(
              key: const Key('food-log-meal-analysis-progress'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BilFeatureWelcomeStatus(color: Color(0xFF697178)),
                  const SizedBox(height: 16),
                  Text(
                    '${_t(context, 'Analyze a meal photo')}…',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
            )
          : _buildBody(
              context,
              foods,
              popularFoods: popularFoods,
              favorites: favorites,
              recents: recents,
            ),
    );
  }

  void _scheduleSearch(String value) {
    _progressiveSearch?.cancel();
    final query = value.trim();
    _searchGeneration++;
    _openedPreviewFoods.clear();
    if (query.isEmpty ||
        MealVoiceCandidateParser.amountOnlyReviewItem(query) != null) {
      setState(() {
        searchResults = null;
        _openingPreview = null;
        searchLoading = false;
        searchIncomplete = false;
      });
      return;
    }
    final generation = _searchGeneration;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final retained = authority.retainPickerMatches(
      searchResults ?? const <NutritionPickerSearchRow>[],
      query,
    );
    setState(() {
      searchResults = retained;
      _openingPreview = null;
      searchLoading = true;
      searchIncomplete = false;
    });
    bool current() =>
        mounted &&
        generation == _searchGeneration &&
        identical(ref.read(foodRuntimeSearchAuthorityProvider), authority);
    NutritionPreviewSearchResult? lastResult;
    _progressiveSearch = authority
        .searchWithPreviewsProgressively(query)
        .listen(
          (result) {
            if (!current()) return;
            lastResult = result;
            setState(() {
              if (result.rows.isNotEmpty) {
                searchResults = mergeRetainedNutritionPreviewRows(
                  result.rows,
                  retained,
                  limit: 30,
                );
              }
              searchIncomplete = result.degraded;
            });
          },
          onError: (Object error, StackTrace stackTrace) {
            if (current()) setState(() => searchIncomplete = true);
          },
          onDone: () {
            if (!current()) return;
            setState(() {
              searchLoading = false;
              if (lastResult case final result? when !searchIncomplete) {
                searchResults = result.rows;
              }
            });
          },
        );
  }

  Widget _buildActions(BuildContext context) {
    final actions =
        <({String keyId, IconData icon, String label, VoidCallback onTap})>[
          (
            keyId: 'Barcode scan',
            icon: Icons.qr_code_scanner_rounded,
            label: _t(context, 'Scan a barcode'),
            onTap: _scanBarcode,
          ),
          (
            keyId: 'Voice log',
            icon: Icons.mic_none_rounded,
            label: _t(context, 'Log with your voice'),
            onTap: _captureMealPhrase,
          ),
          (
            keyId: 'Analyze meal photo',
            icon: Icons.photo_camera_outlined,
            label: _t(context, 'Analyze a meal photo'),
            onTap: _analyzeMealImage,
          ),
          (
            keyId: 'Quick add',
            icon: Icons.add_circle_outline_rounded,
            label: _t(context, 'Quick Add'),
            onTap: _showQuickAdd,
          ),
        ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = (constraints.maxWidth - 24) / 4;
        var tileHeight = tileWidth / 1.18;
        final style = DefaultTextStyle.of(context).style.merge(
          const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        );
        for (final action in actions) {
          final text = TextPainter(
            text: TextSpan(text: action.label, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: tileWidth - 8);
          final requiredHeight = text.height + 22 + 5 + 16;
          if (requiredHeight > tileHeight) tileHeight = requiredHeight;
          text.dispose();
        }
        return GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: actions.length,
          crossAxisSpacing: 8,
          mainAxisExtent: tileHeight.ceilToDouble(),
          children: [
            for (final action in actions)
              _buildActionTile(
                key: Key('food-log-action-${action.keyId}'),
                icon: action.icon,
                label: action.label,
                onTap: action.onTap,
              ),
          ],
        );
      },
    );
  }
}
