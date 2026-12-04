import 'runtime_copy_next_batch_closure.dart';
import 'runtime_copy_integration_gap.dart';
import 'runtime_copy_closure_access.dart';
import 'runtime_copy_closure_coach.dart';
import 'runtime_copy_closure_food.dart';
import 'runtime_copy_closure_review.dart';
import 'runtime_copy_next_workspace.dart';
import 'runtime_copy_coach_controls.dart';
import 'runtime_copy_coach_recovery.dart';
import 'runtime_copy_current_release.dart';
import 'runtime_copy_primary.dart';
import 'runtime_copy_secondary.dart';
import 'runtime_copy_workouts.dart';
import 'runtime_copy_small_features.dart';
import 'runtime_copy_dashboard.dart';
import 'runtime_copy_extended.dart';
import 'runtime_copy_profile.dart';
import 'runtime_copy_release_closure.dart';
import 'runtime_copy_coach.dart';
import 'runtime_copy_core_pages.dart';
import 'runtime_copy_trial.dart';
import 'runtime_copy_cuisines.dart';
import 'runtime_copy_diets.dart';
import 'runtime_copy_profile_photo.dart';
import 'runtime_copy_legal_status.dart';
import 'runtime_copy_check_in.dart';
import 'runtime_copy_body_model.dart';
import 'runtime_copy_ai_access.dart';
import 'runtime_copy_accessibility_wellness.dart';
import 'runtime_copy_cloud_sync.dart';
import 'runtime_copy_release_polish.dart';
import 'runtime_copy_release_actions.dart';
import 'runtime_copy_food_actions.dart';
import 'runtime_copy_daily_log_actions.dart';
import 'runtime_copy_fitness_watch.dart';
import 'runtime_copy_connected_health.dart';
import 'runtime_copy_platform_conversation.dart';
import 'runtime_copy_community_moderation.dart';
import 'runtime_copy_ai_safety_reports.dart';
import 'runtime_copy_community_social.dart';
import 'runtime_copy_community_reference.dart';
import 'runtime_copy_community_expansion.dart';
import 'runtime_copy_admin_notifications.dart';
import 'runtime_copy_meal_voice.dart';
import 'runtime_copy_sleep_schedule.dart';
import 'runtime_copy_coach_review.dart';
import 'runtime_copy_health_devices_review.dart';
import 'runtime_copy_health_device_status.dart';
import 'runtime_copy_health_evidence.dart';
import 'runtime_copy_experiments.dart';
import 'runtime_copy_community_review.dart';
import 'runtime_copy_recipe_editor.dart';
import 'runtime_copy_apple_ai_privacy.dart';
import 'runtime_copy_food_log.dart';
import 'runtime_copy_reference_delta.dart';
import 'runtime_copy_coach_quick_prompts.dart';
import 'runtime_copy_invalid_route.dart';
import 'runtime_copy_quality_feedback.dart';
import 'runtime_copy_smart_plan.dart';
import 'runtime_copy_smart_plan_recovery.dart';
import 'runtime_copy_smart_plan_visual.dart';

/// Reviewed runtime copy used by legacy call-sites that still pass an English
/// sentence instead of a typed key. Every entry is complete in the five
/// production languages; missing entries fail debug and release audits.
abstract final class RuntimeCopy {
  static const sodium = 'Sodium';
  static const potassium = 'Potassium';
  static const magnesium = 'Magnesium';

  static const supported = <String>{
    'ar',
    'en',
    'fr',
    'es',
    'tr',
    ...ExtendedRuntimeCopy.supported,
  };

