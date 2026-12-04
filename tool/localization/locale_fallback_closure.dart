import 'package:body_intelligence_log/app/localization/runtime_copy_coach_recovery.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_current_release.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_next_batch_closure.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_integration_gap.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_closure_access.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_closure_coach.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_closure_food.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_closure_review.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_next_workspace.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_coach_controls.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_creation.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_ai_reward.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_coach_food_cards.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_circles.dart';
import 'package:body_intelligence_log/features/community/presentation/community_chat_guard_copy.dart';
import 'package:body_intelligence_log/features/community/presentation/community_food_correction_copy.dart';
import 'package:body_intelligence_log/features/community/presentation/community_operational_copy.dart';
import 'dart:convert';
import 'dart:io';
import 'smart_plan_copy_sources.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_smart_plan_visual.dart';

import 'package:body_intelligence_log/app/localization/runtime_copy_release_closure.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_smart_plan_recovery.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_profile.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_release_polish.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_release_actions.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_food_actions.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_food_log.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_health_access_status.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_daily_log_actions.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_fitness_watch.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_connected_health.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_platform_conversation.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_moderation.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_ai_safety_reports.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_expansion.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_social.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_reference.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_reference_delta.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_coach_quick_prompts.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_apple_ai_privacy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_admin_notifications.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_sleep_schedule.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_coach_review.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_health_device_status.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_health_devices_review.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_review.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_quality_feedback.dart';
import 'package:body_intelligence_log/features/community/presentation/community_form_copy.dart';
import 'package:body_intelligence_log/features/community/presentation/community_safety_locale_copy.dart';

const extendedLocaleTags = <String>{
  'de',
  'it',
  'pt-BR',
  'pt-PT',
  'ur',
  'fa',
  'hi',
  'id',
  'ms',
  'ja',
  'ko',
  'zh-Hans',
  'zh-Hant',
  'ru',
  'bn',
  'vi',
  'th',
  'pl',
  'nl',
  'uk',
};

const _androidQualifiers = <String, String>{
  'de': 'values-de',
  'it': 'values-it',
  'pt-BR': 'values-pt-rBR',
  'pt-PT': 'values-pt-rPT',
  'ur': 'values-ur',
  'fa': 'values-fa',
  'hi': 'values-hi',
  'id': 'values-in',
  'ms': 'values-ms',
  'ja': 'values-ja',
  'ko': 'values-ko',
  'zh-Hans': 'values-b+zh+Hans',
  'zh-Hant': 'values-b+zh+Hant',
  'ru': 'values-ru',
  'bn': 'values-bn',
  'vi': 'values-vi',
  'th': 'values-th',
  'pl': 'values-pl',
  'nl': 'values-nl',
  'uk': 'values-uk',
};

final class LocaleFallbackClosureResult {
  const LocaleFallbackClosureResult({
    required this.requiredSourceCount,
    required this.catalogSourceCount,
    required this.missingSources,
    required this.directFallbackFiles,
    required this.androidFailures,
  });

  final int requiredSourceCount;
  final int catalogSourceCount;
  final List<String> missingSources;
  final List<String> directFallbackFiles;
  final List<String> androidFailures;

  bool get passed =>
      missingSources.isEmpty &&
      directFallbackFiles.isEmpty &&
      androidFailures.isEmpty;

  Map<String, Object> toJson() => {
    'required_sources': requiredSourceCount,
    'catalog_sources': catalogSourceCount,
    'missing_sources': missingSources,
    'direct_english_fallback_files': directFallbackFiles,
    'android_failures': androidFailures,
    'passed': passed,
  };
}

