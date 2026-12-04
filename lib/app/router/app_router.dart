import 'dart:async';

import 'bil_primary_navigation.dart';
import '../../features/smart_plan/services/bil_smart_plan_coach.dart';
import 'bil_navigation_focus_observer.dart';
import '../../features/commerce/presentation/app_purchase_presentation_routes.dart';
import 'package:flutter/widgets.dart'
    show BuildContext, ObjectKey, VoidCallback, Widget, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../analytics/bil_launch_deep_link.dart';
import '../environment/app_environment.dart';
import '../../data/database/date_keys.dart';
import '../../features/analytics/analytics_page.dart';
import '../../features/analytics/nutrition_analytics_page.dart';
import '../../features/ads/advertising_privacy_page.dart';
import '../../features/analytics/weekly_report_page.dart';
import '../../features/settings/language_settings_page.dart';
import '../../features/auth/email_auth_challenge.dart';
import '../../features/auth/login_page.dart';
import '../../features/auth/register_page.dart';
import '../../features/auth/verify_email_page.dart';
import '../../features/auth/account_gateway_page.dart';
import '../../features/auth/account_data_conflict_page.dart';
import '../../features/auth/auth_callback_page.dart';
import '../../features/auth/bil_auth_callback_controller.dart';
import '../../features/auth/reset_password_page.dart';
import '../../features/daily_log/daily_log_page.dart';
import '../../features/daily_log/food_log_page.dart';
import '../../features/daily_log/quick_add_meal_camera_page.dart';
import '../../features/daily_log/daily_body_context_page.dart';
import '../../features/daily_log/daily_water_page.dart';
import '../../features/daily_log/presentation/diary_route_day_scope.dart';
import '../../features/daily_check_in/daily_check_in_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/dashboard/domain/dashboard_decision_explanation.dart';
import '../../features/dashboard/presentation/dashboard_decision_explanation_page.dart';
import '../../features/dashboard/presentation/dashboard_preferences_page.dart';
import '../../features/history/history_page.dart';
import '../../features/history/progress_page.dart';
import '../../features/intelligence_center/presentation/intelligence_center_page.dart';
import '../../features/intelligence_center/presentation/ai_coach_settings_page.dart';
import '../../features/experiments/experiments_page.dart';
import '../../features/challenges/challenges_page.dart';
import '../../features/connected_health/connected_health_page.dart';
import '../../features/connected_health/partner_capabilities_page.dart';
import '../../features/connected_health/steps_settings_page.dart';
import '../../features/connected_health/steps_history_page.dart';
import '../../features/connected_health/connected_health_signal_detail_page.dart';
import '../../features/exercise_calorie_controls/presentation/exercise_calorie_settings_page.dart';
import '../../features/commerce/presentation/bil_store_plans_page.dart';
import '../../features/commerce/presentation/premium_route_glass_gate.dart';
import '../../features/commerce/presentation/premium_logging_intro_page.dart';
import '../../features/community/presentation/community_hub_page.dart';
import '../../features/community/activity_rewards/community_post_receipt_page.dart';
import '../../features/community/presentation/community_entry_gate.dart';
import '../../features/community/channels/presentation/community_channels_route.dart';
import '../../features/community/presentation/community_surface.dart';
import '../../features/community/presentation/community_bil_code_page.dart';
import '../../features/community/presentation/community_people_page.dart';
import '../../features/community/presentation/community_connections_page.dart';
import '../../features/community/presentation/community_profile_page.dart';
import '../../features/community/presentation/community_safety_page.dart';
import '../../features/community/presentation/community_messages_page.dart';
import '../../features/community/presentation/community_notifications_page.dart';
import '../../features/community/presentation/community_invite_landing_page.dart';
import '../../features/community/presentation/community_rewards_page.dart';
import '../../features/life_context/life_context_page.dart';
import '../../features/life_context/decision_memory_page.dart';
import '../../features/nutrition/food_page.dart';
import '../../features/nutrition/presentation/catalog_packs_page.dart';
import '../../features/nutrition/presentation/meal_image_guide_page.dart';
import '../../features/nutrition/presentation/meals_recipes_foods_page.dart';
import '../../features/recipe_import/presentation/trusted_recipe_import_page.dart';
import '../../features/nutrition_plans/presentation/nutrition_pathways_page.dart';
import '../../features/nutrition_plans/presentation/diet_plan_editor_page.dart';
import '../../features/nutrition_plans/presentation/nutrition_pathway_access_gate.dart';
import '../../features/meal_planner/presentation/meal_planner_page.dart';
import '../../features/notifications/presentation/notification_settings_page.dart';
import '../../features/notifications/domain/community_deep_link.dart';
import '../../features/smart_plan/presentation/bil_smart_plan_page.dart';
import '../../features/wellness/presentation/wellness_library_page.dart';
import '../../features/wellness/presentation/wellness_content_packs_page.dart';
import '../../features/wellness/presentation/bil_workout_routines_page.dart';
import '../../features/wellness/presentation/wellness_tools_pages.dart';
import '../../features/wellness/presentation/recipe_library_page.dart';
import '../../features/onboarding/onboarding_page.dart';
import '../../features/settings/location_settings_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/settings/trust_support_page.dart';
import '../../features/settings/health_information_sources_page.dart';
import '../../features/settings/help_center_page.dart';
import '../../features/settings/account_deletion_page.dart';
import '../../features/settings/account_email_page.dart';
import '../../features/settings/account_password_page.dart';
import '../../features/settings/account_connection_settings_page.dart';
import '../../features/settings/legal_document_page.dart';
import '../../features/settings/diary_day_settings_page.dart';
import '../../features/settings/reference_preferences_pages.dart';
import '../../features/settings/reference_settings_home_page.dart';
import '../../features/settings/reference_goals_page.dart';
import '../../features/settings/nutrition_goal_schedule_page.dart';
import '../../features/settings/premium_meal_features_page.dart';
import '../../features/settings/sharing_privacy_settings_page.dart';
import '../../features/settings/local_export_range_page.dart';
import '../../features/settings/progress_history_transfer_page.dart';
import '../../features/share_studio/share_studio_page.dart';
import '../../features/profile/plan_page.dart';
import '../../features/profile/plan_navigation_contract.dart';
import '../../features/profile/premium_profile_page.dart';
import '../../features/profile/profile_settings_page.dart';
import '../../features/profile/profile_summary_page.dart';
import '../../features/weight/presentation/progress_photos_page.dart';
import '../../features/startup/startup_page.dart';
import '../../features/community/services/community_owner_operation.dart';
import '../../features/notifications/services/community_push_tap_authority.dart';
import '../../features/notifications/presentation/community_push_tap_feedback.dart';
import '../../features/recipe_import/domain/recipe_share_link.dart';
import '../../features/recipe_import/presentation/recipe_share_preview_page.dart';
import '../../features/security/app_lock/app_lock_controller.dart';
import '../../shared/widgets/bil_feature_entry_splash.dart';
import 'bil_community_notification_startup_gate.dart';
import 'bil_external_route_navigator.dart';
import 'invalid_route_page.dart';
import 'responsive_app_shell.dart';

