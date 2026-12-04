import '../../data/database/database_provider.dart';
import '../nutrition/presentation/gemini_vision_capture.dart';
import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'presentation/diary_calendar_navigation.dart';
import 'presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../nutrition/presentation/food_translation_attribution.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import '../commerce/presentation/optional_access_offer.dart';
import '../dashboard/widgets/first_food_days_guide.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' as intl;

import '../../data/database/app_database.dart';
import '../../data/database/date_keys.dart';
import '../../data/database/nutrient_evidence.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/repositories/daily_log_repository.dart';
import '../../data/repositories/food_repository.dart';
import '../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/localization/bil_locale_policy.dart';
import '../../app/localization/runtime_copy.dart';
import '../../app/theme/bil_semantic_icons.dart';
import '../../app/theme/premium_design_tokens.dart';
import '../../app/services/recoverable_image_picker.dart';
import '../../app/services/store_review_prompt_service.dart';
import '../../shared/widgets/actionable_error_state.dart';
import '../../shared/widgets/premium_surface.dart';
import '../../shared/widgets/bil_pearl_alert_dialog.dart';
import '../../shared/widgets/bil_modal_bottom_sheet.dart';
import '../foods/providers/food_provider.dart';
import '../profile/providers/user_profile_provider.dart';
import '../commerce/domain/commerce_entitlement.dart';
import '../commerce/domain/commerce_plan.dart';
import '../commerce/domain/subscription_state.dart';
import '../commerce/providers/commerce_providers.dart';
import '../commerce/presentation/premium_barcode_access.dart';
import '../commerce/presentation/premium_nutrition_glass.dart';
import '../ads/presentation/safe_free_ad_anchor.dart';
import '../settings/premium_meal_features_page.dart';
import '../dashboard/widgets/first_meal_celebration.dart';
import '../nutrition/presentation/barcode_food_review_dialog.dart';
import '../nutrition/presentation/meal_photo_capture.dart';
import '../nutrition/presentation/meal_vision_ui_copy.dart';
import '../nutrition/presentation/voice_meal_review.dart';
import '../nutrition/presentation/meal_vision_consent_gate.dart';
import '../nutrition/presentation/meal_image_review_dialog.dart';
import '../nutrition/presentation/nutrition_entry_fields.dart';
import '../nutrition/presentation/confirmed_printed_label_facts.dart';
import '../nutrition/domain/serving_measure.dart';
import '../nutrition/domain/unified_food.dart';
import '../nutrition/presentation/meals_recipes_foods_page.dart';
import '../nutrition/services/food_search_assistance.dart';
import '../nutrition/services/food_serving_search_intent.dart';
import '../nutrition/services/food_runtime_search_authority.dart';
import '../nutrition/services/food_presentation_localizer.dart';
import '../nutrition/services/meal_image_analysis_service.dart';
import '../nutrition/services/meal_voice_candidate.dart';
import '../nutrition/services/meal_voice_input_service.dart';
import '../nutrition/services/nutrition_picker_search_models.dart';
import '../nutrition/services/bil_speech_to_text.dart';
import '../connected_health/food_name_health_sync_policy.dart';
import '../global_platform/core/global_platform_core.dart';
import '../global_platform/runtime/global_product_composition_root.dart';
import 'daily_log_capture_providers.dart';
import 'domain/daily_exercise_notes_codec.dart';
import 'domain/diary_day_policy.dart';
import 'domain/diary_meal_slot.dart';
import 'domain/food_log_meal_selector.dart';
import 'providers/daily_log_provider.dart';
import 'providers/diary_meal_slots_provider.dart';
import 'providers/diary_capture_day.dart';
import 'food_log_page.dart';
import 'presentation/daily_log_summary_widgets.dart';
import 'presentation/daily_log_input_sections.dart';
import 'presentation/daily_log_meals_list.dart';
import 'presentation/daily_log_today_sections.dart';
import 'presentation/daily_log_secondary_arrow.dart';
import 'presentation/quick_macro_entry_dialog.dart';
import 'presentation/diary_food_search_status.dart';
import 'presentation/food_camera_permission.dart';
import 'presentation/meal_item_evidence_presenter.dart';
import 'presentation/saved_meal_confirmation.dart';