Future<LocaleFallbackClosureResult> auditLocaleFallbackClosure() async {
  final catalogSource = (await Future.wait([
    File('lib/app/localization/runtime_copy_extended.dart').readAsString(),
    File('lib/app/localization/runtime_copy_profile.dart').readAsString(),
    File('lib/app/localization/runtime_copy_profile_photo.dart').readAsString(),
    File('lib/app/localization/runtime_copy_legal_status.dart').readAsString(),
    File('lib/app/localization/runtime_copy_check_in.dart').readAsString(),
    File('lib/app/localization/runtime_copy_ai_access.dart').readAsString(),
    File(
      'lib/app/localization/runtime_copy_accessibility_wellness.dart',
    ).readAsString(),
    File('lib/features/auth/auth_five_locale_copy.dart').readAsString(),
  ])).join('\n');
  const supportedLocales = {
    'en',
    'ar',
    'fr',
    'es',
    'tr',
    ...extendedLocaleTags,
  };
  Iterable<String> completeReviewedSources(
    Iterable<String> sources,
    String? Function(String, String) lookup,
  ) => sources.where(
    (source) => supportedLocales.every((tag) {
      final localized = lookup(source, tag)?.trim();
      return localized != null &&
          localized.isNotEmpty &&
          (tag == 'en' ? localized == source : localized != source);
    }),
  );
  final catalogKeys = <String>{
    ...completeReviewedSources(
      CommunityFoodCorrectionCopy.sources,
      CommunityFoodCorrectionCopy.resolve,
    ),
    ...completeReviewedSources(
      CommunityOperationalCopy.sources,
      CommunityOperationalCopy.resolve,
    ),
    ...CoachRecoveryRuntimeCopy.sources,
    ...CurrentReleaseRuntimeCopy.sources,
    ...NextBatchClosureRuntimeCopy.sources,
    ...SmartPlanVisualRuntimeCopy.sources,
    ...ClosureAccessRuntimeCopy.sources,
    ...ClosureCoachRuntimeCopy.sources,
    ...ClosureFoodRuntimeCopy.sources,
    ...ClosureReviewRuntimeCopy.sources,
    ...RegExp(r'^    ("(?:\\.|[^"])*"): \{$', multiLine: true)
        .allMatches(catalogSource)
        .map(
          (match) =>
              jsonDecode(match.group(1)!.replaceAll(r'\$', r'$')) as String,
        ),
    ...RegExp(r"^    '((?:\\.|[^'])*)': \{$", multiLine: true)
        .allMatches(catalogSource)
        .map((match) => _unescapeDartSingle(match.group(1)!)),
    ...ProfileRuntimeCopy.values.keys,
    ...ReleaseClosureRuntimeCopy.sources,
    ...SmartPlanRecoveryRuntimeCopy.sources,
    ...ReleasePolishRuntimeCopy.sources,
    ...completeReviewedSources(
      ReleaseActionRuntimeCopy.sources,
      ReleaseActionRuntimeCopy.resolve,
    ),
    ...completeReviewedSources(
      FoodActionRuntimeCopy.sources,
      FoodActionRuntimeCopy.resolve,
    ),
    ...completeReviewedSources(
      FoodCameraPermissionRuntimeCopy.sources,
      FoodCameraPermissionRuntimeCopy.resolve,
    ),
    ...completeReviewedSources(
      FoodLogRuntimeCopy.sources,
      FoodLogRuntimeCopy.resolve,
    ),
    ...completeReviewedSources(
      HealthAccessStatusCopy.sources,
      HealthAccessStatusCopy.resolve,
    ),
    ...DailyLogActionRuntimeCopy.sources,
    ...FitnessWatchRuntimeCopy.sources,
    ...ConnectedHealthRuntimeCopy.sources,
    ...PlatformConversationRuntimeCopy.sources,
    ...CommunityModerationRuntimeCopy.sources,
    ...CommunityModerationRuntimeCopy.supplementalSources,
    ...CommunityModerationRuntimeCopy.reportingSources,
    ...AiSafetyReportRuntimeCopy.sources,
    ...CommunitySocialRuntimeCopy.sources,
    ...CommunityReferenceRuntimeCopy.sources,
    ...ReferenceDeltaRuntimeCopy.sources,
    ...CoachQuickPromptRuntimeCopy.sources,
    ...NextWorkspaceRuntimeCopy.sources,
    ...CoachControlsRuntimeCopy.sources,
    ...CommunityCreationRuntimeCopy.sources,
    ...CommunityAiRewardRuntimeCopy.sources,
    ...IntegrationRuntimeCopy.sources,
    ...CoachFoodCardRuntimeCopy.sources,
    ...CommunityCirclesRuntimeCopy.sources,
    ...CommunityChatGuardCopy.sources,
    ...CommunityExpansionRuntimeCopy.sources,
    ...AppleAiPrivacyRuntimeCopy.values.keys,
    ...AdminNotificationRuntimeCopy.values.keys,
    ...SleepScheduleRuntimeCopy.sources,
    ...CoachReviewRuntimeCopy.keys,
    ...CoachReviewRuntimeCopy.answerActionKeys,
    CoachReviewRuntimeCopy.deleteSelection,
    CoachReviewRuntimeCopy.cameraRationale,
    CoachReviewRuntimeCopy.settingsRecovery,
    ...HealthDeviceStatusCopy.sources,
    ...HealthDevicesReviewCopy.sources,
    ...CommunityReviewCopy.keys,
    ...CommunityReviewCopy.statusKeys,
    ...QualityFeedbackRuntimeCopy.sources,
    ...CommunityFormCopy.catalogSources,
    ...communitySafetyEnglishKeys,
    ...communityPolicyEnglishKeys,
  };
  final required = await _requiredRuntimeSources();
  final missing =
      required.where((value) => !catalogKeys.contains(value)).toList()..sort();

  final directFallbackFiles = <String>[];
  for (final path in const [
    'lib/features/analytics/analytics_locale_copy.dart',
    'lib/features/commerce/presentation/commerce_paywall.dart',
    'lib/features/wellness/presentation/professional_content_library_page.dart',
    'lib/features/intelligence_center/presentation/ai_coach_settings_page.dart',
  ]) {
    final source = await File(path).readAsString();
    if (RegExp(r'_\s*=>\s*(?:english|en)\s*,').hasMatch(source)) {
      directFallbackFiles.add(path);
    }
  }
  final barcode = await File(
    'lib/features/nutrition/presentation/barcode_runtime_copy.dart',
  ).readAsString();
  if (!barcode.contains('RuntimeCopy.resolve(source, localeTag)')) {
    directFallbackFiles.add(
      'lib/features/nutrition/presentation/barcode_runtime_copy.dart',
    );
  }
  final dashboardIntelligence = await File(
    'lib/features/dashboard/presentation/dashboard_intelligence_localizer.dart',
  ).readAsString();
  if (!dashboardIntelligence.contains(
    'RuntimeCopy.resolve(english, localeTag)',
  )) {
    directFallbackFiles.add(
      'lib/features/dashboard/presentation/dashboard_intelligence_localizer.dart',
    );
  }
  final dailyInput = await File(
    'lib/features/daily_log/presentation/daily_log_input_copy.dart',
  ).readAsString();
  if (!dailyInput.contains("RuntimeCopy.resolve('{count} selected', tag)")) {
    directFallbackFiles.add(
      'lib/features/daily_log/presentation/daily_log_input_copy.dart',
    );
  }

  final androidFailures = await _auditAndroidResources();
  return LocaleFallbackClosureResult(
    requiredSourceCount: required.length,
    catalogSourceCount: catalogKeys.length,
    missingSources: missing,
    directFallbackFiles: directFallbackFiles,
    androidFailures: androidFailures,
  );
}

