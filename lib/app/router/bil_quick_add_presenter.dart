import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/database/database_provider.dart';
import '../../features/daily_log/domain/diary_day_policy.dart';
import '../../features/daily_log/presentation/diary_route_day_scope.dart';
import '../../features/daily_log/providers/daily_log_provider.dart';
import '../../features/daily_log/providers/diary_capture_day.dart';
import '../../features/dashboard/widgets/first_use_context_coachmark.dart';
import '../../shared/widgets/bil_modal_bottom_sheet.dart';
import '../../shared/widgets/first_use_target_guide.dart';
import '../localization/app_localizations.dart';
import '../theme/premium_motion_tokens.dart';
import 'bil_quick_add_diary_day.dart';
import 'bil_quick_add_photo_flow.dart';
import 'bil_quick_add_sheet.dart';

/// Exact internal destinations only. These are return destinations, not the
/// shell's navigation indices, and must never accept a URL or a path prefix.
const bilQuickAddReturnPaths = <String>{
  '/dashboard',
  '/daily-log',
  '/nutrition',
  '/history',
  '/analytics',
  '/settings',
  '/intelligence-center',
  '/community',
  '/community/notifications',
};

String? safeBilQuickAddReturnPath(String? value) =>
    bilQuickAddReturnPaths.contains(value) ? value : null;

