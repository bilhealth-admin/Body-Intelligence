import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../shared/consent/consent_presentation_queue.dart';

abstract interface class AdSdkPrivacyBoundary {
  Future<bool> permitsSdkRequests();
}

/// Apple tracking permission gates advertising SDK calls only. Users can
/// decline and continue using BIL, and Android has no Apple permission step.
final class IosAdSdkPrivacyBoundary implements AdSdkPrivacyBoundary {
  const IosAdSdkPrivacyBoundary({
    this.channel = const MethodChannel('bil/ads_privacy'),
    this.statusTimeout = const Duration(seconds: 2),
    this.platformOverride,
  });

  final MethodChannel channel;
  final Duration statusTimeout;
  @visibleForTesting
  final TargetPlatform? platformOverride;

  TargetPlatform get _platform => platformOverride ?? defaultTargetPlatform;

  @override
  Future<bool> permitsSdkRequests() async {
    if (kIsWeb) return false;
    if (_platform == TargetPlatform.android) return true;
    return _platform == TargetPlatform.iOS && await _status() == 'authorized';
  }

  /// Called only from advertising consent UI for the eligible current owner.
  /// Ordinary SDK checks above never present a prompt.
  Future<bool> requestAuthorizationIfNeeded({
    required bool Function() stillEligible,
  }) async {
    if (kIsWeb || !stillEligible()) return false;
    if (_platform == TargetPlatform.android) return true;
    if (_platform != TargetPlatform.iOS) return false;
    return bilConsentPresentationQueue.run(() async {
      if (!stillEligible()) return false;
      final status = await _status();
      if (!stillEligible()) return false;
      if (status == 'authorized') return true;
      if (status != 'notDetermined') return false;
      try {
        // The system sheet is user-controlled. Only status queries have a
        // timeout; do not time out or duplicate a pending permission request.
        final result = await channel.invokeMapMethod<String, Object?>(
          'requestIosAdTrackingAuthorization',
        );
        return stillEligible() &&
            result?['trackingAuthorizationStatus'] == 'authorized' &&
            await permitsSdkRequests() &&
            stillEligible();
      } on Object {
        return false;
      }
    });
  }

  Future<Object?> _status() async {
    try {
      final value = await channel
          .invokeMapMethod<String, Object?>('iosAdPrivacyStatus')
          .timeout(statusTimeout);
      return value?['trackingAuthorizationStatus'];
    } on Object {
      return null;
    }
  }
}
