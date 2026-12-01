import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../app/environment/app_environment.dart';
import 'admob_configuration.dart';
import 'admob_qa_configuration.dart';

/// Reads the identity in the installed manifest/plist, not its Dart defines.
Future<bool> verifyAdMobQaNativeIdentity({
  AdMobQaConfiguration configuration = AppEnvironment.adMobQa,
  TargetPlatform? platformOverride,
  MethodChannel channel = const MethodChannel('bil/ads_privacy'),
}) async {
  if (!configuration.enabled || kIsWeb) return false;
  final platform = switch (platformOverride ?? defaultTargetPlatform) {
    TargetPlatform.android => BilAdPlatform.android,
    TargetPlatform.iOS => BilAdPlatform.ios,
    _ => null,
  };
  if (platform == null) return false;
  try {
    final identity = await channel
        .invokeMapMethod<String, String>('adMobQaIdentity')
        .timeout(const Duration(seconds: 2));
    return configuration.matchesNativeIdentity(
      platform: platform,
      packageName: identity?['packageName'],
      appId: identity?['appId'],
    );
  } on Object {
    return false;
  }
}