Future<Set<String>> _requiredRuntimeSources() async {
  final values = <String>{
    'Recorded today: {value}',
    'Duration: {value}',
    'of {value} hours',
    '{count} recorded nights · {average} h average',
    '{minutes} min • {count} ingredients',
    '{minutes} minutes • guidance quantities',
    '{count} selected',
  };

  void addMatches(String source, RegExp pattern, {int group = 1}) {
    values.addAll(
      pattern
          .allMatches(source)
          .map((match) => _unescapeDartSingle(match.group(group)!)),
    );
  }

  final contextualCopy = RegExp(
    r"(?:analyticsText|wellnessCopy|connectedHealthText|communityText|nutritionText|intelligenceText|profileLocaleText|onboardingText|_bodyCanvasText|_trustText|_referenceText|_learnText)\(\s*(?:context|sheetContext)\s*,\s*'((?:\\.|[^'])*)'",
    multiLine: true,
  );
  final directCopy = RegExp(
    r"(?:authFiveLocaleText|dashboardFiveLocaleText|_inputText)\(\s*'((?:\\.|[^'])*)'",
    multiLine: true,
  );

  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList(growable: false);
  const readBatchSize = 16;
  for (var start = 0; start < files.length; start += readBatchSize) {
    // Bound open handles while overlapping reads from the checkout.
    final sources = await Future.wait(
      files
          .skip(start)
          .take(readBatchSize)
          .map((file) async => (file.path, await file.readAsString())),
    );
    for (final (path, source) in sources) {
      if (path
          .replaceAll('\\', '/')
          .startsWith('lib/features/intelligence_center/presentation/')) {
        values.addAll(coachLiteralRuntimeSources(source));
      }
      values.addAll(
        _literalRuntimeSources(
          source,
          r'(?:strings\.text|RuntimeCopy\.resolve)',
        ),
      );
      addMatches(source, contextualCopy);
      addMatches(source, directCopy);
    }
  }

  final foodCamera = await File(
    'lib/features/daily_log/presentation/food_camera_permission.dart',
  ).readAsString();
  values.addAll(_literalRuntimeSources(foodCamera, r'\bcopy'));

  // Safety-report confirmation is emitted through the page-local `tr`
  // helper rather than a widget copy helper. Keep it in the release closure
  // explicitly so adding the reporting flow cannot silently expose English.
  values.add('Thanks — this answer was reported for safety review.');

  Future<String> read(String path) => File(path).readAsString();
  for (final entry in const [
    ('lib/features/analytics/analytics_locale_copy.dart', 'const _copy'),
    (
      'lib/features/wellness/presentation/wellness_copy_catalog_a.dart',
      'const _wellnessSecondaryA',
    ),
    (
      'lib/features/wellness/presentation/wellness_copy_catalog_b.dart',
      'const _wellnessSecondaryB',
    ),
  ]) {
    final source = await read(entry.$1);
    final start = source.indexOf(entry.$2);
    addMatches(
      source.substring(start),
      RegExp(r"^  '((?:\\.|[^'])*)':", multiLine: true),
    );
  }
  addMatches(
    await read('lib/features/commerce/presentation/commerce_paywall.dart'),
    RegExp(
      r"_commerceLabel\(.*?\ben:\s*'((?:\\.|[^'])*)'",
      multiLine: true,
      dotAll: true,
    ),
  );
  addMatches(
    await read(
      'lib/features/wellness/presentation/professional_content_library_page.dart',
    ),
    RegExp(
      r"_localized\(\s*context,\s*'(?:\\.|[^'])*',\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ),
  );
  addMatches(
    await read(
      'lib/features/intelligence_center/presentation/ai_coach_settings_page.dart',
    ),
    RegExp(r"\bt\(\s*'((?:\\.|[^'])*)'\s*,", multiLine: true),
  );
  final barcode = await read(
    'lib/features/nutrition/presentation/barcode_runtime_copy.dart',
  );
  final barcodeStart = barcode.indexOf("    'en': BarcodeRuntimeCopy(");
  final barcodeEnd = barcode.indexOf('\n    ),', barcodeStart);
  addMatches(
    barcode.substring(barcodeStart, barcodeEnd),
    RegExp(r":\s*'((?:\\.|[^'])*)'", multiLine: true),
  );
  values.addAll(await _dashboardIntelligenceEnglishValues());
  values.addAll(await smartPlanCopySources());
  final premiumGate = await read(
    'lib/features/commerce/presentation/premium_route_glass_gate.dart',
  );
  addMatches(
    premiumGate,
    RegExp(r"\bt\(\s*'((?:\\.|[^'])*)'", multiLine: true),
  );
  return values;
}

/// Static English arguments of the Coach page's `tr` helper, including new
/// parts, either quote style, raw strings and adjacent string literals.
/// Interpolated arguments are runtime values, not literal catalogue keys.
Set<String> coachLiteralRuntimeSources(String source) =>
    _literalRuntimeSources(source, r'\btr');

Set<String> _literalRuntimeSources(String source, String callName) {
  final calls = RegExp(
    callName +
        r'''\(\s*((?:(?:r?'(?:\\.|[^'\\])*'|r?"(?:\\.|[^"\\])*")\s*)+)[,)]''',
    multiLine: true,
  );
  final strings = RegExp(r'''(r?)('(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")''');
  final result = <String>{};
  for (final call in calls.allMatches(source)) {
    final pieces = <String>[];
    var hasInterpolation = false;
    for (final token in strings.allMatches(call.group(1)!)) {
      final quoted = token.group(2)!;
      final value = quoted.substring(1, quoted.length - 1);
      final raw = token.group(1) == 'r';
      if (!raw) {
        for (var i = 0; i < value.length; i++) {
          if (value[i] == '\\') {
            i++;
          } else if (value[i] == r'$' &&
              i + 1 < value.length &&
              RegExp(r'[A-Za-z_{]').hasMatch(value[i + 1])) {
            hasInterpolation = true;
          }
        }
      }
      pieces.add(
        raw
            ? value
            : _unescapeDartSingle(value)
                  .replaceAll(r'\"', '"')
                  .replaceAll(r'\$', r'$')
                  .replaceAll(r'\t', '\t'),
      );
    }
    if (!hasInterpolation) {
      result.add(pieces.join());
    }
  }
  return result;
}

Future<Set<String>> _dashboardIntelligenceEnglishValues() async {
  final values = <String>{
    'Gender is not recorded',
    'Gender value is unsupported',
    'Age is not recorded',
    'Age value is invalid',
    'Height is not recorded',
    'Height value is invalid',
    'Current weight is not recorded',
    'Current weight is invalid',
    'Neck circumference is not recorded',
    'Neck circumference is invalid',
    'Waist circumference is not recorded',
    'Waist circumference is invalid',
    'Body fat estimate is invalid',
    'Protein below target',
    'Hydration opportunity',
    'Possible plateau',
    'Possible short-term water retention',
    'Build your baseline',
    'Add about {count} g protein',
    'Drink {count} ml gradually',
  };
  for (final path in const [
    'lib/engine/one_best_action_engine.dart',
    'lib/engine/what_changed_engine.dart',
  ]) {
    final source = await File(path).readAsString();
    values.addAll(
      RegExp(r"(?:title|reason|summary):\s*'((?:\\.|[^'])*)'", multiLine: true)
          .allMatches(source)
          .map((match) => _unescapeDartSingle(match.group(1)!))
          .where((value) => !value.contains(r'$')),
    );
  }
  return values;
}

Future<List<String>> _auditAndroidResources() async {
  final failures = <String>[];
  final localeConfig = await File(
    'android/app/src/main/res/xml/locales_config.xml',
  ).readAsString();
  final english = await File(
    'android/app/src/main/res/values/strings.xml',
  ).readAsString();
  for (final tag in extendedLocaleTags) {
    if (!localeConfig.contains('android:name="$tag"')) {
      failures.add('$tag:locale_config');
    }
    final path =
        'android/app/src/main/res/${_androidQualifiers[tag]}/strings.xml';
    final file = File(path);
    if (!file.existsSync()) {
      failures.add('$tag:missing_resource');
      continue;
    }
    final source = await file.readAsString();
    for (final key in const [
      'app_name',
      'health_permissions_rationale_title',
      'health_permissions_rationale_body',
      'health_permissions_privacy_policy_action',
    ]) {
      final localizedValue = _androidStringValue(source, key);
      final issue = androidResourceValueIssue(
        key,
        localizedValue,
        _androidStringValue(english, key),
      );
      if (issue != null) {
        failures.add(issue == 'missing' ? '$tag:$key' : '$tag:$key:$issue');
      }
    }
    if (source == english) failures.add('$tag:english_resource');
    if (source.contains('ZXQP') || source.contains('\uFFFD')) {
      failures.add('$tag:invalid_unicode_or_token');
    }
  }
  return failures;
}

/// Only the canonical product brand may intentionally remain English.
/// All other resource keys retain the existing translation requirement.
String? androidResourceValueIssue(
  String key,
  String? localizedValue,
  String? englishValue,
) {
  if (localizedValue == null || localizedValue.trim().isEmpty) return 'missing';
  if (key == 'app_name') {
    return localizedValue == 'Body Intelligence Log'
        ? null
        : 'canonical_brand_mismatch';
  }
  if (englishValue != null && localizedValue.trim() == englishValue.trim()) {
    return 'english_fallback';
  }
  return null;
}

String? _androidStringValue(String xml, String key) => RegExp(
  '<string\\s+name="$key"[^>]*>([\\s\\S]*?)</string>',
).firstMatch(xml)?.group(1);

String _unescapeDartSingle(String value) => value
    .replaceAll(r"\'", "'")
    .replaceAll(r'\n', '\n')
    .replaceAllMapped(
      RegExp(r'\\u([0-9a-fA-F]{4})'),
      (match) => String.fromCharCode(int.parse(match.group(1)!, radix: 16)),
    )
    .replaceAll(r'\\', r'\');