part 'daily_log_page_actions.dart';
part 'daily_log_meal_entry.dart';
part 'daily_log_meal_search.dart';
part 'daily_log_meal_selection.dart';
part 'daily_log_mutation_actions.dart';
part 'daily_log_capture_actions.dart';
part 'daily_log_copy.dart';
part 'daily_log_meal_entry_components.dart';
part 'daily_log_navigation_actions.dart';
part 'daily_log_loading.dart';
part 'daily_log_diary_status.dart';
part 'daily_log_page_layout.dart';
part 'daily_log_nutrition_fact_controls.dart';
part 'daily_log_meal_search_copy.dart';

typedef _MealPreviewFeedback = ({
  PopupRoute<dynamic> route,
  int generation,
  Object diaryVisit,
  String foodId,
  Object token,
  bool unavailable,
});

class DailyLogPage extends ConsumerStatefulWidget {
  const DailyLogPage({
    super.key,
    this.initialMealType,
    this.focusMealEntry = false,
    this.initialAction,
    this.directPhotoCapture = false,
    this.returnPath,
  });

  final String? initialMealType;
  final bool focusMealEntry;
  final String? initialAction;
  final bool directPhotoCapture;
  final String? returnPath;

  @override
  ConsumerState<DailyLogPage> createState() => _DailyLogPageState();
}