  static const values = <String, Map<String, String>>{
    ...SmartPlanRuntimeCopy.values,
    ...RuntimeCopyPrimary.values,
    ...RuntimeCopySecondary.values,
    ...RuntimeCopyWorkouts.values,
    ...RuntimeCopySmallFeatures.values,
    ...RuntimeCopyDashboard.values,
    ...RuntimeCopyTrial.values,
    ...RuntimeCopyCuisines.values,
    ...DietRuntimeCopy.values,
    ...CorePagesRuntimeCopy.values,
    'unverified': {
      'ar': 'غير موثّق',
      'en': 'unverified',
      'fr': 'non vérifié',
      'es': 'sin verificar',
      'tr': 'doğrulanmadı',
    },
    'Add favorite': {
      'ar': 'إضافة إلى المفضلة',
      'en': 'Add favorite',
      'fr': 'Ajouter aux favoris',
      'es': 'Añadir a favoritos',
      'tr': 'Favorilere ekle',
    },
    'Unit': {
      'en': 'Unit',
      'ar': 'الوحدة',
      'fr': 'Unité',
      'es': 'Unidad',
      'tr': 'Birim',
    },
    'Videos & routines': {
      'en': 'Videos & routines',
      'ar': 'فيديوهات وروتينات',
      'fr': 'Vidéos et routines',
      'es': 'Videos y rutinas',
      'tr': 'Videolar ve rutinler',
    },
    'Restore default meal name': {
      'en': 'Restore default meal name',
      'ar': 'استعادة اسم الوجبة الافتراضي',
      'fr': 'Rétablir le nom par défaut du repas',
      'es': 'Restaurar el nombre predeterminado de la comida',
      'tr': 'Varsayılan öğün adını geri yükle',
    },
    'Nutrition': {
      'ar': 'التغذية',
      'en': 'Nutrition',
      'fr': 'Nutrition',
      'es': 'Nutrición',
      'tr': 'Beslenme',
    },
    'Meal': {
      'en': 'Meal',
      'ar': 'الوجبة',
      'es': 'Comida',
      'fr': 'Repas',
      'tr': 'Öğün',
    },
    'Could not save changes.': {
      'ar': 'تعذر حفظ التغييرات.',
      'en': 'Could not save changes.',
      'fr': 'Impossible d\'enregistrer les modifications.',
      'es': 'No se pudieron guardar los cambios.',
      'tr': 'Değişiklikler kaydedilemedi.',
    },
  };

