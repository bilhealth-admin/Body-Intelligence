import '../../features/commerce/domain/store_catalog_configuration.dart';
import '../../features/ads/services/admob_configuration.dart';
import '../../features/ads/services/admob_qa_configuration.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum EnvironmentProfile { development, testing, staging, production }

class AppEnvironment {
  const AppEnvironment._();

  static const String _profileName = String.fromEnvironment(
    'BIL_ENVIRONMENT',
    defaultValue: 'development',
  );
  static const bool _explicitCloudOnly =
      _profileName == 'testing' ||
      _profileName == 'staging' ||
      _profileName == 'qa';

  static const bool useSupabase = bool.fromEnvironment(
    'BIL_USE_SUPABASE',
    defaultValue: true,
  );
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: _explicitCloudOnly ? '' : 'https://$productionSupabaseHost',
  );
  static const productionSupabaseHost = 'tgmanzhqulksykhslrzb.supabase.co';
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: _explicitCloudOnly
        ? ''
        : 'sb_publishable_eMoUVfgwfU0RpQOwPJr-yw_ZgtStgld',
  );
  static const String serverUrl = String.fromEnvironment('BIL_SERVER_URL');

  /// Authenticated BIL Edge Function URL. Provider credentials must never be
  /// supplied to the mobile build; they belong in the server secret store.
  static const String mealVisionEndpoint = String.fromEnvironment(
    'BIL_MEAL_VISION_ENDPOINT',
  );
  static const bool paymentsEnabled = bool.fromEnvironment(
    'BIL_PAYMENTS_ENABLED',
    defaultValue: false,
  );
  static const bool emailOtpEnabled = bool.fromEnvironment(
    'BIL_EMAIL_OTP_ENABLED',
    defaultValue: false,
  );

  /// Controls whether Facebook is part of the compiled authentication surface.
  /// Omitted defines fail closed for local, unsigned, and ad-hoc builds.
  static const bool facebookLoginEnabled = bool.fromEnvironment(
    'BIL_FACEBOOK_LOGIN_ENABLED',
    defaultValue: false,
  );

  /// Separately gates interaction so a review build can expose a non-actionable
  /// entry point while provider readiness is incomplete. Reviewed signed
  /// release workflows set both Facebook gates explicitly.
  static const bool facebookLoginReady = bool.fromEnvironment(
    'BIL_FACEBOOK_LOGIN_READY',
    defaultValue: false,
  );
  static const bool pushEnabled = bool.fromEnvironment(
    'BIL_PUSH_ENABLED',
    defaultValue: false,
  );
  static const bool pushProviderReady = bool.fromEnvironment(
    'BIL_PUSH_PROVIDER_READY',
    defaultValue: false,
  );
  static const bool communityEnabled = bool.fromEnvironment(
    'BIL_COMMUNITY_ENABLED',
    defaultValue: true,
  );

  /// Advertising is opt-in at build configuration level and fails closed.
  ///
  /// BIL never ships fallback, demo, or test ad identifiers. Enabling this
  /// switch alone is insufficient: a reviewed provider adapter and both
  /// production placement identifiers must also be supplied.
  static const bool adsEnabled = bool.fromEnvironment(
    'BIL_ADS_ENABLED',
    defaultValue: false,
  );
  static const bool adProviderReady = bool.fromEnvironment(
    'BIL_AD_PROVIDER_READY',
    defaultValue: false,
  );
  static const String androidContextualAdUnitId = String.fromEnvironment(
    'BIL_ADMOB_ANDROID_BANNER_ID',
  );
  static const String iosContextualAdUnitId = String.fromEnvironment(
    'BIL_ADMOB_IOS_BANNER_ID',
  );
  static const String androidAdMobAppId = String.fromEnvironment(
    'BIL_ADMOB_ANDROID_APP_ID',
  );
  static const String iosAdMobAppId = String.fromEnvironment(
    'BIL_ADMOB_IOS_APP_ID',
  );
  static const String adMobPublisherId = String.fromEnvironment(
    'BIL_ADMOB_PUBLISHER_ID',
  );
  static const adMobQa = AdMobQaConfiguration(
    mode: String.fromEnvironment('BIL_ADMOB_QA_MODE'),
    isTestingProfile: _profileName == 'testing',
    supabaseUrl: supabaseUrl,
    supabaseKey: supabaseAnonKey,
    approvedManagedOrigin: 'https://tkwtnoycdelthnxwtpdo.supabase.co',
    approvedManagedKeySha256:
        'd0582ad25c930dcba532675ae6a75dcc174104f00110260f6ed058527a16c8bd',
    isolatedBackendOrigin: String.fromEnvironment(
      'BIL_ADMOB_QA_BACKEND_ORIGIN',
    ),
    otherServiceUrls: [serverUrl, mealVisionEndpoint],
    externalIntegrationsEnabled:
        paymentsEnabled || pushEnabled || facebookLoginEnabled,
    testDeviceId: String.fromEnvironment('BIL_ADMOB_QA_TEST_DEVICE_ID'),
    umpDebugGeography: String.fromEnvironment(
      'BIL_ADMOB_QA_UMP_DEBUG_GEOGRAPHY',
    ),
    umpTestDeviceId: String.fromEnvironment('BIL_ADMOB_QA_UMP_TEST_DEVICE_ID'),
  );

  static EnvironmentProfile get profile => switch (_profileName) {
    'development' => EnvironmentProfile.development,
    'testing' => EnvironmentProfile.testing,
    'staging' => EnvironmentProfile.staging,
    _ => EnvironmentProfile.production,
  };

  static bool get isProduction => profile == EnvironmentProfile.production;

  static bool get cloudConfigured => isCloudConfigurationReady(
    useSupabase: useSupabase,
    supabaseUrl: supabaseUrl,
    supabaseAnonKey: supabaseAnonKey,
    requiresIsolatedCloud: _explicitCloudOnly,
    adMobQa: adMobQa,
  );

  static bool isCloudConfigurationReady({
    required bool useSupabase,
    required String supabaseUrl,
    required String supabaseAnonKey,
    required bool requiresIsolatedCloud,
    required AdMobQaConfiguration adMobQa,
  }) {
    if (!useSupabase ||
        supabaseUrl.isEmpty ||
        supabaseAnonKey.isEmpty ||
        (adMobQa.requested && !adMobQa.enabled)) {
      return false;
    }
    if (!requiresIsolatedCloud) return true;

    final endpoint = Uri.tryParse(supabaseUrl);
    if (endpoint == null ||
        !endpoint.hasAuthority ||
        endpoint.authority.contains('@') ||
        endpoint.hasQuery ||
        endpoint.hasFragment ||
        (endpoint.path.isNotEmpty && endpoint.path != '/')) {
      return false;
    }
    final host = endpoint.host.toLowerCase().replaceFirst(RegExp(r'\.+$'), '');
    if (host.isEmpty ||
        const {
          'bilhealth.com',
          'www.bilhealth.com',
          productionSupabaseHost,
        }.contains(host)) {
      return false;
    }
    return endpoint.scheme == 'https' ||
        (endpoint.scheme == 'http' &&
            const {'localhost', '127.0.0.1', '::1'}.contains(host));
  }

  static bool get supabaseRuntimeReady {
    if (!cloudConfigured) return false;
    try {
      return Supabase.instance.isInitialized;
    } on AssertionError {
      return false;
    }
  }

  static bool get serverConfigured => serverUrl.startsWith('https://');
  static bool get mealVisionConfigured =>
      cloudConfigured && mealVisionEndpoint.startsWith('https://');
  // AI Coach is served by the authenticated Supabase Edge Function. A legacy
  // standalone BIL_SERVER_URL is optional and must not disable the coach.
  static bool get aiConfigured => cloudConfigured;

  /// The default payment gate is closed even when all dependencies are ready.
  /// Keep the same readiness contract for compiled builds and isolated checks.
  static bool isCommerceConfigurationReady({
    required bool cloudConfigured,
    bool paymentsEnabled = false,
    required bool consumerProductsConfigured,
    required bool legalLinksConfigured,
  }) =>
      cloudConfigured &&
      paymentsEnabled &&
      consumerProductsConfigured &&
      legalLinksConfigured;

  static bool get commerceConfigured => isCommerceConfigurationReady(
    cloudConfigured: cloudConfigured,
    paymentsEnabled: paymentsEnabled,
    consumerProductsConfigured:
        StoreCatalogConfiguration.consumerProductsConfigured,
    legalLinksConfigured: StoreCatalogConfiguration.legalLinksConfigured,
  );
  static bool get communityConfigured => cloudConfigured && communityEnabled;
  static bool get pushConfigured =>
      communityConfigured && pushEnabled && pushProviderReady;

  static bool get adsConfigured =>
      adsEnabled &&
      adProviderReady &&
      BilAdMobConfiguration.isProductionConfiguration(
        publisherId: adMobPublisherId,
        appId: androidAdMobAppId,
        bannerId: androidContextualAdUnitId,
      ) &&
      BilAdMobConfiguration.isProductionConfiguration(
        publisherId: adMobPublisherId,
        appId: iosAdMobAppId,
        bannerId: iosContextualAdUnitId,
      );
}
