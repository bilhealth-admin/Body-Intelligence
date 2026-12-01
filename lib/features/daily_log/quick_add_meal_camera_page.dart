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
      bool sameOwner() => identical(database, ref.read(databaseProvider));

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
      final image = await openMealPhotoDraft(
        context,
        source: permission == FoodCameraPermissionResult.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        isCurrent: sameOwner,
      );
      if (!mounted) return;
      if (image == null || !sameOwner()) {
        context.pop();
        return;
      }
      final from = widget.returnPath == null
          ? ''
          : '&from=${Uri.encodeComponent(widget.returnPath!)}';
      context.replace('/daily-log?foodLog=1&action=photo$from', extra: image);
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
