import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'admob_configuration.dart';

enum AdMobQaUmpRegion { eea, regulatedUsState, other }

/// Private, side-by-side ad testing. An invalid explicit QA request must
/// never select the ordinary ad path.
final class AdMobQaConfiguration {
  const AdMobQaConfiguration({
    required this.mode,
    required this.isTestingProfile,
    required this.supabaseUrl,
    required this.isolatedBackendOrigin,
    this.supabaseKey = '',
    this.approvedManagedOrigin = '',
    this.approvedManagedKeySha256 = '',
    this.otherServiceUrls = const [],
    this.externalIntegrationsEnabled = false,
    this.testDeviceId = '',
    this.umpDebugGeography = '',
    this.umpTestDeviceId = '',
  });

  static const applicationId = 'com.bilhealth.bodyintelligencelog.adqa';
  static const androidSampleApp = 'ca-app-pub-3940256099942544~3347511713';
  static const iosSampleApp = 'ca-app-pub-3940256099942544~1458002511';

  final String mode;
  final bool isTestingProfile;
  final String supabaseUrl;
  final String isolatedBackendOrigin;
  final String supabaseKey;
  final String approvedManagedOrigin;
  final String approvedManagedKeySha256;
  final List<String> otherServiceUrls;
  final bool externalIntegrationsEnabled;
  final String testDeviceId;
  final String umpDebugGeography;

  /// The test-device hash shown by UMP on this platform.
  final String umpTestDeviceId;

  bool get requested => mode.isNotEmpty;
  bool get simulatesNoFill => mode == 'no-fill';

  bool get enabled {
    if ((mode != 'demo' && !simulatesNoFill) ||
        !isTestingProfile ||
        externalIntegrationsEnabled ||
        (testDeviceId.isNotEmpty && !_testId.hasMatch(testDeviceId))) {
      return false;
    }
    // A partial debug setup would otherwise reach UMP with the device's real
    // geography. The SDK-free no-fill simulation never uses these settings.
    if (!simulatesNoFill &&
        (umpDebugGeography.isNotEmpty || umpTestDeviceId.isNotEmpty) &&
        (_requestedUmpRegion == null || !_testId.hasMatch(umpTestDeviceId))) {
      return false;
    }
    final approvedOrigin =
        _publishableKey.hasMatch(supabaseKey) &&
            sha256.convert(utf8.encode(supabaseKey)).toString() ==
                approvedManagedKeySha256
        ? approvedManagedOrigin
        : '';
    final origin = _qaOrigin(
      isolatedBackendOrigin,
      originOnly: true,
      approvedManagedOrigin: approvedOrigin,
    );
    if (origin == null ||
        _qaOrigin(
              supabaseUrl,
              originOnly: true,
              approvedManagedOrigin: approvedOrigin,
            ) !=
            origin) {
      return false;
    }
    return otherServiceUrls.every(
      (url) =>
          url.isEmpty ||
          _qaOrigin(url, approvedManagedOrigin: approvedOrigin) == origin,
    );
  }

  bool get inspectorEnabled =>
      enabled && !simulatesNoFill && testDeviceId.isNotEmpty;

  AdMobQaUmpRegion? get _requestedUmpRegion => switch (umpDebugGeography) {
    'eea' => AdMobQaUmpRegion.eea,
    'regulated-us-state' => AdMobQaUmpRegion.regulatedUsState,
    'other' => AdMobQaUmpRegion.other,
    _ => null,
  };

  AdMobQaUmpRegion? get umpDebugRegion =>
      enabled && !simulatesNoFill ? _requestedUmpRegion : null;

  bool matchesNativeIdentity({
    required BilAdPlatform platform,
    required String? packageName,
    required String? appId,
  }) =>
      enabled &&
      packageName == applicationId &&
      appId ==
          switch (platform) {
            BilAdPlatform.android => androidSampleApp,
            BilAdPlatform.ios => iosSampleApp,
          };

  static final _testId = RegExp(r'^[a-fA-F0-9]{32}$');
  static final _decimal = RegExp(r'^(0|[1-9][0-9]{0,2})$');
  static final _managedSupabaseHost = RegExp(r'^[a-z0-9]{20}\.supabase\.co$');
  static final _publishableKey = RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$');
  static const _productionHost = 'tgmanzhqulksykhslrzb.supabase.co';

  static String? _qaOrigin(
    String value, {
    bool originOnly = false,
    required String approvedManagedOrigin,
  }) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        (originOnly && uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    if (uri.host != _productionHost &&
        uri.port == 443 &&
        _managedSupabaseHost.hasMatch(uri.host) &&
        uri.origin == approvedManagedOrigin) {
      return uri.origin;
    }
    final parts = uri.host.split('.');
    if (parts.length != 4 || parts.any((part) => !_decimal.hasMatch(part))) {
      return null;
    }
    final ip = parts.map(int.parse).toList(growable: false);
    if (ip.any((octet) => octet > 255)) return null;
    final private =
        ip[0] == 10 ||
        ip[0] == 127 ||
        (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) ||
        (ip[0] == 192 && ip[1] == 168);
    return private ? uri.origin : null;
  }
}