  static String? resolve(String english, String localeTag) {
    final coachRecovery = CoachRecoveryRuntimeCopy.resolve(english, localeTag);
    if (coachRecovery != null) return coachRecovery;
    final currentRelease = CurrentReleaseRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (currentRelease != null) return currentRelease;
    final nextBatch = NextBatchClosureRuntimeCopy.resolve(english, localeTag);
    if (nextBatch != null) return nextBatch;
    final experiments = ExperimentsRuntimeCopy.resolve(english, localeTag);
    if (experiments != null) return experiments;
    final healthEvidence = HealthEvidenceRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (healthEvidence != null) return healthEvidence;
    final recovery = SmartPlanRecoveryRuntimeCopy.resolve(english, localeTag);
    if (recovery != null) return recovery;
    final planVisual = SmartPlanVisualRuntimeCopy.resolve(english, localeTag);
    if (planVisual != null) return planVisual;
    final coachClosure = ClosureCoachRuntimeCopy.resolve(english, localeTag);
    if (coachClosure != null) return coachClosure;
    final foodClosure = ClosureFoodRuntimeCopy.resolve(english, localeTag);
    if (foodClosure != null) return foodClosure;
    final reviewClosure = ClosureReviewRuntimeCopy.resolve(english, localeTag);
    if (reviewClosure != null) return reviewClosure;
    final closure = ClosureAccessRuntimeCopy.resolve(english, localeTag);
    if (closure != null) return closure;
    final invalidRoute = InvalidRouteRuntimeCopy.resolve(english, localeTag);
    if (invalidRoute != null) return invalidRoute;
    final statusCopy = QualityFeedbackRuntimeCopy.resolve(english, localeTag);
    if (statusCopy != null) return statusCopy;
    final integrated = IntegrationRuntimeCopy.resolve(english, localeTag);
    if (integrated != null) return integrated;
    final controls = CoachControlsRuntimeCopy.resolve(english, localeTag);
    if (controls != null) return controls;
    final next = NextWorkspaceRuntimeCopy.resolve(english, localeTag);
    if (next != null) return next;
    final coachPrompt = CoachQuickPromptRuntimeCopy.resolve(english, localeTag);
    if (coachPrompt != null) return coachPrompt;
    final referenceDelta = ReferenceDeltaRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (referenceDelta != null) return referenceDelta;
    final foodLog = FoodLogRuntimeCopy.resolve(english, localeTag);
    if (foodLog != null) return foodLog;
    final appleAiPrivacy = AppleAiPrivacyRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (appleAiPrivacy != null) return appleAiPrivacy;
    final recipeEditor = RecipeEditorRuntimeCopy.resolve(english, localeTag);
    if (recipeEditor != null) return recipeEditor;
    final communityReview = CommunityReviewCopy.resolve(english, localeTag);
    if (communityReview != null) return communityReview;
    final healthStatus = HealthDeviceStatusCopy.resolve(english, localeTag);
    if (healthStatus != null) return healthStatus;
    final healthDevices = HealthDevicesReviewCopy.resolve(english, localeTag);
    if (healthDevices != null) return healthDevices;
    final coachReview = CoachReviewRuntimeCopy.resolve(english, localeTag);
    if (coachReview != null) return coachReview;
    final normalized = localeTag.replaceAll('_', '-').toLowerCase();
    final sleepSchedule = SleepScheduleRuntimeCopy.resolve(english, localeTag);
    if (sleepSchedule != null) return sleepSchedule;
    final communitySocial = CommunitySocialRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (communitySocial != null) return communitySocial;
    final communityReference = CommunityReferenceRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (communityReference != null) return communityReference;
    final communityExpansion = CommunityExpansionRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (communityExpansion != null) return communityExpansion;
    final communityModeration = CommunityModerationRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (communityModeration != null) return communityModeration;
    final aiSafetyReport = AiSafetyReportRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (aiSafetyReport != null) return aiSafetyReport;
    if (AdminNotificationRuntimeCopy.values.containsKey(english)) {
      return AdminNotificationRuntimeCopy.resolve(english, localeTag);
    }
    final platformConversation = PlatformConversationRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (platformConversation != null) return platformConversation;
    final connectedHealth = ConnectedHealthRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (connectedHealth != null) return connectedHealth;
    final releasePolish = ReleasePolishRuntimeCopy.resolve(english, localeTag);
    if (releasePolish != null) return releasePolish;
    final releaseAction = ReleaseActionRuntimeCopy.resolve(english, localeTag);
    if (releaseAction != null) return releaseAction;
    final foodAction = FoodActionRuntimeCopy.resolve(english, localeTag);
    if (foodAction != null) return foodAction;
    final foodCameraPermission = FoodCameraPermissionRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (foodCameraPermission != null) return foodCameraPermission;
    final dailyLogAction = DailyLogActionRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (dailyLogAction != null) return dailyLogAction;
    final fitnessWatch = FitnessWatchRuntimeCopy.resolve(english, localeTag);
    if (fitnessWatch != null) return fitnessWatch;
    final cloudSync = CloudSyncConsentCopy.resolve(english, localeTag);
    if (cloudSync != null) return cloudSync;
    final accessibilityWellness = AccessibilityWellnessRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (accessibilityWellness != null) return accessibilityWellness;
    final aiAccess = AiAccessRuntimeCopy.resolve(english, localeTag);
    if (aiAccess != null) return aiAccess;
    final bodyModel = BodyModelRuntimeCopy.resolve(english, localeTag);
    if (bodyModel != null) return bodyModel;
    final releaseClosure = ReleaseClosureRuntimeCopy.resolve(
      english,
      localeTag,
    );
    if (releaseClosure != null) return releaseClosure;
    final profile = ProfileRuntimeCopy.resolve(english, localeTag);
    if (profile != null) return profile;
    final checkIn = CheckInRuntimeCopy.resolve(english, localeTag);
    if (checkIn != null) return checkIn;
    for (final tag in LegalStatusRuntimeCopy.supported) {
      if (tag.toLowerCase() == normalized) {
        final reviewed = LegalStatusRuntimeCopy.values[english]?[tag];
        if (reviewed != null) return reviewed;
      }
    }
    for (final tag in ProfilePhotoRuntimeCopy.supported) {
      if (tag.toLowerCase() == normalized) {
        final reviewed = ProfilePhotoRuntimeCopy.values[english]?[tag];
        if (reviewed != null) return reviewed;
      }
    }
    for (final tag in ExtendedRuntimeCopy.supported) {
      if (tag.toLowerCase() == normalized) {
        return ExtendedRuntimeCopy.values[english]?[tag];
      }
    }
    final language = normalized.split('-').first;
    final base =
        values[english]?[language] ??
        CoachRuntimeCopy.values[english]?[language];
    if (base != null) return base;
    final matches = ExtendedRuntimeCopy.supported
        .where(
          (tag) =>
              tag.toLowerCase() == language ||
              tag.toLowerCase().startsWith('$language-'),
        )
        .toList(growable: false);
    if (matches.length == 1) {
      return ExtendedRuntimeCopy.values[english]?[matches.single];
    }
    return null;
  }