class _DailyLogPageState extends ConsumerState<DailyLogPage>
    with WidgetsBindingObserver {
  final notes = TextEditingController();
  final exerciseNotes = TextEditingController();
  DateTime? exerciseNotesDraftDate;
  final quantity = TextEditingController(text: '100');
  final foodSearch = SearchController();
  final foodResultScroll = ScrollController(keepScrollOffset: false);
  double selectedResultOffset = 0;
  ({String query, double offset})? pendingResultReturn;
  final voiceDraft = MealVoiceSearchDraft();
  int? selectedVoiceDraftRevision;
  bool mealSearchOpenScheduled = false;
  bool preferredFoodSearchOpening = false;
  int mealSearchGeneration = 0;
  List<NutritionPickerSearchRow> _mealSearchVisible = const [];
  FoodRuntimeSearchAuthority? _mealResultsAuthority;
  final _mealPreviewFeedback = ValueNotifier<_MealPreviewFeedback?>(null);

  static const FoodSearchAssistance _searchAssistance = FoodSearchAssistance();
  final scrollController = ScrollController();
  double? diaryReturnOffset;
  final mealEntryKey = GlobalKey();
  final exerciseSectionKey = GlobalKey();
  bool mealFocusApplied = false;
  bool initialActionApplied = false;
  String? initialActionInFlight;
  bool logSaving = false;
  bool mealSaving = false;
  bool quickMacroEntryOpen = false;
  bool mealImageBusy = false;
  bool mealPhraseBusy = false;
  bool mealSearchActive = false;
  Food? selectedFood;
  Object? selectedFoodVisit;
  int? expandedNutritionFactsFoodId;
  String mealType = 'breakfast';
  String mealQuantityUnit = 'g';
  DocumentedFoodCountServing? selectedFoodCountServing;
  Object? countServingLookup;
  SavedMealConfirmation? savedMealReceipt;
  Timer? savedMealReceiptTimer;
  var savedMealReceiptSequence = 0;
  late DateTime _calendarToday;
  Timer? _calendarBoundary;
  bool _calendarTrackingActive = true;

  void _updateState(VoidCallback update) => setState(update);

  void _showSavedMealReceipt({
    required DateTime date,
    required String mealType,
    required List<SavedMealFoodSummary> items,
  }) {
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent == false ||
        items.isEmpty) {
      return;
    }
    savedMealReceiptTimer?.cancel();
    final sequence = ++savedMealReceiptSequence;
    setState(() {
      savedMealReceipt = SavedMealConfirmation(
        meal: _mealCopy(mealType),
        date: intl.DateFormat.yMMMd(_mealLocale).format(date),
        items: List<SavedMealFoodSummary>.unmodifiable(items),
      );
    });
    savedMealReceiptTimer = Timer(const Duration(seconds: 8), () {
      if (!mounted || sequence != savedMealReceiptSequence) return;
      savedMealReceiptTimer = null;
      setState(() => savedMealReceipt = null);
    });
  }

  void _clearSavedMealReceipt() {
    savedMealReceiptSequence++;
    savedMealReceiptTimer?.cancel();
    savedMealReceiptTimer = null;
    if (savedMealReceipt == null) return;
    setState(() => savedMealReceipt = null);
  }

  SavedMealFoodSummary _savedFoodSummary(
    Food food, {
    required String portion,
    required MealItem? item,
    String? sourceLabel,
  }) {
    final localeTag = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    return SavedMealFoodSummary.fromMealItem(
      item: item,
      name: FoodPresentationLocalizer.foodName(
        name: food.name,
        arabicName: food.arabicName,
        localeTag: localeTag,
        isCustom: food.isCustom,
        source: food.source,
      ),
      portion: portion,
      sourceLabel: sourceLabel,
    );
  }

  SavedMealFoodSummary _geminiEstimateSummary(
    ReviewedGeminiVisionEstimate item,
    MealItem? savedItem,
  ) {
    final estimate = item.estimate;
    final localeTag = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    return SavedMealFoodSummary.fromMealItem(
      item: savedItem,
      name: estimate.name,
      portion:
          '${formatNutritionPortionInput(item.amount)} ${FoodPresentationLocalizer.servingUnit(item.unit, localeTag)}',
      sourceLabel: nutritionEntryText(
        context,
        'Photo estimate',
        'تقدير الصورة',
      ),
    );
  }

  void _scheduleCalendarBoundary(DiaryDayAssignment day) {
    _calendarBoundary?.cancel();
    final delay = day.nextBoundaryInstant.difference(day.eventInstant);
    if (_calendarTrackingActive && delay > Duration.zero) {
      _calendarBoundary = Timer(delay, _refreshCalendarToday);
    }
  }

  void _refreshCalendarToday() {
    if (!mounted || !_calendarTrackingActive) return;
    final day = ref.read(currentDiaryDayResolverProvider)();
    final today = DateUtils.dateOnly(day.localDisplayDate);
    // The highlighted day can change without changing the active diary visit.
    if (!DateUtils.isSameDay(_calendarToday, today)) {
      setState(() => _calendarToday = today);
    }
    _scheduleCalendarBoundary(day);
  }

  @override
  void initState() {
    super.initState();
    final day = ref.read(currentDiaryDayResolverProvider)();
    _calendarToday = DateUtils.dateOnly(day.localDisplayDate);
    _scheduleCalendarBoundary(day);
    ref.listenManual(
      currentDiaryDayResolverProvider,
      (_, _) => _refreshCalendarToday(),
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      ref.read(activeMobileCatalogResolverProvider).prepareBundledCore(),
    );
    foodSearch.addListener(() => voiceDraft.queryChanged(foodSearch.text));
    _initializeEntryCapture();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _calendarTrackingActive = true;
        _refreshCalendarToday();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _calendarTrackingActive = false;
        _calendarBoundary?.cancel();
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void didUpdateWidget(covariant DailyLogPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateEntryCapture(oldWidget);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _calendarBoundary?.cancel();
    savedMealReceiptTimer?.cancel();
    notes.dispose();
    exerciseNotes.dispose();
    quantity.dispose();
    foodSearch.dispose();
    foodResultScroll.dispose();
    _mealPreviewFeedback.dispose();
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _buildDiaryPage(context);
}
