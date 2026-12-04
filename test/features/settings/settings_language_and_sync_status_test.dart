import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_cloud_sync.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_tokens.dart';
import 'package:body_intelligence_log/features/cloud_platform/providers/cloud_manual_sync_status_provider.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_restore_v2_engine.dart';
import 'package:body_intelligence_log/features/connected_health/connected_health_copy.dart';
import 'package:body_intelligence_log/features/settings/cloud_sync_status_presentation.dart';
import 'package:body_intelligence_log/features/settings/reference_settings_copy.dart';
import 'package:body_intelligence_log/features/visual_2026/bil_calm_visual_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _settingsSources = <String>{
  'More',
  'BIL member',
  'View profile',
  'Current',
  'Remaining',
  'Already at goal',
  'Goal',
  'kg',
  'Checking subscription',
  'Retry subscription check',
  'BIL Premium',
  'Premium',
  'Account & profile',
  'My Profile',
  'Profile',
  'App Appearance',
  'Language',
  'Location & local time',
  'Diary & goals',
  'Diary Settings',
  'Goals',
  'Progress',
  'Weekly Report',
  'Challenges',
  'Nutrition',
  'My Meals, Recipes & Foods',
  'Health preferences',
  'AI Coach',
  'AI Coach settings',
  'Intermittent Fasting',
  'Sleep',
  'Recipe Discovery',
  'Workout Routines',
  'Apps & Devices',
  'Steps',
  'Community',
  'Friends',
  'Messages',
  'Privacy & notifications',
  'Sharing & Privacy',
  'Settings',
  'Exercise calories',
  'My Exercises',
  'Weekly Nutrition Settings',
  'Push Notifications',
  'Logout',
  'Explore Premium',
  'Go Premium',
  'Premium adds advanced insights and customization. Your results still depend on your own data and actions.',
  'Reminders',
  'Review initial setup',
  'Advertising privacy',
  'Help',
  'Sync now',
  'Delete account',
};

const _privacySources = <String>{
  ...CloudSyncConsentCopy.sources,
  'Diary sharing',
  'Private',
  'Profile visibility',
  'Allow people to find me',
  'Show my activity to friends',
  'Terms of service',
  'Privacy policy',
  'Trust & support',
  'Manage personalization preferences',
  'Email settings',
  'Facebook settings',
  'Google settings',
  'Change password',
  'Contact support',
  'Export my data',
  'Encrypted cloud sync',
  'Sync profile, weight and water across your devices. Nutrition stays local until supported.',
  'Sign in to manage cloud sync.',
  'Premium is required to turn on cloud sync.',
  'Cloud sync is temporarily unavailable.',
  'Checking cloud sync…',
  'Turn on encrypted cloud sync?',
  'BIL encrypts profile, weight and water before cloud storage. You can turn sync off at any time.',
  'Cancel',
  'Turn on',
  'Cloud sync preference updated.',
  'Could not update cloud sync. Try again.',
  'Sync now',
  'Run a one-time encrypted sync now.',
  'Encrypted cloud sync completed.',
  'Cloud sync could not run. Check Premium, consent, and internet.',
  'Cloud sync could not run. Check consent and internet.',
  'Could not sign out. Check your connection and retry.',
  'Sign in to manage community privacy.',
};

const _syncStatusSources = <String>{
  'Last sync',
  'Review backup conflicts.',
  'Waiting for first sync',
  'Synchronizing',
  'Unavailable',
};

