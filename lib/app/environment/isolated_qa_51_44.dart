import 'dart:convert';

import 'package:crypto/crypto.dart';

const _origin = 'https://tkwtnoycdelthnxwtpdo.supabase.co';
const _approvedKeySha256 =
    'd0582ad25c930dcba532675ae6a75dcc174104f00110260f6ed058527a16c8bd';

/// Checks the effective compile-time values before the public app bootstrap.
void verifyIsolatedQaTarget() {
  const key = String.fromEnvironment('SUPABASE_ANON_KEY');
  const validConfiguration =
      bool.fromEnvironment('BIL_EXISTING_STORE_QA') &&
      String.fromEnvironment('BIL_APPLE_BUNDLE_ID') ==
          'com.bilhealth.bodyintelligencelog' &&
      String.fromEnvironment('BIL_GOOGLE_PACKAGE_NAME') ==
          'com.bilhealth.bodyintelligencelog' &&
      String.fromEnvironment('BIL_ENVIRONMENT') == 'testing' &&
      bool.fromEnvironment('BIL_USE_SUPABASE') &&
      String.fromEnvironment('SUPABASE_URL') == _origin &&
      String.fromEnvironment('BIL_MEAL_VISION_ENDPOINT') ==
          '$_origin/functions/v1/analyze-meal' &&
      String.fromEnvironment('BIL_SERVER_URL') == '' &&
      String.fromEnvironment('BIL_LOCAL_AI_URL') == '' &&
      String.fromEnvironment('BIL_LOCAL_AI_API_KEY') == '' &&
      bool.hasEnvironment('BIL_CATALOG_MANIFEST_URL') &&
      String.fromEnvironment('BIL_CATALOG_MANIFEST_URL') == '' &&
      String.fromEnvironment('BIL_ADMOB_QA_MODE') == '' &&
      bool.fromEnvironment('BIL_MOBILE_INTEGRITY_REQUIRED') &&
      !bool.fromEnvironment('BIL_PAYMENTS_ENABLED') &&
      !bool.fromEnvironment('BIL_ADS_ENABLED') &&
      !bool.fromEnvironment('BIL_PUSH_ENABLED') &&
      !bool.fromEnvironment('BIL_FACEBOOK_LOGIN_ENABLED') &&
      !bool.fromEnvironment('BIL_COMMUNITY_ENABLED');
  if (!validConfiguration ||
      !key.startsWith('sb_publishable_') ||
      sha256.convert(utf8.encode(key)).toString() != _approvedKeySha256) {
    throw StateError('isolated_qa_configuration_rejected');
  }
}
