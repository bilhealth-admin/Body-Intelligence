part of 'app_router.dart';

DiaryWorkoutEntry? _diaryWorkoutEntry(Object? extra) =>
    extra is DiaryWorkoutEntry ? extra : null;

List<RouteBase> _wellnessRoutes() => <RouteBase>[
  GoRoute(
    path: '/smart-plan',
    builder: (_, state) => state.uri.queryParameters['privacy'] == '1'
        ? const BilSmartPlanPage(privacyOnly: true)
        : PremiumRouteGlassGate(
            feature: PremiumGateFeature.personalPlan,
            child: BilSmartPlanPage(
              toolRequest: state.extra is BilSmartPlanToolRequest
                  ? state.extra! as BilSmartPlanToolRequest
                  : null,
            ),
          ),
  ),
  GoRoute(
    path: '/wellness-library',
    builder: (_, _) => const WellnessLibraryPage(),
  ),
  GoRoute(
    path: '/wellness/sleep',
    pageBuilder: (_, state) {
      final extra = state.extra;
      final diaryDay = extra is DiaryRouteDay ? extra : null;
      return bilNoTransitionPage(
        state: state,
        child: PremiumRouteGlassGate(
          feature: PremiumGateFeature.sleep,
          child: BilFeatureEntrySplashGate(
            kind: BilFeatureEntryKind.sleep,
            child: SleepTrackerPage(
              key: ObjectKey(diaryDay),
              diaryDay: diaryDay,
            ),
          ),
        ),
      );
    },
  ),
  GoRoute(
    path: '/wellness/workouts',
    pageBuilder: (_, state) => bilNoTransitionPage(
      state: state,
      child: BilFeatureEntrySplashGate(
        kind: BilFeatureEntryKind.videos,
        child: BilWorkoutRoutinesPage(
          initialItemId: state.uri.queryParameters['item'],
          diaryEntry: _diaryWorkoutEntry(state.extra),
        ),
      ),
    ),
  ),
  GoRoute(
    path: '/wellness/workouts/routines',
    pageBuilder: (_, state) => bilNoTransitionPage(
      state: state,
      child: BilFeatureEntrySplashGate(
        kind: BilFeatureEntryKind.videos,
        child: BilWorkoutRoutinesPage(
          initialItemId: state.uri.queryParameters['item'],
          diaryEntry: _diaryWorkoutEntry(state.extra),
          // A forged cold/warm deep link must not impersonate a live session.
          returnToCallerAfterInitialItem:
              state.uri.queryParameters['returnToSession'] == '1' &&
              state.extra == true,
        ),
      ),
    ),
  ),
  GoRoute(
    path: '/wellness/workouts/log',
    builder: (_, state) => WorkoutLibraryPage(
      initialCategory: state.uri.queryParameters['category'],
      diaryEntry: _diaryWorkoutEntry(state.extra),
    ),
  ),
  GoRoute(
    path: '/wellness/fasting',
    builder: (_, _) => const PremiumRouteGlassGate(
      feature: PremiumGateFeature.fasting,
      child: FastingTimerPage(),
    ),
  ),
  GoRoute(
    path: '/wellness/recipes',
    pageBuilder: (_, state) {
      final entry = state.extra;
      return bilNoTransitionPage(
        state: state,
        child: BilFeatureEntrySplashGate(
          kind: BilFeatureEntryKind.recipes,
          child: RecipeLibraryPage(
            diaryEntry: entry is DiaryRecipeLibraryEntry ? entry : null,
            initialRecipeId: state.uri.queryParameters['recipe'],
            initialDiaryDate: DateTime.tryParse(
              state.uri.queryParameters['date'] ?? '',
            ),
            initialDiaryMealType: state.uri.queryParameters['meal'],
          ),
        ),
      );
    },
  ),
  GoRoute(
    path: RecipeShareLink.pagePath,
    builder: (_, state) {
      final link = state.extra;
      if (RecipeShareConfiguration.current == null ||
          link is! RecipeShareLink) {
        return const InvalidRoutePage();
      }
      return RecipeSharePreviewPage(key: ObjectKey(link), link: link);
    },
  ),
  GoRoute(
    path: '/nutrition/recipes/import',
    builder: (_, state) => PremiumRouteGlassGate(
      feature: PremiumGateFeature.recipeImport,
      child: TrustedRecipeImportPage(
        recipeId: state.uri.queryParameters['recipeId'],
      ),
    ),
  ),
  GoRoute(
    path: '/meal-planner',
    builder: (_, state) => PremiumRouteGlassGate(
      feature: PremiumGateFeature.mealPlanner,
      child: MealPlannerPage(
        proposalRecipeId: state.uri.queryParameters['recipeId'],
        proposalDayKey: state.uri.queryParameters['date'],
      ),
    ),
  ),
  GoRoute(
    path: '/wellness/content-packs',
    builder: (_, _) => const PremiumRouteGlassGate(
      feature: PremiumGateFeature.contentPacks,
      child: WellnessContentPacksPage(),
    ),
  ),
];