  static bool get balanced {
    const base = <String>{'ar', 'en', 'fr', 'es', 'tr'};
    return values.values.every(
          (translations) =>
              translations.keys.toSet().containsAll(base) &&
              base.containsAll(translations.keys),
        ) &&
        CoachRuntimeCopy.values.values.every(
          (translations) =>
              translations.keys.toSet().containsAll(base) &&
              base.containsAll(translations.keys),
        ) &&
        <String>{
          ...values.keys,
          ...CoachRuntimeCopy.values.keys,
        }.every(ExtendedRuntimeCopy.values.containsKey) &&
        ProfilePhotoRuntimeCopy.values.values.every(
          (translations) =>
              translations.keys.toSet().containsAll(
                ProfilePhotoRuntimeCopy.supported,
              ) &&
              ProfilePhotoRuntimeCopy.supported.containsAll(translations.keys),
        ) &&
        LegalStatusRuntimeCopy.values.values.every(
          (translations) =>
              translations.keys.toSet().containsAll(
                LegalStatusRuntimeCopy.supported,
              ) &&
              LegalStatusRuntimeCopy.supported.containsAll(translations.keys),
        ) &&
        CheckInRuntimeCopy.balanced &&
        BodyModelRuntimeCopy.balanced &&
        AiAccessRuntimeCopy.balanced &&
        AccessibilityWellnessRuntimeCopy.balanced &&
        IntegrationRuntimeCopy.balanced &&
        CloudSyncConsentCopy.balanced &&
        ConnectedHealthRuntimeCopy.balanced &&
        ReleasePolishRuntimeCopy.balanced &&
        ReleaseActionRuntimeCopy.balanced &&
        FoodActionRuntimeCopy.balanced &&
        FoodCameraPermissionRuntimeCopy.balanced &&
        DailyLogActionRuntimeCopy.balanced &&
        FitnessWatchRuntimeCopy.balanced &&
        PlatformConversationRuntimeCopy.balanced &&
        CommunitySocialRuntimeCopy.balanced &&
        CommunityReferenceRuntimeCopy.balanced &&
        CommunityExpansionRuntimeCopy.balanced &&
        CommunityModerationRuntimeCopy.balanced &&
        AiSafetyReportRuntimeCopy.balanced &&
        AdminNotificationRuntimeCopy.balanced &&
        MealVoiceRuntimeCopy.balanced &&
        CoachReviewRuntimeCopy.balanced &&
        HealthDevicesReviewCopy.balanced &&
        HealthEvidenceRuntimeCopy.balanced &&
        ExperimentsRuntimeCopy.balanced &&
        ClosureAccessRuntimeCopy.balanced &&
        ClosureCoachRuntimeCopy.balanced &&
        ClosureFoodRuntimeCopy.balanced &&
        ClosureReviewRuntimeCopy.balanced &&
        HealthDeviceStatusCopy.balanced &&
        SleepScheduleRuntimeCopy.balanced &&
        SmartPlanRecoveryRuntimeCopy.balanced &&
        ReleaseClosureRuntimeCopy.balanced &&
        FoodLogRuntimeCopy.balanced &&
        ProfileRuntimeCopy.balanced &&
        ExtendedRuntimeCopy.values.values.every(
          (translations) =>
              translations.keys.toSet().containsAll(
                ExtendedRuntimeCopy.supported,
              ) &&
              ExtendedRuntimeCopy.supported.containsAll(translations.keys),
        );
  }
}