part 'app_route_redirect.dart';
part 'app_wellness_routes.dart';
part 'app_community_routes.dart';
part 'app_diary_route.dart';
part 'app_external_routes.dart';

class AppRouter {
  static Future<bool> Function()? nativeAuthCallbackRetry;

  static VoidCallback bindExternalContentGate(
    void Function(VoidCallback) gate,
  ) => _AppExternalRoutes.bindExternalContentGate(gate);

  /// Notification taps and allow-listed app links preserve a usable return
  /// journey; authentication callbacks retain their separate security flow.
  static void openExternalRoute(String route) {
    void open() => BilExternalRouteNavigator(router).open(route);
    _AppExternalRoutes._openExternalContent(open);
  }

  static void openNotificationRoute(String route) =>
      _AppExternalRoutes.openNotificationRoute(route);

  static void openVerifiedCommunityNotification(String outboxId) =>
      _AppExternalRoutes.openVerifiedCommunityNotification(outboxId);

  static void openRecipeShare(RecipeShareLink link) =>
      _AppExternalRoutes.openRecipeShare(link);

  /// A billing surface is an overlay journey, not a destination that should
  /// grow the back stack. StoreKit may return control to Flutter more than
  /// once for a single cancelled transaction, so a second request for the
  /// already-visible Plans route must be ignored.
  static bool blocksDuplicatePlansNavigation(Uri current, Uri next) =>
      current.path == '/plans' && next.path == '/plans';

