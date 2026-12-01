import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../services/runtime_permission_policy.dart';
import '../../data/database/database_provider.dart';
import '../../features/commerce/presentation/optional_access_offer.dart';
import '../../features/commerce/providers/commerce_providers.dart';
import '../../features/daily_log/presentation/food_camera_permission.dart';
import '../../features/nutrition/presentation/meal_photo_capture.dart';
import '../../features/nutrition/presentation/meal_vision_consent_gate.dart';
import '../../features/nutrition/presentation/meal_vision_ui_copy.dart';
import '../../shared/widgets/bil_modal_bottom_sheet.dart';

/// Choose on top of the CURRENT tab, not on a temporary loading page.
/// Cancelling this sheet leaves the caller's current route unchanged.
Future<ImageSource?> chooseBilQuickAddMealPhotoSource(
  BuildContext context,
) async {
  return showBilModalBottomSheet<ImageSource>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const MealPhotoSourceChoices(),
  );
}

/// Existing Quick Add sheet has already been dismissed before entering here.
/// Capture/review in place; navigate to Food Log ONLY AFTER the image exists.
/// The unchanged Food Log handles credits, AI analysis, review, and atomic save.
Future<void> openBilQuickAddMealPhoto(
  BuildContext context, {
  required String encodedReturnPath,
}) async {
  if (!context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final database = container.read(databaseProvider);
  bool sameOwner() =>
      identical(container, ProviderScope.containerOf(context, listen: false)) &&
      identical(database, container.read(databaseProvider));

  final selectedSource = await chooseBilQuickAddMealPhotoSource(context);
  if (!context.mounted || selectedSource == null || !sameOwner()) return;
  var source = selectedSource;
  final copy = MealVisionUiCopy.ofLocale(Localizations.localeOf(context));
  try {
    final available = await container.read(aiBoostVisionAccessProvider.future);
    if (!context.mounted || !sameOwner()) return;
    if (!available) {
      final insufficient =
          container.read(aiVisionCreditStateProvider).asData?.value ==
          AiVisionCreditState.insufficient;
      await showOptionalAccessOfferFromContainer(
        context,
        container,
        verifiedDenied: insufficient,
        focus: 'boost',
      );
      return;
    }
    // Explicit consent is required before any third-party meal-image analysis.
    if (!await ensureMealVisionConsent(context) ||
        !context.mounted ||
        !sameOwner()) {
      return;
    }

    if (source == ImageSource.camera) {
      final access = await requestFoodCameraPermission(
        context,
        policy: const BilRuntimePermissionPolicy(),
        isCurrent: sameOwner,
        galleryLabel: copy.text('choose'),
      );
      if (!context.mounted ||
          !sameOwner() ||
          access == FoodCameraPermissionResult.cancelled) {
        return;
      }
      if (access == FoodCameraPermissionResult.gallery) {
        source = ImageSource.gallery;
      }
    }

    if (!context.mounted) return;
    final image = await openMealPhotoDraft(
      context,
      source: source,
      isCurrent: sameOwner,
    );
    if (!context.mounted || !sameOwner() || image == null) return;
    // Return path was allow-listed and encoded by showBilQuickAdd.
    context.push(
      '/daily-log?foodLog=1&action=photo&from=$encodedReturnPath',
      extra: image,
    );
  } on Object {
    if (!context.mounted || !sameOwner()) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(copy.text('camera_failed'))));
  }
}
