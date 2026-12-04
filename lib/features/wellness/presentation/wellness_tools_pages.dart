import '../../../shared/widgets/bil_page_heading.dart';
import '../../../shared/widgets/bil_pinned_header_body.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../../../shared/widgets/bil_pearl_popup_menu.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/bil_striped_progress.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/theme/bil_semantic_icons.dart';
import '../../../shared/utils/localized_number_input.dart';
import '../../connected_health/connected_health_copy.dart';
import '../../connected_health/connected_health_page.dart'
    show connectedHealthStatusText;
import '../../../data/database/app_database.dart';
import '../../../data/database/database_provider.dart';
import '../../../data/database/date_keys.dart';
import '../../../data/database/meal_food_evidence.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../shared/widgets/calendar/bil_crystal_date_picker.dart';
import '../../daily_log/domain/food_log_meal_selector.dart';
import '../../daily_log/domain/diary_day_policy.dart';
import '../../daily_log/food_log_page.dart';
import '../../daily_log/presentation/daily_log_nutrition_evidence.dart';
import '../../daily_log/presentation/diary_calendar_navigation.dart'
    show diaryCalendarClamp;
import '../../daily_log/presentation/diary_route_day_scope.dart';
import '../../daily_log/presentation/meal_item_evidence_presenter.dart';
import '../../foods/providers/food_provider.dart';
import '../../nutrition/services/food_presentation_localizer.dart';
import '../../connected_health/connected_health_model.dart';
import '../../connected_health/providers/connected_health_provider.dart';
import '../../commerce/providers/commerce_providers.dart'
    show verifiedEntitlementOwnerVisitProvider;
import '../../daily_log/providers/daily_log_provider.dart';
import '../../daily_log/providers/diary_capture_day.dart';
import '../../life_context/providers/life_context_provider.dart';
import '../../intelligence_center/app_commands/coach_fasting_commands.dart'
    show CoachFastingNotificationStatus, CoachFastingNotificationSync;
import '../../notifications/services/bil_notification_service.dart';
import '../../notifications/services/notification_extended_copy.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../domain/fasting_session.dart';
import '../data/fasting_history_repository.dart';
import '../providers/fasting_history_provider.dart';
import '../../../app/localization/runtime_copy_fasting_history.dart';
import '../../analytics/weekly_report_provider.dart';
import '../domain/exercise_energy_engine.dart';
import '../domain/sleep_schedule.dart';
import '../domain/static_workout_artwork.dart';
import 'wellness_copy.dart';
import 'sleep_stage_copy.dart';
import 'sleep_insights_projection.dart';
import '../../visual_2026/bil_calm_visual_scope.dart';

part 'sleep_tracker_page.dart';
part 'sleep_tracker_experience.dart';
part 'sleep_food_diary.dart';
part 'sleep_tracker_schedule.dart';
part 'workout_library_page.dart';
part 'fasting_timer_page.dart';
part 'fasting_timer_components.dart';
part 'fasting_timer_actions.dart';
part 'fasting_history_actions.dart';
part 'wellness_tool_components.dart';
part 'workout_library_components.dart';
part 'workout_library_actions.dart';
part 'workout_library_selection.dart';

/// Injectable wall clock for sleep UI and evidence capture.
final sleepNowProvider = Provider<DateTime Function()>((_) => DateTime.now);

final fastingNotificationServiceProvider = Provider<BilNotificationService>(
  (_) => BilNotificationService(FlutterLocalNotificationsPlugin()),
);

mixin _WellnessCopy<T extends StatefulWidget> on State<T> {
  bool get ar => Localizations.localeOf(context).languageCode == 'ar';
  String tr(String en, String arText) => wellnessCopy(context, en, arText);
}
