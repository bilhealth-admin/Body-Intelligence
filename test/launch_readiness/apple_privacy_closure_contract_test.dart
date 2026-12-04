import 'dart:io';

import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_apple_ai_privacy.dart';
import 'package:flutter_test/flutter_test.dart';

String _declarationFor(String manifest, String dataType) {
  final token = '<string>$dataType</string>';
  final tokenIndex = manifest.indexOf(token);
  if (tokenIndex < 0) return '';
  final start = manifest.lastIndexOf('<dict>', tokenIndex);
  final end = manifest.indexOf('</dict>', tokenIndex);
  if (start < 0 || end < 0) return '';
  return manifest.substring(start, end + '</dict>'.length);
}

String _librarySource(String path) {
  final library = File(path);
  final entrypoint = library.readAsStringSync();
  final parts = RegExp(r"part '([^']+)';")
      .allMatches(entrypoint)
      .map((match) => File('${library.parent.path}/${match.group(1)!}'));
  return <String>[
    entrypoint,
    for (final part in parts) part.readAsStringSync(),
  ].join('\n');
}

void main() {
  test('Apple AI consent copy is complete across all 25 locales', () {
    expect(AppleAiPrivacyRuntimeCopy.supported, RuntimeCopy.supported);
    for (final entry in AppleAiPrivacyRuntimeCopy.values.entries) {
      expect(
        entry.value.keys.toSet(),
        RuntimeCopy.supported,
        reason: entry.key,
      );
      for (final locale in RuntimeCopy.supported) {
        final localized = RuntimeCopy.resolve(entry.key, locale);
        expect(localized, isNotNull, reason: '$locale: ${entry.key}');
        expect(localized!.trim(), isNotEmpty, reason: '$locale: ${entry.key}');
      }
    }
  });

  test('Apple app-owned privacy manifest matches the linked-data boundary', () {
    final manifest = File(
      'ios/Runner/PrivacyInfo.xcprivacy',
    ).readAsStringSync();

    expect(manifest, contains('<key>NSPrivacyTracking</key><false/>'));
    expect(manifest, contains('<key>NSPrivacyTrackingDomains</key><array/>'));

    const expectedTypes = <String>{
      'NSPrivacyCollectedDataTypeName',
      'NSPrivacyCollectedDataTypeEmailAddress',
      'NSPrivacyCollectedDataTypePhoneNumber',
      'NSPrivacyCollectedDataTypeHealth',
      'NSPrivacyCollectedDataTypeFitness',
      'NSPrivacyCollectedDataTypeUserID',
      'NSPrivacyCollectedDataTypeDeviceID',
      'NSPrivacyCollectedDataTypeContacts',
      'NSPrivacyCollectedDataTypeOtherUserContent',
      'NSPrivacyCollectedDataTypeCustomerSupport',
      'NSPrivacyCollectedDataTypeEmailsOrTextMessages',
      'NSPrivacyCollectedDataTypePhotosorVideos',
      'NSPrivacyCollectedDataTypePurchaseHistory',
      'NSPrivacyCollectedDataTypeProductInteraction',
      'NSPrivacyCollectedDataTypeSearchHistory',
      'NSPrivacyCollectedDataTypePerformanceData',
      'NSPrivacyCollectedDataTypeOtherDiagnosticData',
      'NSPrivacyCollectedDataTypeOtherDataTypes',
    };
    final declaredTypes = RegExp(
      r'<key>NSPrivacyCollectedDataType</key>\s*<string>([^<]+)</string>',
    ).allMatches(manifest).map((match) => match.group(1)!).toSet();
    expect(declaredTypes, expectedTypes);

    for (final dataType in expectedTypes) {
      final declaration = _declarationFor(manifest, dataType);
      expect(declaration, isNotEmpty, reason: 'Missing $dataType');
      expect(
        declaration,
        contains('NSPrivacyCollectedDataTypePurposeAppFunctionality'),
      );
      if (dataType == 'NSPrivacyCollectedDataTypeUserID' ||
          dataType == 'NSPrivacyCollectedDataTypeProductInteraction') {
        expect(
          declaration,
          contains('NSPrivacyCollectedDataTypePurposeAnalytics'),
          reason: 'Creator view counts retain the authenticated viewer ID.',
        );
      }
      expect(
        declaration,
        matches(
          RegExp(r'<key>NSPrivacyCollectedDataTypeTracking</key>\s*<false/>'),
        ),
      );
      expect(
        declaration,
        matches(
          RegExp(
            '<key>NSPrivacyCollectedDataTypeLinked</key>\\s*'
            '<true/>',
          ),
        ),
        reason: '$dataType must remain conservatively account-linked',
      );
    }

    // These are app-owned declarations only. Linked SDKs supply their own
    // manifests; Runner's values do not certify the Xcode aggregate or labels.
    for (final excluded in <String>[
      'NSPrivacyCollectedDataTypeAudioData',
      'NSPrivacyCollectedDataTypeAdvertisingData',
      'NSPrivacyCollectedDataTypeCrashData',
      'NSPrivacyCollectedDataTypePreciseLocation',
    ]) {
      expect(manifest, isNot(contains(excluded)));
    }
  });

  test('app-owned Community UUID relationships are disclosed as Contacts', () {
    final manifest = File(
      'ios/Runner/PrivacyInfo.xcprivacy',
    ).readAsStringSync();
    final contacts = _declarationFor(
      manifest,
      'NSPrivacyCollectedDataTypeContacts',
    );
    expect(contacts, isNotEmpty);
    expect(
      contacts,
      contains('NSPrivacyCollectedDataTypePurposeAppFunctionality'),
    );
    expect(
      contacts,
      contains('NSPrivacyCollectedDataTypePurposeProductPersonalization'),
    );

    final connections = _librarySource(
      'lib/features/community/data/community_repository.dart',
    );
    final social = File(
      'lib/features/community/data/community_social_repository_mixin.dart',
    ).readAsStringSync();
    expect(connections, contains("rpc('bil_follow_member'"));
    expect(connections, contains("'p_followed_id': userId"));
    expect(social, contains("'bil_social_request_friend_v2'"));
    expect(social, contains("'p_user_id': addresseeId"));

    final foundation = File(
      'supabase/migrations/202608020002_bil_community_foundation.sql',
    ).readAsStringSync();
    final follows = File(
      'supabase/migrations/202608040002_bil_community_cloud_completion.sql',
    ).readAsStringSync();
    for (final field in ['requester_id', 'addressee_id']) {
      expect(
        foundation,
        contains('$field uuid not null references auth.users(id)'),
      );
    }
    for (final field in ['follower_id', 'followed_id']) {
      expect(
        follows,
        contains('$field uuid not null references auth.users(id)'),
      );
    }
    final friendWrite = File(
      'supabase/migrations/20261003011205_community_profileless_friend_request_e2e_20261003.sql',
    ).readAsStringSync();
    final followWrite = File(
      'supabase/migrations/20260924071037_community_current_build_backend_repairs.sql',
    ).readAsStringSync();
    expect(friendWrite, contains('v_actor uuid := (select auth.uid())'));
    expect(friendWrite, contains('values (v_actor, p_addressee_id)'));
    expect(followWrite, contains('values (v_actor, p_followed_id)'));

    final feed = File(
      'supabase/migrations/20261003093710_community_feed_modes_v1.sql',
    ).readAsStringSync();
    expect(feed, contains("when p_mode<>'for_you' then 0"));
    expect(
      feed,
      contains('f.requester_id=v_uid and f.addressee_id=p.author_id'),
    );
    expect(feed, contains('f.follower_id=v_uid and f.followed_id=p.author_id'));
    expect(feed, contains('then 40 else 0 end'));
    expect(feed, contains('then 30 else 0 end'));
  });

  test('source evidence supports search, support, performance and diagnostics', () {
    final foodClient = File(
      'lib/features/nutrition/services/trusted_food_network_search_resolver.dart',
    ).readAsStringSync();
    final foodGateway = File(
      'supabase/functions/food-search/index.ts',
    ).readAsStringSync();
    final supportSchema = File(
      'supabase/migrations/202608110002_bil_diary_sharing_and_support_contracts.sql',
    ).readAsStringSync();
    final usageSchema = File(
      'supabase/migrations/202608110004_bil_ai_coach_weekly_usage_and_boost.sql',
    ).readAsStringSync();
    final observability = File(
      'lib/app/services/app_observability.dart',
    ).readAsStringSync();

    expect(foodClient, contains(".invoke(\n            'food-search'"));
    expect(foodClient, contains("'query': normalizedQuery"));
    expect(foodGateway, contains('readBoundedJsonObject(request)'));
    expect(foodGateway, contains('const body = boundedBody.value'));
    expect(foodGateway, contains('const details = body.mode === "details"'));
    expect(
      foodGateway,
      contains(
        r'const query = details ? "" : text(body.query).replace(/\s+/g, " ")',
      ),
    );
    expect(
      foodGateway,
      contains('if (!details && (query.length < 2 || query.length > 120))'),
    );
    expect(foodGateway, contains('api.nal.usda.gov/fdc/v1/foods/search'));
    expect(foodGateway, isNot(contains('search_history')));

    expect(supportSchema, contains('public.bil_support_requests'));
    expect(supportSchema, contains('owner_id uuid not null'));
    expect(supportSchema, contains('p_client_context jsonb'));

    expect(usageSchema, contains('public.bil_ai_usage_events'));
    expect(usageSchema, contains('owner_id uuid not null'));
    expect(usageSchema, contains('latency_ms integer'));
    expect(observability, contains('DisabledProductAnalytics'));
    expect(observability, contains('LocalOnlyCrashReporter'));
    expect(observability, contains('bool get uploadsData => false'));
  });

  test('cloud, community, HealthKit and AI disclosures match active code', () {
    final profilePhoto = File(
      'lib/features/profile/services/profile_photo_service.dart',
    ).readAsStringSync();
    final communitySchema = File(
      'supabase/migrations/202608020002_bil_community_foundation.sql',
    ).readAsStringSync();
    final cloudPolicy = File(
      'lib/features/cloud_platform/providers/cloud_sync_providers.dart',
    ).readAsStringSync();
    final cloudProfile = File(
      'lib/features/cloud_platform/services/app_database_cloud_outbox_producer.dart',
    ).readAsStringSync();
    final coachContext = _librarySource(
      'lib/features/intelligence_center/services/coach_context_provider.dart',
    );
    final voicePolicy = File(
      'lib/features/intelligence_center/services/coach_voice_turn_policy.dart',
    ).readAsStringSync();
    final voiceUi =
        [
              'intelligence_conversation_voice.dart',
              'intelligence_conversation_voice_transcript.dart',
            ]
            .map(
              (name) => File(
                'lib/features/intelligence_center/presentation/$name',
              ).readAsStringSync(),
            )
            .join('\n');
    final speechBridge = File(
      'ios/Runner/BILSpeechBridge.swift',
    ).readAsStringSync();

    expect(profilePhoto, contains(".from('profile-avatars')"));
    expect(profilePhoto, contains("'avatar_url': publicUrl"));
    for (final table in <String>[
      'bil_public_profiles',
      'bil_community_posts',
      'bil_messages',
      'bil_community_food_submissions',
      'bil_community_reports',
    ]) {
      expect(communitySchema, contains(table));
    }

    final enabledKinds = RegExp(
      r'enabledKinds: const <CloudEntityKind>\{([\s\S]*?)\}',
    ).firstMatch(cloudPolicy)?.group(1);
    expect(enabledKinds, isNotNull);
    expect(enabledKinds, contains('CloudEntityKind.profile'));
    expect(enabledKinds, contains('CloudEntityKind.weight'));
    expect(enabledKinds, contains('CloudEntityKind.hydration'));
    expect(enabledKinds, isNot(contains('CloudEntityKind.nutrition')));
    expect(cloudProfile, contains("'gender': row.gender"));
    expect(cloudProfile, contains("'age': row.age"));
    expect(
      cloudProfile,
      contains("'medicalConditions': row.medicalConditions"),
    );

    expect(coachContext, contains("'dietaryPreferences'"));
    expect(coachContext, contains('connectedHealth?.deviceVerified == true'));
    expect(
      coachContext,
      matches(
        RegExp(
          r"'sleep'\s*:\s*connectedSleep\s*!=\s*null[\s\S]*?"
          r"'source'\s*:\s*'connected_health'",
        ),
      ),
    );
    expect(voicePolicy, contains('maySendAudio: false'));
    // The owner-claimed transcript, not microphone bytes or a stale text
    // variable, is passed to the existing consent-checked query boundary.
    expect(voiceUi, contains('voiceTranscriptBridge.takeForSubmission('));
    expect(
      voiceUi,
      contains('if (!await _voiceRequestAllowed(request, generation)) return;'),
    );
    expect(voiceUi, contains('textOverride: submission.text'));
    expect(speechBridge, contains('SFSpeechRecognizer'));
    expect(speechBridge, contains('SFSpeechAudioBufferRecognitionRequest'));
  });

  test('public and in-app policies contain the reconciled privacy wording', () {
    final publicPolicy = File('public_site/app.js').readAsStringSync();
    final inAppPolicy = _librarySource(
      'lib/features/settings/legal_document_page.dart',
    );
    final inAppEntrypoint = File(
      'lib/features/settings/legal_document_page.dart',
    ).readAsStringSync();
    expect(inAppEntrypoint, contains("part 'legal_document_ai_privacy.dart';"));
    expect(
      inAppEntrypoint,
      contains(
        "('3. Images, voice, and connected services', _combinedAiPrivacyDisclosure)",
      ),
    );
    final legacyCopy = File(
      'lib/app/localization/runtime_copy_extended.dart',
    ).readAsStringSync();
    final inventory = File(
      'docs/APP_STORE_PRIVACY_DATA_INVENTORY.md',
    ).readAsStringSync();

    for (final required in <String>[
      'New account creation does not request a phone number.',
      'Phone numbers supplied through an earlier registration flow may remain in existing account metadata',
      'public Community avatar',
      'Private messages are stored with access controls but are not end-to-end encrypted.',
      'treats this authenticated processing as linked to the account',
      'Cloud sync is optional and selective: profile/body settings, weight and hydration',
      'Nutrition and goal backup require their own explicit choices',
      'Saved Smart Plans stay on the device unless you separately enable plan backup',
      'A deletion marker may remain',
      'dietary preferences and recent nutrition, weight, activity, sleep, or verified connected-health summaries',
      'Google Gemini, a third-party AI service operated by Google',
      'Meal-photo analysis:',
      'Supabase service and authentication logs can include user ID, IP address, user agent',
      'stores only your language choice in browser local storage',
      'does not currently set BIL marketing cookies or load a BIL web-analytics beacon',
      'Cloudflare delivers and protects the public site',
    ]) {
      expect(publicPolicy, contains(required), reason: 'Missing: $required');
    }
    expect(publicPolicy, contains('لا يطلب إنشاء الحساب الجديد رقم هاتف'));
    expect(publicPolicy, contains('ضمن بيانات الحسابات الحالية'));
    expect(publicPolicy, contains('ليست مشفرة من طرف إلى طرف'));
    expect(publicPolicy, contains('لا يحمّل أداة تحليلات ويب من BIL'));

    expect(inAppPolicy, contains("bilLegalPolicyRevision = '2026-10-19'"));
    expect(inAppPolicy, contains('_smartPlanBackupPrivacySection(context)'));
    final planNotice = File(
      'lib/features/smart_plan/domain/bil_smart_plan_privacy_copy.dart',
    ).readAsStringSync();
    for (final required in [
      'Nutrition and goal backup require separate choices',
      'unless you separately enable plan backup',
      'A deletion marker may remain',
      'does not automatically copy HealthKit or Health Connect records',
    ]) {
      expect(planNotice, contains(required));
    }
    expect(
      inAppPolicy,
      contains('Google Gemini, a third-party AI service operated by Google'),
    );
    expect(inAppPolicy, contains('Raw microphone audio is not sent'));
    expect(inAppPolicy, isNot(contains('Meal images and voice are not sent')));
    expect(
      legacyCopy,
      isNot(contains('each microphone recording is sent once')),
    );
    expect(legacyCopy, isNot(contains('Without Global Voice')));

    for (final documented in <String>[
      'Search History | Yes | App Functionality',
      'Customer Support | Yes | App Functionality',
      'Performance Data | Yes | App Functionality',
      'Other Diagnostic Data | Yes | App Functionality',
      'Other Data Types | Yes | App Functionality; Product Personalization',
      'Selective profile/body, weight and hydration sync',
      'separate choices for nutrition and goal backup',
      'Smart Plan backup is separately enabled',
      'Plan backup does not automatically copy HealthKit or Health Connect records.',
      'Apple/platform speech recognition',
    ]) {
      expect(inventory, contains(documented));
    }
  });

  test('third-party AI consent is explicit and enforced before transmission', () {
    final coachUi = File(
      'lib/features/intelligence_center/presentation/intelligence_query_guard_flow.dart',
    ).readAsStringSync();
    final coachConsentCoordinator = File(
      'lib/features/intelligence_center/services/remote_ai_consent_coordinator.dart',
    ).readAsStringSync();
    final mealConsent = File(
      'lib/features/nutrition/presentation/meal_vision_consent_gate.dart',
    ).readAsStringSync();
    final mealServer = File(
      'supabase/functions/analyze-meal/index.ts',
    ).readAsStringSync();
    final coachServer = File(
      'supabase/functions/ai-coach/server.ts',
    ).readAsStringSync();
    final migration = File(
      'supabase/migrations/202609240001_apple_ai_consent_policy_enforcement.sql',
    ).readAsStringSync();
    final mealConsentMigration = File(
      'supabase/migrations/20260924200207_allow_meal_vision_ai_consent.sql',
    ).readAsStringSync();

    for (final source in <String>[coachUi, mealConsent]) {
      expect(source, contains('third-party AI service operated by Google'));
      expect(source, contains('Google Gemini'));
    }
    expect(coachUi, contains('.grantAndVerify()'));
    expect(coachConsentCoordinator, contains("'p_policy_version': '3'"));
    final grantStart = coachConsentCoordinator.indexOf(
      'Future<bool> _grantCurrent(',
    );
    final revokeStart = coachConsentCoordinator.indexOf(
      'Future<bool> _revokeCurrent(',
    );
    expect(grantStart, greaterThanOrEqualTo(0));
    expect(revokeStart, greaterThan(grantStart));
    final grant = coachConsentCoordinator.substring(grantStart, revokeStart);
    final write = grant.indexOf('await write().timeout(');
    final readback = grant.indexOf('final receipt = await read().timeout(');
    final verified = grant.indexOf('!isCurrentRemoteAiConsentGranted(receipt)');
    final clearDenial = grant.indexOf('await _persistDenial(owner, false);');
    expect(write, greaterThanOrEqualTo(0));
    expect(readback, greaterThan(write));
    expect(verified, greaterThan(readback));
    expect(clearDenial, greaterThan(verified));
    expect(grant, contains('_syncOwner() != owner'));
    expect(grant, contains('_generation != generation'));
    expect(
      grant.indexOf('_granted = true;'),
      greaterThan(clearDenial),
      reason:
          'Allow requires a current server receipt before durable denial clears.',
    );
    expect(
      mealConsent,
      contains("mealVisionConsentPurpose = 'meal_vision_ai'"),
    );
    expect(
      mealConsent,
      contains(
        'BIL adds food to your diary only after you confirm the suggestions.',
      ),
    );
    expect(mealConsent, contains('Allow photo uploads'));
    expect(mealServer, contains('meal_vision_ai_consent_required'));
    expect(
      mealServer.indexOf('meal_vision_ai_consent_required'),
      lessThan(mealServer.indexOf('bil_reserve_ai_vision')),
    );
    expect(coachServer, contains('bil_has_remote_ai_consent'));
    expect(migration, contains("r.policy_version = '3'"));
    expect(
      mealConsentMigration,
      contains("'remote_ai','cloud_sync','meal_vision_ai'"),
    );
    expect(mealConsentMigration, contains('to authenticated;'));
  });

  test('public site has no beacons and iOS explains its ad tracking request', () {
    final siteApp = File('public_site/app.js').readAsStringSync();
    final siteIndex = File('public_site/index.html').readAsStringSync();
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
    final releaseConfig = File(
      'ios/Flutter/Release.xcconfig',
    ).readAsStringSync();

    final storageKeys = RegExp(
      r"localStorage\.(?:getItem|setItem)\('([^']+)'",
    ).allMatches(siteApp).map((match) => match.group(1)!).toSet();
    expect(storageKeys, {'bil-site-language'});
    expect(siteApp, isNot(contains('document.cookie')));
    expect(siteIndex, isNot(contains('cloudflareinsights')));
    expect(siteIndex, isNot(contains('beacon.min.js')));

    expect(
      infoPlist,
      matches(
        RegExp(
          r'<key>NSUserTrackingUsageDescription</key>\s*'
          r'<string>Allow our advertising partner to use a device identifier to '
          r'measure ads across apps and websites\. '
          r'BIL does not share health data for advertising\.</string>',
        ),
      ),
    );
    expect(releaseConfig, contains('ca-app-pub-0000000000000000'));
  });

  test(
    'iOS purpose strings match opt-in weight and water writes and photo use',
    () {
      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      const waterAndWeightPurpose =
          'BIL saves weight or water records to Apple Health only after you separately allow writing for that type.';
      expect(
        RegExp(
          r'<key>NSHealthUpdateUsageDescription</key>\s*<string>([^<]+)</string>',
        ).firstMatch(infoPlist)?.group(1),
        waterAndWeightPurpose,
      );
      final english = File(
        'ios/Runner/en.lproj/InfoPlist.strings',
      ).readAsStringSync();
      expect(
        english,
        contains(
          '"NSHealthUpdateUsageDescription" = "$waterAndWeightPurpose";',
        ),
      );
      expect(infoPlist, contains('community post, or food submission'));
      expect(infoPlist, isNot(contains('writes selected health records')));

      final localizedFiles = Directory('ios/Runner')
          .listSync()
          .whereType<Directory>()
          .where((directory) => directory.path.endsWith('.lproj'))
          .map((directory) => File('${directory.path}/InfoPlist.strings'))
          .where((file) => file.existsSync())
          .toList(growable: false);
      expect(localizedFiles, hasLength(25));
      for (final file in localizedFiles) {
        final strings = file.readAsStringSync();
        expect(
          RegExp(
            r'^"NSHealthUpdateUsageDescription"\s*=',
            multiLine: true,
          ).allMatches(strings),
          hasLength(1),
          reason: file.path,
        );
        expect(
          RegExp(
            r'^"NSPhotoLibraryUsageDescription"\s*=',
            multiLine: true,
          ).allMatches(strings),
          hasLength(1),
          reason: file.path,
        );
      }
    },
  );
}
