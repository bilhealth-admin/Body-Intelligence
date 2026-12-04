import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../commerce/presentation/optional_access_offer.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/services/runtime_permission_policy.dart';
import '../../data/database/database_provider.dart';
import '../commerce/providers/commerce_providers.dart';
import '../nutrition/presentation/meal_photo_capture.dart';
import '../nutrition/presentation/meal_vision_consent_gate.dart';
import '../nutrition/presentation/meal_vision_ui_copy.dart';
import 'presentation/food_camera_permission.dart';
import 'presentation/diary_route_day_scope.dart';
import 'providers/daily_log_provider.dart';
import 'providers/diary_capture_day.dart';

/// Direct Quick Add camera boundary. Food Log is mounted only after capture.
class QuickAddMealCameraPage extends ConsumerStatefulWidget {
  const QuickAddMealCameraPage({super.key, this.returnPath});

  final String? returnPath;

  @override
  ConsumerState<QuickAddMealCameraPage> createState() =>
      _QuickAddMealCameraPageState();
}

class _QuickAddMealCameraPageState
    extends ConsumerState<QuickAddMealCameraPage> {
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  Future<void> _start() async {
    if (_started || !mounted) return;
    _started = true;
    final copy = MealVisionUiCopy.ofLocale(Localizations.localeOf(context));
    try {
      final database = ref.read(databaseProvider);
      final container = ProviderScope.containerOf(context, listen: false);
      final clock = ref.read(dailyLogCalendarClockProvider);
      final enteredAt = clock();
      final explicitDate =
          DiaryRouteDay.fromSelection(context, ref)?.date ??
          (widget.returnPath == '/daily-log'
              ? ref.read(selectedLogDateProvider)
              : null);
      bool sameOwner() =>
          mounted && identical(database, ref.read(databaseProvider));

      final available = await ref.read(aiBoostVisionAccessProvider.future);
      if (!mounted) return;
      if (!sameOwner()) {
        context.pop();
        return;
      }
      if (!available) {
        await explainVisionAccess(context, ref);
        if (mounted) context.pop();
        return;
      }
      if (!await ensureMealVisionConsent(context) || !mounted || !sameOwner()) {
        if (mounted) context.pop();
        return;
      }
      final permission = await requestFoodCameraPermission(
        context,
        policy: const BilRuntimePermissionPolicy(),
        isCurrent: sameOwner,
        galleryLabel: copy.text('choose'),
      );
      if (!mounted) return;
      if (permission == FoodCameraPermissionResult.cancelled || !sameOwner()) {
        context.pop();
        return;
      }
      final day = await resolveDiaryCaptureDay(
        container: container,
        database: database,
        isCurrent: sameOwner,
        enteredAt: enteredAt,
        explicitDate: explicitDate,
      );
      if (!mounted) return;
      if (day == null || !sameOwner()) {
        context.pop();
        return;
      }
      DateTime? occurredAt;
      final image = await openMealPhotoDraft(
        context,
        source: permission == FoodCameraPermissionResult.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        isCurrent: sameOwner,
        onPhotoSelected: (_) => occurredAt = clock().toUtc(),
      );
      if (!mounted) return;
      if (image == null || !sameOwner()) {
        context.pop();
        return;
      }
      final from = widget.returnPath == null
          ? ''
          : '&from=${Uri.encodeComponent(widget.returnPath!)}';
      context.replace(
        '/daily-log?foodLog=1&action=photo$from',
        extra: DiaryMealPhotoRoute(
          day: DiaryRouteDay(
            date: day.localDisplayDate,
            database: database,
            assignment: day,
          ),
          image: image,
          occurredAt: occurredAt ?? clock().toUtc(),
        ),
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(copy.text('camera_failed'))));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(
      key: Key('quick-add-camera-launching'),
      child: BilFeatureWelcomeStatus(color: Color(0xFF697178)),
    ),
  );
}
