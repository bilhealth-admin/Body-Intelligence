import 'package:body_intelligence_log/app/analytics/bil_local_launch_preview_runtime.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expectPreview = bool.fromEnvironment(
    'BIL_TEST_EXPECT_LOCAL_LAUNCH_MEASUREMENT_PREVIEW',
  );

  test('the compiled preview is available only on QA phones', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(bilLocalLaunchPreviewSupported, expectPreview);
    }
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(bilLocalLaunchPreviewSupported, isFalse);
  });
}