  static final router = GoRouter(
    navigatorKey: bilAppNavigatorKey,
    observers: [
      bilStorePresentationRouteObserver,
      bilRootNavigationFocusObserver,
      // Shell pushes can create another live shell Navigator. Attach each
      // shared observer only to the root; go_router forwards child events
      // through its per-Navigator observer bridge.
      bilShellNavigationFocusObserver,
    ],
    initialLocation: '/startup',
    errorBuilder: (_, _) => const InvalidRoutePage(),
    onEnter: (_, currentState, nextState, _) {
      if (blocksDuplicatePlansNavigation(currentState.uri, nextState.uri)) {
        return const Block.stop();
      }
      return const Allow();
    },
    redirect: (_, state) => _redirectAppRoute(state.uri),
    routes: [
      GoRoute(
        path: '/startup',
        pageBuilder: (_, state) => bilNoTransitionPage(
          state: state,
          child: StartupPage(
            initialAuthSession: state.extra is Session
                ? state.extra! as Session
                : null,
            onStartupRedirect: _AppExternalRoutes
                ._communityNotificationGate
                .approveStartupDestination,
          ),
        ),
      ),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(
        path: '/reviewer-login',
        builder: (_, _) => const StoreReviewerLoginPage(),
      ),
      GoRoute(
        path: '/auth-callback',
        builder: (_, state) => AuthCallbackPage(
          initiallyFailed: state.uri.queryParameters['failed'] == '1',
          onRetry: nativeAuthCallbackRetry,
        ),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (_, state) => ResetPasswordPage(
          initiallyFailed: state.uri.queryParameters['failed'] == '1',
          initiallyVerified: state.uri.queryParameters['verified'] == '1',
          onRetry: nativeAuthCallbackRetry,
        ),
      ),
      GoRoute(path: '/register', builder: (_, _) => const RegisterPage()),
      GoRoute(
        path: '/verify-email',
        redirect: (_, state) =>
            state.extra is BilEmailChallenge ? null : '/login',
        builder: (_, state) {
          final challenge = state.extra! as BilEmailChallenge;
          return VerifyEmailPage(
            email: challenge.email,
            challengeKind: challenge.kind,
          );
        },
      ),
      GoRoute(
        path: '/account-gateway',
        builder: (_, _) => const AccountGatewayPage(),
      ),
      GoRoute(
        path: '/account-data-conflict',
        builder: (_, _) => const AccountDataConflictPage(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, state) => OnboardingPage(
          reviewMode: state.uri.queryParameters['mode'] == 'review',
        ),
      ),
      GoRoute(
        path: '/daily-check-in',
        builder: (_, _) => const DailyCheckInPage(),
      ),
      GoRoute(path: '/context', builder: (_, _) => const LifeContextPage()),
      GoRoute(
        path: '/decision-memory',
        builder: (_, _) => const PremiumRouteGlassGate(
          feature: PremiumGateFeature.decisionMemory,
          child: DecisionMemoryPage(),
        ),
      ),
      GoRoute(
        path: '/plan',
        builder: (_, state) => PremiumRouteGlassGate(
          feature: PremiumGateFeature.personalPlan,
          child: PlanPage(
            pathwayId: state.uri.queryParameters['pathway'],
            origin: PlanPageOrigin.fromQuery(
              state.uri.queryParameters['origin'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/experiments',
        builder: (_, _) => const PremiumRouteGlassGate(
          feature: PremiumGateFeature.experiments,
          child: ExperimentsPage(),
        ),
      ),
      GoRoute(
        path: '/share-studio',
        builder: (_, _) => const ShareStudioPage(),
      ),
      GoRoute(path: '/challenges', builder: (_, _) => const ChallengesPage()),
      GoRoute(
        path: '/profile-summary',
        builder: (_, _) => const ProfileSummaryPage(),
      ),
      GoRoute(
        path: '/profile-settings',
        builder: (_, state) => PremiumProfilePage(
          resumeRecoveredPhoto:
              state.uri.queryParameters['resume'] == 'android-image-picker',
        ),
      ),
      GoRoute(
        path: '/advanced-body-measurements',
        builder: (_, _) => const PremiumRouteGlassGate(
          feature: PremiumGateFeature.bodyMeasurements,
          child: ProfileSettingsPage(),
        ),
      ),
      GoRoute(
        path: '/connected-health',
        builder: (_, _) => const ConnectedHealthPage(),
      ),
      GoRoute(
        path: '/connected-health/steps',
        builder: (_, _) => const StepsSettingsPage(),
      ),
      GoRoute(
        path: '/connected-health/steps/history',
        builder: (_, _) => const StepsHistoryPage(),
      ),
      GoRoute(
        path: '/connected-health/heart',
        builder: (_, _) => const ConnectedHealthSignalDetailPage(
          keys: ['heartRate', 'restingHeartRate'],
          title: 'Heart rate',
          unitFallback: 'bpm',
        ),
      ),
      GoRoute(
        path: '/connected-health/sleep',
        builder: (_, _) => const ConnectedHealthSignalDetailPage(
          keys: ['sleep'],
          title: 'Sleep',
          unitFallback: 'h',
        ),
      ),
      GoRoute(
        path: '/connected-health/active-energy',
        builder: (_, _) => const ConnectedHealthSignalDetailPage(
          keys: ['activeEnergy'],
          title: 'Active energy',
          unitFallback: 'kcal',
        ),
      ),
      GoRoute(
        path: '/connected-health/capabilities',
        builder: (_, _) => const PartnerCapabilitiesPage(),
      ),
      GoRoute(
        path: '/plans',
        builder: (_, state) =>
            BilStorePlansPage(initialFocus: state.uri.queryParameters['focus']),
      ),
      GoRoute(
        path: '/premium-logging-intro',
        builder: (_, _) => const PremiumLoggingIntroPage(),
      ),
      GoRoute(
        path: '/nutrition-plans',
        pageBuilder: (_, state) => bilNoTransitionPage(
          state: state,
          child: BilFeatureEntrySplashGate(
            kind: BilFeatureEntryKind.diet,
            child: NutritionPathwaysPage(),
          ),
        ),
      ),
      GoRoute(
        path: '/nutrition-plans/:pathwayId',
        builder: (_, state) {
          final pathwayId = state.pathParameters['pathwayId']!;
          return NutritionPathwayAccessGate(
            pathwayId: pathwayId,
            child: DietPlanEditorPage(pathwayId: pathwayId),
          );
        },
      ),
      GoRoute(
        path: '/weekly-report',
        builder: (_, _) => const PremiumRouteGlassGate(
          feature: PremiumGateFeature.weeklyReport,
          child: WeeklyReportPage(),
        ),
      ),
      GoRoute(
        path: '/analytics/nutrition',
        builder: (_, state) => PremiumRouteGlassGate(
          feature: PremiumGateFeature.nutritionAnalytics,
          child: DiaryRouteDay.wrap(
            state.extra,
            NutritionAnalyticsPage(
              initialTab: switch (state.uri.queryParameters['tab']) {
                'nutrients' => 1,
                'macros' => 2,
                _ => 0,
              },
            ),
          ),
        ),
      ),
      ..._CommunityRoutes.build(),
      GoRoute(
        path: '/food-libraries',
        builder: (_, _) => const CatalogPacksPage(),
      ),
      GoRoute(
        path: '/meal-image-guide',
        builder: (_, state) => MealImageGuidePage(
          initialPage:
              int.tryParse(state.uri.queryParameters['step'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/notification-settings',
        builder: (_, _) => const NotificationSettingsPage(),
      ),
      GoRoute(
        path: '/advertising-privacy',
        builder: (_, _) => const AdvertisingPrivacyPage(),
      ),
      GoRoute(
        path: '/legal/privacy',
        builder: (_, _) =>
            const LegalDocumentPage(document: BilLegalDocument.privacy),
      ),
      GoRoute(
        path: '/legal/terms',
        builder: (_, _) =>
            const LegalDocumentPage(document: BilLegalDocument.terms),
      ),
      GoRoute(
        path: '/legal/health-disclaimer',
        builder: (_, _) => const LegalDocumentPage(
          document: BilLegalDocument.healthDisclaimer,
        ),
      ),
      ..._wellnessRoutes(),
      GoRoute(
        path: '/location-settings',
        builder: (_, _) => const LocationSettingsPage(),
      ),
      GoRoute(
        path: '/trust-support',
        builder: (_, _) => const TrustSupportPage(),
      ),
      GoRoute(
        path: '/health-information-sources',
        builder: (_, state) => HealthInformationSourcesPage(
          initialTopic: state.uri.queryParameters['topic'],
          sourceIds:
              state.uri.queryParameters['sources']
                  ?.split(',')
                  .where((value) => value.isNotEmpty)
                  .toList(growable: false) ??
              const <String>[],
        ),
      ),
      GoRoute(path: '/help', builder: (_, _) => const HelpCenterPage()),
      GoRoute(path: '/help/faq', builder: (_, _) => const HelpFaqPage()),
      GoRoute(
        path: '/help/delete-account',
        builder: (_, _) => const AccountDeletionPage(),
      ),
      GoRoute(
        path: '/settings/analytics',
        builder: (_, _) => const AnalyticsPage(showSettingsBack: true),
      ),
      GoRoute(
        path: '/settings/diary',
        builder: (_, _) => const ReferenceDiarySettingsPage(),
      ),
      GoRoute(
        path: '/settings/diary/day-start',
        builder: (_, _) => const DiaryDaySettingsPage(),
      ),
      GoRoute(
        path: '/settings/diary/search-tab',
        builder: (_, _) => const ReferenceDiarySearchTabPage(),
      ),
      GoRoute(
        path: '/settings/diary/sharing',
        builder: (_, _) => const ReferenceDiarySharingPage(),
      ),
      GoRoute(
        path: '/settings/diary/meal-names',
        builder: (_, _) => const ReferenceMealNamesPage(),
      ),
      GoRoute(
        path: '/settings/email',
        builder: (_, _) => const ReferenceEmailSettingsPage(),
      ),
      GoRoute(
        path: '/settings/account-email',
        builder: (_, _) => const AccountEmailPage(),
      ),
      GoRoute(
        path: '/settings/account-password',
        builder: (_, _) => const AccountPasswordPage(),
      ),
      if (AppEnvironment.facebookLoginEnabled)
        GoRoute(
          path: '/settings/account-connections/facebook',
          builder: (_, _) => const AccountConnectionSettingsPage(
            provider: AccountConnectionProvider.facebook,
          ),
        ),
      GoRoute(
        path: '/settings/account-connections/google',
        builder: (_, _) => const AccountConnectionSettingsPage(
          provider: AccountConnectionProvider.google,
        ),
      ),
      GoRoute(
        path: '/settings/units',
        builder: (_, _) => const ReferenceUnitPreferencesPage(),
      ),
      GoRoute(
        path: '/settings/appearance',
        builder: (_, _) => const ReferenceAppearancePage(),
      ),
      GoRoute(path: '/goals', builder: (_, _) => const ReferenceGoalsPage()),
      GoRoute(
        path: '/settings/nutrition-goals',
        builder: (_, _) => const PremiumRouteGlassGate(
          feature: PremiumGateFeature.personalPlan,
          child: ReferenceNutritionGoalsPage(),
        ),
      ),
      GoRoute(
        path: '/settings/nutrition-goal-schedule',
        builder: (_, state) {
          final day = state.uri.queryParameters['date'];
          final date = DateTime.tryParse(day ?? '');
          return NutritionGoalSchedulePage(
            initialMeal: state.uri.queryParameters['meal'],
            initialDate: date != null && dayKeyFor(date) == day ? date : null,
          );
        },
      ),
      GoRoute(
        path: '/settings/nutrition-meal-calorie-goals',
        builder: (_, state) => MealCalorieGoalsPage(
          initialMeal: state.uri.queryParameters['meal'],
        ),
      ),
      GoRoute(
        path: '/settings/diary/macro-display',
        builder: (_, _) => const MealMacroDisplayPage(),
      ),
      GoRoute(
        path: '/settings/exercise-calories',
        builder: (_, _) => const VerifiedPremiumFeatureGate(
          title: 'Exercise calories',
          child: ExerciseCalorieSettingsPage(),
        ),
      ),
      GoRoute(
        path: '/settings/preferences',
        builder: (_, _) => const ReferenceSettingsHomePage(),
      ),
      GoRoute(
        path: '/settings/language',
        builder: (_, _) => const LanguageSettingsPage(),
      ),
      GoRoute(
        path: '/settings/sharing-privacy',
        builder: (_, _) => const SharingPrivacySettingsPage(),
      ),
      GoRoute(
        path: '/settings/progress-history-transfer',
        builder: (_, _) => const ProgressHistoryTransferPage(),
      ),
      GoRoute(
        path: '/settings/local-export',
        builder: (_, state) {
          DateTime? parse(String key) =>
              DateTime.tryParse(state.uri.queryParameters[key] ?? '');
          final rawDatasets = state.uri.queryParameters['datasets'];
          final datasets = rawDatasets == null || rawDatasets.trim().isEmpty
              ? null
              : rawDatasets
                    .split(',')
                    .map((value) => value.trim())
                    .where((value) => value.isNotEmpty)
                    .toSet();
          return LocalExportRangePage(
            initialFrom: parse('from'),
            initialTo: parse('to'),
            initialDatasets: datasets,
          );
        },
      ),
      ShellRoute(
        notifyRootObserver: true,
        // Startup is a full-screen gate. Entering the product must replace it
        // atomically; a platform page transition would expose the blue splash
        // beside the dashboard for a frame, especially in RTL on iOS.
        pageBuilder: (_, state, child) => bilNoTransitionPage(
          state: state,
          child: ResponsiveAppShell(currentUri: state.uri, child: child),
        ),
        routes: [
          GoRoute(
            path: '/dashboard',
            pageBuilder: (_, state) =>
                bilNoTransitionPage(state: state, child: DashboardPage()),
          ),
          GoRoute(
            path: '/dashboard/decision-explanation',
            builder: (_, state) => DashboardDecisionExplanationPage(
              explanation: state.extra is DashboardDecisionExplanation
                  ? state.extra! as DashboardDecisionExplanation
                  : null,
            ),
          ),
          GoRoute(path: '/daily-log', builder: _buildDailyLogRoute),
          GoRoute(
            path: '/quick-add/meal-camera',
            builder: (_, state) => DiaryRouteDay.wrap(
              state.extra,
              QuickAddMealCameraPage(
                returnPath: ResponsiveAppShell.safeQuickAddReturnPath(
                  state.uri.queryParameters['from'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/daily-log/body-context',
            builder: (_, state) => DiaryRouteDay.wrap(
              state.extra,
              DailyBodyContextPage(
                returnPath: ResponsiveAppShell.safeQuickAddReturnPath(
                  state.uri.queryParameters['from'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/daily-log/water',
            builder: (_, state) => DiaryRouteDay.wrap(
              state.extra,
              DailyWaterPage(
                returnPath: ResponsiveAppShell.safeQuickAddReturnPath(
                  state.uri.queryParameters['from'],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/intelligence-center',
            pageBuilder: (_, state) => bilNoTransitionPage(
              state: state,
              child: PremiumRouteGlassGate(
                feature: PremiumGateFeature.aiCoach,
                child: DiaryRouteDay.wrap(
                  state.extra,
                  CoachRepositoryVisitBoundary(
                    startWithVisionCapture:
                        state.uri.queryParameters['vision'] == 'capture',
                    initialBarcode: state.uri.queryParameters['barcode'],
                  ),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/settings/ai-coach',
            builder: (_, _) => const AiCoachSettingsPage(),
          ),
          GoRoute(
            path: '/nutrition',
            builder: (_, _) => const MealsRecipesFoodsPage(),
          ),
          GoRoute(path: '/foods', builder: (_, _) => const FoodPage()),
          GoRoute(
            path: '/history',
            builder: (_, state) {
              if (state.uri.queryParameters['view'] == 'overview') {
                final dayKey = state.uri.queryParameters['date'];
                final date = DateTime.tryParse(dayKey ?? '');
                return ProgressPage(
                  initialOverview: true,
                  initialOverviewDate: date != null && dayKeyFor(date) == dayKey
                      ? date
                      : null,
                );
              }
              final extra = state.extra;
              final metric = extra is String
                  ? ProgressMetric.values.asNameMap()[extra]
                  : null;
              return metric == null
                  ? const ProgressPage()
                  : ProgressPage(initialMetric: metric);
            },
          ),
          GoRoute(
            path: '/progress/photos',
            builder: (_, _) => const ProgressPhotosPage(),
          ),
          GoRoute(
            path: '/weight-history',
            builder: (_, state) {
              final dayKey = state.uri.queryParameters['date'];
              final date = DateTime.tryParse(dayKey ?? '');
              return HistoryPage(
                initialEntryDate: date != null && dayKeyFor(date) == dayKey
                    ? date
                    : null,
              );
            },
          ),
          GoRoute(
            path: '/analytics',
            builder: (_, _) => const AnalyticsPage(showDashboardBack: true),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (_, state) =>
                bilNoTransitionPage(state: state, child: SettingsPage()),
          ),
        ],
      ),
      GoRoute(
        path: '/dashboard/preferences',
        builder: (_, _) => const DashboardPreferencesPage(),
      ),
    ],
  );
}
