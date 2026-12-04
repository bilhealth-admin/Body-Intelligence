part of 'recipe_library_page.dart';

DietaryPreferences? _resolvedRecipePreferences(
  AsyncValue<DietaryPreferences> value,
) => value.isLoading || value.hasError ? null : value.asData?.value;

class _RecipeLibraryDetailVisit extends ConsumerStatefulWidget {
  const _RecipeLibraryDetailVisit({
    required this.owner,
    required this.ownerVisit,
    required this.load,
    required this.image,
    required this.favorite,
    required this.onToggleFavorite,
    this.diaryDate,
    this.diaryMealType,
    this.diaryEntry,
  });
  final String? owner;
  final int ownerVisit;
  final Future<RecipeCatalogDetail> Function() load;
  final Future<WellnessMediaCacheResult>? Function() image;
  final DateTime? diaryDate;
  final String? diaryMealType;
  final DiaryRecipeLibraryEntry? diaryEntry;
  final bool favorite;
  final Future<bool?> Function() onToggleFavorite;

  @override
  ConsumerState<_RecipeLibraryDetailVisit> createState() =>
      _RecipeLibraryDetailVisitState();
}

class _RecipeLibraryDetailVisitState
    extends ConsumerState<_RecipeLibraryDetailVisit> {
  late final Future<RecipeCatalogDetail>? _detail;
  late final Future<WellnessMediaCacheResult>? _image;
  bool _portionReviewOpen = false;
  bool _favoriting = false;
  late bool _favorite = widget.favorite;

  @override
  void initState() {
    super.initState();
    final current =
        ref.read(verifiedEntitlementOwnerIdProvider) == widget.owner &&
        ref.read(verifiedEntitlementOwnerVisitProvider) == widget.ownerVisit;
    _detail = current ? Future<RecipeCatalogDetail>.sync(widget.load) : null;
    _image = current ? widget.image() : null;
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(verifiedEntitlementOwnerIdProvider);
    final visit = ref.watch(verifiedEntitlementOwnerVisitProvider);
    final current = owner == widget.owner && visit == widget.ownerVisit;
    final dietary = ref.watch(dietaryPreferencesProvider);
    final preferences = _resolvedRecipePreferences(dietary);
    final canReadGoals =
        current &&
        owner != null &&
        ref.watch(preferencesRepositoryProvider).localOwnerId == owner;
    final goalSchedule = canReadGoals
        ? ref.watch(nutritionGoalScheduleProvider)
        : null;
    final explicitDay = widget.diaryDate;
    final policy = explicitDay == null && canReadGoals
        ? ref.watch(diaryDayPolicyProvider).asData?.value
        : null;
    final day =
        explicitDay ??
        policy
            ?.resolve(occurredAt: ref.watch(dailyLogCalendarClockProvider)())
            .localDisplayDate;
    final dailyGoal =
        day != null &&
            goalSchedule != null &&
            !goalSchedule.isLoading &&
            !goalSchedule.hasError &&
            goalSchedule.asData != null
        ? resolveDailyNutritionGoal(
            schedule: goalSchedule.requireValue,
            date: day,
            defaultGoal: ref.watch(defaultNutritionGoalTargetProvider),
          )
        : null;
    return FutureBuilder<RecipeCatalogDetail>(
      future: _detail,
      builder: (context, snapshot) {
        if (current &&
            !dietary.hasError &&
            (dietary.isLoading ||
                snapshot.connectionState != ConnectionState.done)) {
          return _RecipeDetailStatusPage(
            child: const BilFeatureWelcomeStatus(),
          );
        }
        if (!current ||
            snapshot.hasError ||
            !snapshot.hasData ||
            preferences == null ||
            !snapshot.requireData.dietaryEvidence.allows(preferences)) {
          return _RecipeDetailStatusPage(
            child: Text(
              wellnessCopy(
                context,
                'Recipe details are unavailable.',
                'تفاصيل الوصفة غير متاحة.',
              ),
            ),
          );
        }
        final detail = snapshot.requireData;
        bool canReview() {
          if (!mounted ||
              widget.diaryEntry?.isCurrent() == false ||
              ref.read(verifiedEntitlementOwnerIdProvider) != widget.owner ||
              ref.read(verifiedEntitlementOwnerVisitProvider) !=
                  widget.ownerVisit) {
            return false;
          }
          final subscription = ref.read(verifiedSubscriptionAccessProvider);
          final live = _resolvedRecipePreferences(
            ref.read(dietaryPreferencesProvider),
          );
          return !subscription.isLoading &&
              verifiedSubscriptionAllowsFeature(
                subscription.asData?.value,
                PremiumGateFeature.recipeLibrary,
              ) &&
              live != null &&
              detail.dietaryEvidence.allows(live);
        }

        return _RecipeDetails(
          detail: detail,
          imageResult: _image,
          canReview: canReview,
          dailyGoal: day == null || dailyGoal == null
              ? null
              : (date: day, target: dailyGoal),
          favorite: _favorite,
          onFavorite: _favoriting
              ? null
              : () async {
                  if (_favoriting || !canReview()) return;
                  setState(() => _favoriting = true);
                  try {
                    final result = await widget.onToggleFavorite();
                    if (result != null && canReview()) {
                      setState(() => _favorite = result);
                    }
                  } finally {
                    if (mounted) setState(() => _favoriting = false);
                  }
                },
          onReviewPortion: (draft) async {
            if (_portionReviewOpen || !canReview()) return;
            _portionReviewOpen = true;
            try {
              final date =
                  widget.diaryDate ?? await captureDiaryProposalDay(context);
              if (date == null || !canReview() || !context.mounted) return;
              final supported = nutritionMealTypes.where(
                detail.summary.mealTypes.contains,
              );
              final route = MaterialPageRoute<bool>(
                builder: (_) => RecipeDiaryConfirmationPage.catalog(
                  recipe: draft,
                  initialDate: date,
                  initialMealType:
                      widget.diaryMealType ?? supported.firstOrNull ?? 'lunch',
                  canUseCatalogRecipe: canReview,
                ),
              );
              final confirmed = await Navigator.of(context).push(route);
              await route.completed;
              if (widget.diaryEntry != null &&
                  confirmed == true &&
                  context.mounted &&
                  ModalRoute.of(context)?.isCurrent == true) {
                Navigator.of(context).pop(true);
              }
            } finally {
              _portionReviewOpen = false;
            }
          },
        );
      },
    );
  }
}
