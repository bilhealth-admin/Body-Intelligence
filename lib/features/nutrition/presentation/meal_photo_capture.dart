import 'package:camera/camera.dart' show FlashMode;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/services/recoverable_image_picker.dart';
import '../../../shared/widgets/bil_camera_capture_page.dart';
import 'meal_vision_ui_copy.dart';

class MealPhotoSourceChoices extends StatelessWidget {
  const MealPhotoSourceChoices({super.key});

  @override
  Widget build(BuildContext context) {
    final copy = MealVisionUiCopy.ofLocale(Localizations.localeOf(context));
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('quick-add-meal-photo-source-sheet'),
        padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                copy.text('capture_title'),
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('quick-add-meal-photo-camera'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              onPressed: () => Navigator.of(context).pop(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(copy.text('take')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('quick-add-meal-photo-gallery'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
              onPressed: () => Navigator.of(context).pop(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(copy.text('choose')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the same local draft surface for a capture or a gallery image.
/// Callers own permission and AI access checks. This route returns only after
/// the user chooses Analyze photo, and does not itself upload or save anything.
Future<XFile?> openMealPhotoDraft(
  BuildContext context, {
  required ImageSource source,
  required bool Function() isCurrent,
  ValueChanged<XFile>? onPhotoSelected,
}) async {
  if (!context.mounted || !isCurrent()) return null;
  final copy = MealVisionUiCopy.ofLocale(Localizations.localeOf(context));

  Future<XFile?> pickFromGallery() =>
      BilRecoverableImagePicker.instance.pickImage(
        purpose: BilImagePickerPurpose.mealPhoto,
        source: ImageSource.gallery,
        imageQuality: 88,
        maxWidth: 1800,
      );

  final initialPhoto = source == ImageSource.gallery
      ? await pickFromGallery()
      : null;
  if (!context.mounted ||
      !isCurrent() ||
      (source == ImageSource.gallery && initialPhoto == null)) {
    return null;
  }
  if (initialPhoto != null) onPhotoSelected?.call(initialPhoto);
  return Navigator.of(context).push<XFile>(
    MaterialPageRoute<XFile>(
      builder: (_) => BilCameraCapturePage(
        title: copy.text('capture_title'),
        captureLabel: copy.text('take'),
        onPhotoSelected: onPhotoSelected,
        meal: BilMealPhotoCaptureOptions(
          framingHint: copy.text('capture_hint'),
          reviewHint: copy.text('capture_review_hint'),
          galleryLabel: copy.text('choose'),
          analyzeLabel: copy.text('capture_analyze'),
          retakeLabel: copy.text('capture_retake'),
          galleryError: copy.text('camera_failed'),
          flashLabel: copy.text('capture_flash'),
          flashLabels: {
            FlashMode.off: copy.text('capture_flash_off'),
            FlashMode.auto: copy.text('capture_flash_auto'),
            FlashMode.always: copy.text('capture_flash_on'),
          },
          flashUnavailable: copy.text('capture_flash_unavailable'),
          chooseFromLibrary: pickFromGallery,
          isCurrent: () => context.mounted && isCurrent(),
          initialPhoto: initialPhoto,
        ),
      ),
    ),
  );
}
