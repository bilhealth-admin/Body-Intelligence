import 'package:flutter/material.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/services/runtime_permission_policy.dart';
import '../../../shared/widgets/bil_pearl_alert_dialog.dart';
import '../../../shared/widgets/bil_permission_content.dart';

enum FoodCameraPermissionResult { camera, gallery, cancelled }

enum _FoodCameraFallback { gallery, settings }

/// Checks permission only for a selected food camera action. A fallback never
/// resumes that action automatically after visiting system settings.
Future<FoodCameraPermissionResult> requestFoodCameraPermission(
  BuildContext context, {
  required BilRuntimePermissionPolicy policy,
  required bool Function() isCurrent,
  String? galleryLabel,
}) async {
  bool current() => context.mounted && isCurrent();
  if (!current()) return FoodCameraPermissionResult.cancelled;

  var state = await policy.status(BilRuntimeCapability.camera);
  if (!current()) return FoodCameraPermissionResult.cancelled;
  if (state == BilRuntimePermissionState.granted) {
    return FoodCameraPermissionResult.camera;
  }

  final requiresRequest = state == BilRuntimePermissionState.denied;
  if (requiresRequest) {
    state = await policy.request(BilRuntimeCapability.camera);
    if (!current()) return FoodCameraPermissionResult.cancelled;
    if (state == BilRuntimePermissionState.granted) {
      return FoodCameraPermissionResult.camera;
    }
  }

  // A first refusal may be reported as permanently denied on iOS. Respect
  // that choice now; offer Settings only if the person tries again later.
  if (!context.mounted) return FoodCameraPermissionResult.cancelled;
  final offerSettings =
      !requiresRequest && state == BilRuntimePermissionState.permanentlyDenied;
  final restricted = state == BilRuntimePermissionState.restricted;
  final arabic = Localizations.localeOf(context).languageCode == 'ar';
  String copy(String english, String arabicCopy) =>
      arabic ? arabicCopy : context.strings.text(english);

  final description = restricted
      ? copy(
          'Device restrictions prevent BIL from using the camera.',
          'تمنع قيود الجهاز تطبيق BIL من استخدام الكاميرا.',
        )
      : offerSettings
      ? copy(
          'Camera access is off. You can check the camera permission in system settings.',
          'إذن الكاميرا متوقف. يمكنك مراجعة إذن الكاميرا في إعدادات النظام.',
        )
      : copy(
          'Camera permission was not granted, so the camera stayed closed.',
          'لم يُمنح إذن الكاميرا، لذلك لم تُفتح الكاميرا.',
        );
  final alternative = galleryLabel == null
      ? copy(
          'You can search for food or log it manually.',
          'يمكنك البحث عن الطعام أو تسجيله يدويًا.',
        )
      : copy(
          'You can choose a photo from your gallery or log food manually.',
          'يمكنك اختيار صورة من المعرض أو تسجيل الطعام يدويًا.',
        );

  final title = restricted
      ? copy('Camera access is restricted', 'استخدام الكاميرا مقيّد')
      : copy('Camera access is off', 'إذن الكاميرا متوقف');

  final fallback = await showDialog<_FoodCameraFallback>(
    context: context,
    builder: (dialogContext) => BilPearlAlertDialog(
      key: const Key('food-camera-permission-feedback'),
      title: Text(title),
      content: BilPermissionContent(
        icon: Icons.photo_camera_outlined,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(description),
            const SizedBox(height: 8),
            Text(alternative),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(dialogContext.strings.text('Not now')),
        ),
        if (offerSettings)
          TextButton(
            key: const Key('food-camera-open-settings'),
            onPressed: () =>
                Navigator.pop(dialogContext, _FoodCameraFallback.settings),
            child: Text(dialogContext.strings.text('Open system settings')),
          ),
        if (galleryLabel != null)
          FilledButton(
            key: const Key('food-camera-choose-gallery'),
            onPressed: () =>
                Navigator.pop(dialogContext, _FoodCameraFallback.gallery),
            child: Text(galleryLabel),
          ),
      ],
    ),
  );
  if (!current()) return FoodCameraPermissionResult.cancelled;
  if (fallback == _FoodCameraFallback.gallery) {
    return FoodCameraPermissionResult.gallery;
  }
  if (fallback == _FoodCameraFallback.settings) {
    await policy.openSettings();
  }
  return FoodCameraPermissionResult.cancelled;
}