void main() {
  test('Material and Cupertino switches use the BIL blue indicator', () {
    const selected = {WidgetState.selected};
    for (final base in [BilFlagshipTheme.light(), BilFlagshipTheme.dark()]) {
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        final theme = BilCalmVisualScope.resolve(
          base.copyWith(platform: platform),
          isArabic: false,
        );
        final adaptiveTheme = theme.getAdaptation<SwitchThemeData>()!.adapt(
          theme,
          theme.switchTheme,
        );
        expect(
          theme.switchTheme.trackColor!.resolve(selected),
          BilFlagshipTokens.blue500,
        );
        expect(
          adaptiveTheme.trackColor!.resolve(selected),
          BilFlagshipTokens.blue500,
        );
        expect(
          adaptiveTheme.trackColor!.resolve({}),
          isNot(BilFlagshipTokens.blue500),
        );
      }
    }
  });

  test(
    'unexpected sync failure guidance is localized in every shipped locale',
    () {
      const source = 'Cloud sync could not run. Check consent and internet.';
      for (final locale in AppLocalizations.supportedLocales) {
        final tag = BilLocalePolicy.canonicalTag(locale);
        expect(RuntimeCopy.resolve(source, tag), isNotNull, reason: tag);
      }
    },
  );

  test('short cloud sync copy is translated in every shipped locale', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      expect(
        connectedHealthTextForLanguage(tag, 'Last sync', 'آخر مزامنة'),
        isNotEmpty,
        reason: '$tag has a Last sync label',
      );
      expect(
        connectedHealthTextForLanguage(
          tag,
          'Review backup conflicts.',
          'راجع تعارضات النسخة الاحتياطية.',
        ),
        isNotEmpty,
        reason: '$tag has concise conflict guidance',
      );
    }
  });

  test('settings and privacy copy is complete for all 25 locales', () {
    expect(AppLocalizations.supportedLocales, hasLength(25));
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = BilLocalePolicy.canonicalTag(locale);
      for (final source in _settingsSources) {
        expect(
          ReferenceSettingsCopy.resolve(source, tag),
          isNotNull,
          reason: '$tag must localize Settings "$source"',
        );
      }
      if (!const {'ar', 'en', 'fr', 'es', 'tr'}.contains(locale.languageCode)) {
        for (final source in {..._privacySources, ..._syncStatusSources}) {
          expect(
            RuntimeCopy.resolve(source, tag),
            isNotNull,
            reason: '$tag must localize privacy/sync "$source"',
          );
        }
        for (final source in const {
          'Premium is required to turn on cloud sync.',
          'Cloud sync could not run. Check Premium, consent, and internet.',
        }) {
          expect(
            RuntimeCopy.resolve(source, tag),
            contains('Premium'),
            reason: '$tag must preserve the Premium product name',
          );
        }
      }
    }
  });

  for (final locale in AppLocalizations.supportedLocales) {
    final tag = BilLocalePolicy.canonicalTag(locale);
    testWidgets('$tag sync states fit at 160% and keep timestamp LTR', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final status in <CloudManualSyncStatus>[
        const CloudManualSyncStatus(phase: CloudManualSyncPhase.never),
        const CloudManualSyncStatus(phase: CloudManualSyncPhase.syncing),
        const CloudManualSyncStatus(phase: CloudManualSyncPhase.unavailable),
        const CloudManualSyncStatus(
          phase: CloudManualSyncPhase.unavailable,
          reason: 'consentMissing',
        ),
        CloudManualSyncStatus(
          phase: CloudManualSyncPhase.idle,
          lastSuccessfulSyncAt: DateTime.utc(2026, 8, 21, 9, 30),
        ),
        const CloudManualSyncStatus(
          phase: CloudManualSyncPhase.idle,
          reason: 'conflict_review_required',
        ),
      ]) {
        await tester.pumpWidget(_statusApp(locale, status));
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '$tag / ${status.phase}',
        );
        if (status.reason == 'consentMissing') {
          // A declined, optional backup is not a transport failure or pending data.
          for (final source in [
            CloudSyncConsentCopy.localAction,
            CloudSyncConsentCopy.choiceControl,
          ]) {
            final expected = RuntimeCopy.resolve(source, tag);
            expect(expected, isNotNull, reason: '$tag / $source');
            expect(find.text(expected!), findsOneWidget);
          }
          expect(
            find.byKey(const Key('cloud-sync-consent-guidance')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cloud-sync-phase-unavailable')),
            findsNothing,
          );
          expect(
            find.text('Some data is still pending. Retry synchronization.'),
            findsNothing,
          );
          expect(
            find.byKey(const Key('cloud-last-successful-sync-value')),
            findsNothing,
          );
        }
        if (status.lastSuccessfulSyncAt != null) {
          final timestamp = find.byKey(
            const Key('cloud-last-successful-sync-value'),
          );
          expect(timestamp, findsOneWidget);
          expect(
            Directionality.of(tester.element(timestamp)),
            TextDirection.ltr,
          );
        }
      }
    });
  }

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      '${locale.languageCode} More sync shows one truthful inline outcome',
      (tester) async {
        final isAr = locale.languageCode == 'ar';
        final genuine = DateTime(2026, 8, 21, 23, 30).toUtc();
        final cases = <(CloudManualSyncStatus, bool, String)>[
          (
            CloudManualSyncStatus(
              phase: CloudManualSyncPhase.syncing,
              lastSuccessfulSyncAt: genuine,
            ),
            true,
            isAr ? 'تتم المزامنة…' : 'Syncing…',
          ),
          (
            CloudManualSyncStatus(
              phase: CloudManualSyncPhase.idle,
              lastSuccessfulSyncAt: genuine,
            ),
            true,
            isAr ? 'تمت المزامنة' : 'Synced',
          ),
          (
            CloudManualSyncStatus(
              phase: CloudManualSyncPhase.unavailable,
              lastSuccessfulSyncAt: genuine,
              reason: 'offline',
            ),
            true,
            isAr ? 'غير متصل' : 'Offline',
          ),
          (
            CloudManualSyncStatus(
              phase: CloudManualSyncPhase.unavailable,
              lastSuccessfulSyncAt: genuine,
            ),
            true,
            isAr ? 'غير متاح' : 'Unavailable',
          ),
          (
            CloudManualSyncStatus(
              phase: CloudManualSyncPhase.idle,
              lastSuccessfulSyncAt: genuine,
              reason: 'pending_local_changes',
            ),
            false,
            isAr ? 'مزامنة جزئية · أعد المحاولة' : 'Partial sync · Retry',
          ),
          (
            const CloudManualSyncStatus(
              phase: CloudManualSyncPhase.unavailable,
              reason: 'consentMissing',
            ),
            false,
            isAr ? 'فعّل المزامنة السحابية' : 'Enable cloud sync',
          ),
        ];
        for (final (status, completed, label) in cases) {
          await tester.pumpWidget(
            _statusApp(
              locale,
              status,
              inline: true,
              recentlyCompleted: completed,
            ),
          );
          await tester.pump();
          final finder = find.byKey(const Key('more-inline-cloud-sync-status'));
          expect(finder, findsOneWidget, reason: label);
          expect(tester.widget<Text>(finder).data, label);
          expect(
            find.byKey(const Key('cloud-last-successful-sync-value')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(
          _statusApp(
            locale,
            CloudManualSyncStatus(
              phase: CloudManualSyncPhase.idle,
              lastSuccessfulSyncAt: genuine,
            ),
            inline: true,
          ),
        );
        await tester.pump();
        final timestamp = find.byKey(
          const Key('cloud-last-successful-sync-value'),
        );
        expect(timestamp, findsOneWidget);
        final timestampContext = tester.element(timestamp);
        final time = const TimeOfDay(
          hour: 23,
          minute: 30,
        ).format(timestampContext);
        expect(
          tester.widget<Text>(timestamp).data,
          '${isAr ? 'آخر مزامنة' : 'Last synced'}: $time',
        );
        expect(
          find.byKey(const Key('more-inline-cloud-sync-status')),
          findsNothing,
        );

        final previous = tester.widget<Text>(timestamp).data;
        await tester.pumpWidget(
          _statusApp(
            locale,
            CloudManualSyncStatus(
              phase: CloudManualSyncPhase.idle,
              lastSuccessfulSyncAt: genuine,
              reason: CloudRestoreV2Report.closedDayServerUnsupported,
            ),
            inline: true,
          ),
        );
        await tester.pump();
        expect(tester.widget<Text>(timestamp).data, previous);
        expect(
          find.text(
            isAr
                ? 'تبقى تغييرات إغلاق أيام اليومية وإعادة فتحها على هذا الجهاز.'
                : 'Day closures and reopenings stay on this device.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(isAr ? 'أعد المحاولة' : 'Retry'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _statusApp(
            locale,
            const CloudManualSyncStatus(phase: CloudManualSyncPhase.never),
            inline: true,
          ),
        );
        await tester.pump();
        expect(timestamp, findsNothing);
        expect(
          find.byKey(const Key('more-inline-cloud-sync-status')),
          findsNothing,
        );
      },
    );
  }
}

Widget _statusApp(
  Locale locale,
  CloudManualSyncStatus status, {
  bool inline = false,
  bool recentlyCompleted = false,
}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(inline ? 2 : 1.6)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: Scaffold(
      body: SizedBox(
        width: 320,
        child: inline
            ? Builder(
                builder: (context) => cloudManualSyncInlineStatus(
                  context,
                  status,
                  recentlyCompleted: recentlyCompleted,
                ),
              )
            : CloudSyncStatusLine(status: status),
      ),
    ),
  );
}
