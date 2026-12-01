import 'dart:io';

import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/features/auth/supabase_auth_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('premium login exposes guarded OAuth and required privacy access', () {
    final page = File(
      'lib/features/auth/premium_login_page.dart',
    ).readAsStringSync();
    final service = File(
      'lib/features/auth/supabase_auth_service.dart',
    ).readAsStringSync();

    for (final provider in ['google', 'apple', 'facebook']) {
      expect(page, contains('OAuthProvider.$provider'));
      expect(page, contains("Key('oauth-$provider')"));
    }
    expect(page, contains('AppEnvironment.cloudConfigured'));
    expect(page, contains("context.push('/legal/privacy')"));
    expect(page, contains('AuthEntryCopyKey.privacyPolicy'));
    expect(service, contains('client.auth.signInWithOAuth'));
    expect(service, contains('signInWithGoogleNative'));
    expect(service, contains('nativeGoogleSignIn.authenticate()'));
    expect(service, isNot(contains('signInWithFacebookNative')));
    expect(service, isNot(contains('native_facebook_sign_in.dart')));
    expect(page, contains('SupabaseAuthService.usesNativeFacebookOAuth('));
    expect(service, contains('BilNativeFacebookOAuth().authenticate(client)'));
    expect(page, contains('!nativeGoogle && !nativeFacebook'));
    expect(service, contains('signInWithAppleNative'));
    expect(service, contains('client.auth.signInWithIdToken'));
    expect(service, contains('client.auth.generateRawNonce'));
    expect(page, contains('defaultTargetPlatform == TargetPlatform.iOS'));
    expect(page, isNot(contains('TargetPlatform.macOS')));
    expect(page, contains('authService.signInWithAppleNative()'));
    expect(page, contains('authService.signInWithGoogleNative()'));
    expect(page, contains('authService.waitForAuthenticatedSession('));
    expect(page, contains('knownSession: nativeResponse?.session'));
    expect(service, contains('client.auth.currentSession'));
    expect(service, contains('onAuthStateChange'));
    expect(service, contains('Session? knownSession'));
    expect(service, contains('observedSession = session'));
    expect(
      page,
      contains("context.go('/startup', extra: nativeResponse?.session)"),
    );
    expect(page, contains('SignInWithAppleButton('));
    expect(page, contains('SignInWithAppleButtonStyle.black'));
    expect(page, contains('SignInWithAppleButtonStyle.white'));
    expect(service, contains("'https://www.bilhealth.com/auth/callback'"));
    expect(service, contains('redirectTo: oauthRedirectUriFor('));
    expect(
      SupabaseAuthService.oauthRedirectUriFor(
        OAuthProvider.google,
        isWeb: false,
        platform: TargetPlatform.android,
      ),
      SupabaseAuthService.oauthRedirectUri,
    );
    expect(
      SupabaseAuthService.oauthRedirectUriFor(
        OAuthProvider.google,
        isWeb: false,
        platform: TargetPlatform.iOS,
      ),
      SupabaseAuthService.oauthRedirectUri,
    );

    for (final removed in [
      'Welcome back',
      'Your private health intelligence is ready',
      'We will never post anything without your permission',
      'Continue privately on this device',
      'Create a BIL account',
    ]) {
      expect(page, isNot(contains(removed)), reason: removed);
    }
  });

  test('ordinary emulator builds cannot silently disable production auth', () {
    const profile = String.fromEnvironment(
      'BIL_ENVIRONMENT',
      defaultValue: 'development',
    );
    final isolated = const {'testing', 'staging', 'qa'}.contains(profile);
    expect(
      AppEnvironment.useSupabase,
      const bool.fromEnvironment('BIL_USE_SUPABASE', defaultValue: true),
    );
    if (!const bool.hasEnvironment('SUPABASE_URL')) {
      expect(
        AppEnvironment.supabaseUrl,
        isolated ? '' : 'https://${AppEnvironment.productionSupabaseHost}',
      );
    }
    if (!const bool.hasEnvironment('SUPABASE_ANON_KEY')) {
      final key = AppEnvironment.supabaseAnonKey;
      expect(
        isolated ? key.isEmpty : key.startsWith('sb_publishable_'),
        isTrue,
      );
    }

    final disablesProductionAuth = RegExp(
      r'''--dart-define(?:=|\s+)["']?(?:'''
      r'''BIL_USE_SUPABASE\s*=\s*["']?false|'''
      r'''BIL_ENVIRONMENT\s*=\s*["']?(?:testing|staging|qa))\b''',
    );
    final ordinaryBuild = File('.github/workflows/android_debug_build.yml');
    expect(
      ordinaryBuild.readAsStringSync(),
      isNot(contains(disablesProductionAuth)),
      reason: 'The ordinary Android debug build must keep auth available',
    );
  });

  test(
    'browser OAuth stays in the iOS sheet and Google stays native on mobile',
    () {
      expect(
        SupabaseAuthService.oauthLaunchModeFor(
          OAuthProvider.facebook,
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        LaunchMode.inAppBrowserView,
      );
      expect(
        SupabaseAuthService.oauthLaunchModeFor(
          OAuthProvider.google,
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        LaunchMode.inAppBrowserView,
      );
      expect(
        SupabaseAuthService.oauthLaunchModeFor(
          OAuthProvider.google,
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        LaunchMode.externalApplication,
      );
      expect(
        SupabaseAuthService.oauthLaunchModeFor(
          OAuthProvider.apple,
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        LaunchMode.inAppBrowserView,
      );
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        expect(
          SupabaseAuthService.oauthLaunchModeFor(
            OAuthProvider.facebook,
            isWeb: false,
            platform: platform,
          ),
          platform == TargetPlatform.iOS
              ? LaunchMode.inAppBrowserView
              : LaunchMode.externalApplication,
        );
        expect(
          SupabaseAuthService.oauthRedirectUriFor(
            OAuthProvider.facebook,
            isWeb: false,
            platform: platform,
          ),
          SupabaseAuthService.oauthRedirectUri,
        );
      }
      for (final provider in [
        OAuthProvider.facebook,
        OAuthProvider.google,
        OAuthProvider.apple,
      ]) {
        for (final platform in TargetPlatform.values) {
          expect(
            SupabaseAuthService.oauthLaunchModeFor(
              provider,
              isWeb: true,
              platform: platform,
            ),
            LaunchMode.externalApplication,
            reason: 'Web does not use the native iOS browser sheet.',
          );
        }
      }
      expect(
        SupabaseAuthService.usesNativeAndroidGoogleSignIn(
          OAuthProvider.google,
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        isTrue,
      );
      expect(
        SupabaseAuthService.usesNativeAndroidGoogleSignIn(
          OAuthProvider.google,
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        isFalse,
      );
      expect(
        SupabaseAuthService.usesNativeIosGoogleSignIn(
          OAuthProvider.google,
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        isTrue,
      );
      expect(
        SupabaseAuthService.usesNativeIosGoogleSignIn(
          OAuthProvider.google,
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        isFalse,
      );
    },
  );

  test('new premium login source is clean UTF-8', () {
    final page = File(
      'lib/features/auth/premium_login_page.dart',
    ).readAsStringSync();
    for (final marker in ['Ã', 'Â', 'â€™', 'â€”', 'Ø§', 'Ù']) {
      expect(page, isNot(contains(marker)), reason: marker);
    }
  });
}
