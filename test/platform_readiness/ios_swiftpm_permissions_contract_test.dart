import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iOS permission strategies stay enabled in SwiftPM builds', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final lock = File('pubspec.lock').readAsStringSync();
    final project = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    final info = File('ios/Runner/Info.plist').readAsStringSync();

    expect(
      pubspec,
      matches(
        RegExp(
          r'^flutter:\s+.*?^  config:\s+.*?^    enable-swift-package-manager: true$',
          multiLine: true,
          dotAll: true,
        ),
      ),
      reason: 'The project must not depend on a developer machine global flag.',
    );
    expect(
      lock,
      matches(
        RegExp(
          r'^  permission_handler_apple:\r?\n'
          r'(?:^ {4}[^\r\n]*\r?\n)*'
          r'^    version: "9\.6\.5"\r?$',
          multiLine: true,
        ),
      ),
      reason:
          '9.6.5 retains the SwiftPM Info.plist lookup and includes the iOS 27 notification fix.',
    );
    expect(project, contains('FlutterGeneratedPluginSwiftPackage'));

    for (final key in <String>[
      'NSCameraUsageDescription',
      'NSMicrophoneUsageDescription',
      'NSSpeechRecognitionUsageDescription',
      'NSPhotoLibraryUsageDescription',
    ]) {
      expect(
        info,
        contains('<key>$key</key>'),
        reason: '$key enables its permission_handler_apple SwiftPM strategy.',
      );
    }

    // The SwiftPM permission manifest enables PERMISSION_NOTIFICATIONS by
    // default because notification authorization has no Info.plist usage key.
    // Do not add fake usage-description keys for it.
    expect(info, isNot(contains('NSNotificationsUsageDescription')));
  });
}