/// Present the existing seven Quick Add actions from any primary destination.
/// Await sheet teardown before pushing a capture surface (including on iOS).
Future<void> showBilQuickAdd(
  BuildContext context, {
  required String originPath,
  VoidCallback? startFoodGuide,
  VoidCallback? skipFoodGuide,
}) async {
  var showFoodGuide = startFoodGuide != null;
  final currentPath = GoRouterState.of(context).uri.path;
  final router = GoRouter.of(context);
  final source = router.state;
  final container = ProviderScope.containerOf(context, listen: false);
  final database = container.read(databaseProvider);

  bool sameVisit() =>
      context.mounted &&
      identical(container, ProviderScope.containerOf(context, listen: false)) &&
      identical(database, container.read(databaseProvider)) &&
      source.uri == router.state.uri &&
      identical(source.extra, router.state.extra);

  ({
    DateTime enteredAt,
    DateTime? explicitDate,
    DiaryDayAssignment? admittedDay,
  })?
  diaryAdmission;
  void recordDiaryAdmission() {
    if (!sameVisit()) return;
    diaryAdmission = (
      enteredAt: container.read(dailyLogCalendarClockProvider)(),
      explicitDate: quickAddExplicitDiaryDate(source, container, database),
      admittedDay: quickAddAdmittedDiaryDay(source, container, database),
    );
  }

  final action = await showBilModalBottomSheet<String>(
    context: context,
    // Keep the sheet dismissible from the dimmed area and draggable from
    // the handle/content on both iOS and Android. The custom sheet owns
    // its visual handle, so the framework handle is intentionally
    // disabled.
    showDragHandle: false,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: AnimationStyle(
      duration: PremiumMotionTokens.durationFor(
        context,
        PremiumMotionTokens.navigationDuration,
      ),
      reverseDuration: PremiumMotionTokens.durationFor(
        context,
        PremiumMotionTokens.stateChangeDuration,
      ),
    ),
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (sheetContext, refresh) => BilQuickAddSheet(
          foodGuideBuilder: showFoodGuide
              ? (child) => FirstUseTargetGuide(
                  preferBelow: false,

                  guide: FirstUseContextCoachmark(
                    key: const Key('quick-add-food-guide'),
                    compact: true,
                    title: _foodGuideCopy(
                      sheetContext,
                      'Log your food',
                      'سجّل طعامك',
                      'Enregistrez votre aliment',
                      'Registra tu comida',
                      'Yemeğini kaydet',
                    ),
                    message: _foodGuideCopy(
                      sheetContext,
                      'Tap Log food to search and choose your portion.',
                      'اضغط تسجيل الطعام للبحث واختيار الكمية.',
                      'Touchez Enregistrer pour rechercher et choisir la portion.',
                      'Toca Registrar comida para buscar y elegir tu porción.',
                      'Aramak ve porsiyonunu seçmek için Yemeği kaydet’e dokun.',
                    ),
                    icon: Icons.restaurant_rounded,
                    onSkip: () {
                      refresh(() => showFoodGuide = false);
                      skipFoodGuide?.call();
                    },
                    skipKey: const Key('quick-add-food-guide-skip'),
                  ),
                  child: child,
                )
              : null,
          photoAsset:
              'assets/images/onboarding_2026/bil_onboarding_meal_quick_add_photo_v1.webp',
          onFood: () {
            if (!showFoodGuide) recordDiaryAdmission();
            Navigator.of(sheetContext).pop('food');
          },
          onBarcode: () {
            recordDiaryAdmission();
            Navigator.of(sheetContext).pop('barcode');
          },
          onVoice: () {
            recordDiaryAdmission();
            Navigator.of(sheetContext).pop('voice');
          },
          onPhoto: () {
            Navigator.of(sheetContext).pop('photo');
          },
          onExercise: () {
            Navigator.of(sheetContext).pop('exercise');
          },
          onNotes: () {
            recordDiaryAdmission();
            Navigator.of(sheetContext).pop('notes');
          },
          onSearch: () {
            Navigator.of(sheetContext).pop('search');
          },
        ),
      );
    },
  );

  // Navigate only after showModalBottomSheet has completed its reverse
  // animation. Starting a shell route from inside the sheet can race its
  // teardown on iOS and leave a blank child, which also prevents Quick Add
  // barcode/photo actions from opening their capture surfaces.
  if (!context.mounted || action == null) return;
  final origin = Uri.encodeComponent(
    safeBilQuickAddReturnPath(originPath) ?? '/dashboard',
  );
  final cancelledTaskReturn = Uri.encodeComponent('/dashboard');
  if (!sameVisit()) return;
  if (action == 'food' && showFoodGuide && startFoodGuide != null) {
    startFoodGuide();
    return;
  }
  DiaryRouteDay? day;
  if (diaryAdmission case final admission?) {
    try {
      final assignment = await resolveDiaryCaptureDay(
        container: container,
        database: database,
        isCurrent: sameVisit,
        enteredAt: admission.enteredAt,
        explicitDate: admission.explicitDate,
        admittedDay: admission.admittedDay,
      );
      if (!context.mounted || !sameVisit() || assignment == null) return;
      day = DiaryRouteDay(
        date: assignment.localDisplayDate,
        database: database,
        assignment: assignment,
      );
    } on Object {
      if (context.mounted && sameVisit()) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              context.strings.text('Could not open your local data'),
            ),
          ),
        );
      }
      return;
    }
  }
  switch (action) {
    case 'food':
      // Quick Add's Log food action owns a separate entry surface. The
      // legacy Daily Log and its breakfast/lunch/dinner pages stay on
      // their original route and are not rebuilt or altered here.
      // Push the standalone surface after the sheet has fully dismissed.
      // A push gives the shell a distinct child route and avoids the
      // transient blank child that can occur when replacing the sheet's
      // route with `go` on iOS.
      context.push('/daily-log?foodLog=1&from=$origin', extra: day);
      break;
    case 'barcode':
      context.push(
        '/daily-log?foodLog=1&action=barcode&from=$cancelledTaskReturn',
        extra: day,
      );
      break;
    case 'voice':
      context.push(
        '/daily-log?foodLog=1&action=voice&from=$cancelledTaskReturn',
        extra: day,
      );
      break;
    case 'photo':
      // Do not mount a placeholder Food Log/camera route behind a picker.
      // Choose camera/gallery directly over the CURRENT tab. Only a confirmed
      // image enters the existing Food Log analysis/review journey.
      await openBilQuickAddMealPhoto(context, encodedReturnPath: origin);
      break;
    case 'exercise':
      context.push('/wellness/workouts');
      break;
    case 'notes':
      context.go('/daily-log/body-context?from=$origin', extra: day);
      break;
    case 'search':
      if (currentPath != '/nutrition') context.push('/nutrition');
      break;
  }
}

String _foodGuideCopy(
  BuildContext context,
  String en,
  String ar,
  String fr,
  String es,
  String tr,
) => switch (Localizations.localeOf(context).languageCode) {
  'ar' => ar,
  'fr' => fr,
  'es' => es,
  'tr' => tr,
  _ => en,
};
