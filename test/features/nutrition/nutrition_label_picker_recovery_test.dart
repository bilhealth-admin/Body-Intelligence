import 'dart:typed_data';

import 'package:body_intelligence_log/app/services/recoverable_image_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LostLabel extends ImagePicker {
  _LostLabel(this.file);
  final XFile file;
  @override
  Future<LostDataResponse> retrieveLostData() async =>
      LostDataResponse(file: file, files: [file], type: RetrieveType.image);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'label photo recovery never auto-resumes or becomes another capture purpose',
    () async {
      final now = DateTime.utc(2026, 12, 3);
      const owner = 'account:synthetic-label-owner';
      final image = XFile.fromData(
        Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      );
      SharedPreferences.setMockInitialValues({
        BilRecoverableImagePicker.pendingPurposePreferenceKey:
            BilRecoverableImagePicker.pendingMarkerForTesting(
              purpose: BilImagePickerPurpose.nutritionLabel,
              ownerScope: owner,
              launchedAt: now,
            ),
      });
      final picker = BilRecoverableImagePicker(
        picker: _LostLabel(image),
        isAndroid: true,
        ownerScope: () => owner,
        clock: () => now,
      );
      await picker.recoverAtStartup();
      expect(
        BilImagePickerResumePolicy.locationFor(
          BilImagePickerPurpose.nutritionLabel,
          hasMealPhotoEntitlement: true,
        ),
        isNull,
      );
      for (final purpose in [
        BilImagePickerPurpose.mealPhoto,
        BilImagePickerPurpose.coachFoodPhoto,
        BilImagePickerPurpose.profilePhoto,
        BilImagePickerPurpose.communityPost,
        BilImagePickerPurpose.barcodeGallery,
      ]) {
        expect(await picker.takeRecoveredImage(purpose), isNull);
      }
      expect(
        await picker.takeRecoveredImage(BilImagePickerPurpose.nutritionLabel),
        same(image),
      );
      expect(
        await picker.takeRecoveredImage(BilImagePickerPurpose.nutritionLabel),
        isNull,
      );
    },
  );

  test('a recovered label cannot be delivered to the next owner', () async {
    final now = DateTime.utc(2026, 12, 3);
    var owner = 'account:synthetic-a';
    SharedPreferences.setMockInitialValues({
      BilRecoverableImagePicker.pendingPurposePreferenceKey:
          BilRecoverableImagePicker.pendingMarkerForTesting(
            purpose: BilImagePickerPurpose.nutritionLabel,
            ownerScope: owner,
            launchedAt: now,
          ),
    });
    final picker = BilRecoverableImagePicker(
      picker: _LostLabel(XFile.fromData(Uint8List.fromList([1, 2, 3]))),
      isAndroid: true,
      ownerScope: () => owner,
      clock: () => now,
    );
    await picker.recoverAtStartup();
    owner = 'account:synthetic-b';
    expect(
      await picker.takeRecoveredImage(BilImagePickerPurpose.nutritionLabel),
      isNull,
    );
    owner = 'account:synthetic-a';
    expect(
      await picker.takeRecoveredImage(BilImagePickerPurpose.nutritionLabel),
      isNull,
    );
  });
}
