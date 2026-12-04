import 'dart:convert';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/app/theme/bil_semantic_icons.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/presentation/cloud_restore_scope_controls.dart';
import 'package:body_intelligence_log/features/settings/reference_preferences_pages.dart';
import 'package:body_intelligence_log/features/settings/sharing_privacy_settings_page.dart';
import 'package:body_intelligence_log/shared/widgets/bil_pearl_alert_dialog.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('diary sharing values have safe persisted-state normalization', () {
    expect(normalizeDiarySharingPreference(null), 'private');
    expect(normalizeDiarySharingPreference(''), 'private');
    expect(normalizeDiarySharingPreference('unexpected'), 'private');
    for (final value in const ['private', 'friends', 'public', 'locked']) {
      expect(normalizeDiarySharingPreference(value), value);
    }
  });

  test('diary sharing summaries resolve through all runtime locales', () {
    for (final key in const [
      'Private',
      'Friends only',
      'Public',
      'Locked with a key',
    ]) {
      for (final locale in RuntimeCopy.supported) {
        final copy = RuntimeCopy.resolve(key, locale);
        expect(copy, isNotNull, reason: '$key / $locale');
        expect(copy!.trim(), isNotEmpty, reason: '$key / $locale');
      }
    }
  });

  testWidgets(
    'Sharing & Privacy reacts to every stored diary state and still navigates',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final preferences = PreferencesRepository(database);
      await preferences.set('diary.sharing', 'private');

      final router = GoRouter(
        initialLocation: '/privacy',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('More origin'))),
          ),
          GoRoute(
            path: '/privacy',
            builder: (_, _) => const SharingPrivacySettingsPage(),
          ),
          GoRoute(
            path: '/settings/diary/sharing',
            builder: (_, _) => const Scaffold(
              body: Center(
                child: Text(
                  'Diary sharing destination',
                  key: Key('diary-sharing-destination'),
                ),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: ValueListenableBuilder<Locale>(
            valueListenable: locale,
            builder: (_, activeLocale, _) => MaterialApp.router(
              locale: activeLocale,
              routerConfig: router,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder diaryTile() =>
          find.byKey(const Key('sharing-privacy-diary-sharing'));

      locale.value = const Locale('ar');
      await tester.pumpAndSettle();
      final chevron = find.descendant(
        of: diaryTile(),
        matching: find.byIcon(Icons.chevron_right_rounded),
      );
      expect(chevron, findsOneWidget);
      final chevronContext = tester.element(chevron);
      expect(Localizations.localeOf(chevronContext).languageCode, 'ar');
      expect(Directionality.of(chevronContext), TextDirection.rtl);
      expect(tester.widget<Icon>(chevron).icon!.matchTextDirection, isTrue);

      locale.value = const Locale('en');
      await tester.pumpAndSettle();

      void expectSummary(String copy) {
        expect(
          find.descendant(of: diaryTile(), matching: find.text(copy)),
          findsOneWidget,
        );
      }

      expectSummary('Private');
      for (final entry in const {
        'friends': 'Friends only',
        'public': 'Public',
        'locked': 'Locked with a key',
        'private': 'Private',
      }.entries) {
        await preferences.set('diary.sharing', entry.key);
        await tester.pumpAndSettle();
        expectSummary(entry.value);
      }

      await tester.tap(diaryTile());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('diary-sharing-destination')),
        findsOneWidget,
      );

      router.pop();
      await tester.pumpAndSettle();
      expect(diaryTile(), findsOneWidget);
      expectSummary('Private');

      final restore = find.byKey(
        const PageStorageKey('sharing-privacy-restore-options'),
      );
      final scopes = find.descendant(
        of: restore,
        matching: find.byType(CloudRestoreScopeControls),
      );
      await tester.scrollUntilVisible(
        restore,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(scopes, findsNothing);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(scopes, findsOneWidget);

      BilSemanticIconBadge badgeFor(String title) {
        final tile = tester.widget<ListTile>(
          find.widgetWithText(ListTile, title),
        );
        return tile.leading! as BilSemanticIconBadge;
      }

      await tester.scrollUntilVisible(
        find.text('Export my data'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      final transfer = badgeFor('Import and export progress history');
      expect(badgeFor('Export my data').kind, BilSemanticIconKind.export);
      expect(transfer.iconOverride, Icons.swap_vert_rounded);
      expect(transfer.appleIconOverride, isNotNull);
      expect(transfer.useNativeSymbol, isFalse);
      expect(badgeFor('Saved plan data').kind, BilSemanticIconKind.calendar);

      await tester.scrollUntilVisible(
        find.text('Trust & support'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(badgeFor('Trust & support').kind, BilSemanticIconKind.learn);
      expect(badgeFor('Contact support').kind, BilSemanticIconKind.support);

      await tester.tap(find.byKey(const Key('bil-safe-return')));
      await tester.pumpAndSettle();
      expect(find.text('More origin'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
    },
  );

  for (final language in ['en', 'ar']) {
    testWidgets('Diary sharing confirms wider audiences in $language', (
      tester,
    ) async {
      const owner = 'diary-owner';
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: owner,
      );
      final preferences = PreferencesRepository(database);
      final publications = <String>[];
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://diary-sharing.invalid',
          'synthetic-public-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((request) async {
            expect(
              request.url.path,
              '/rest/v1/rpc/bil_set_diary_share_settings',
            );
            expect(request.headers['authorization'], 'Bearer token-$owner');
            final body = jsonDecode(request.body) as Map;
            expect(body['p_access_key_sha256'], isNull);
            publications.add(body['p_visibility'] as String);
            return http.Response('', 204, request: request);
          }),
        ),
      ))!;
      addTearDown(() async {
        await client.dispose();
        await database.close();
      });

      Future<void> signIn(String user) async {
        await client.auth.setInitialSession(
          jsonEncode({
            'access_token': 'token-$user',
            'refresh_token': 'refresh-$user',
            'token_type': 'bearer',
            'user': {
              'id': user,
              'aud': 'authenticated',
              'app_metadata': {'provider': 'email'},
              'user_metadata': {},
              'created_at': '2026-01-01T00:00:00Z',
            },
          }),
        );
      }

      await tester.runAsync(() async {
        await signIn(owner);
        await preferences.set('diary.sharing', 'private');
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            diarySharingClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            locale: Locale(language),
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
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const ReferenceDiarySharingPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder option(String value) => find.byKey(Key('diary-sharing-$value'));
      final dialog = find.byType(BilPearlAlertDialog);
      final confirm = find.byKey(const Key('diary-sharing-confirm'));
      const impactEnglish =
          'If you share your diary, your weight and eating habits may be visible to the people you choose.';
      final impact = language == 'ar'
          ? 'قد تكشف مشاركة اليوميات وزنك وعاداتك الغذائية للأشخاص الذين تختارهم. اختر نطاقًا مناسبًا.'
          : impactEnglish;

      Future<String?> stored() =>
          tester.runAsync<String?>(() => preferences.get('diary.sharing'));

      await tester.tap(option('public'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(language == 'ar' ? 'عام' : 'Public'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text(impact)),
        findsOneWidget,
      );
      expect(publications, isEmpty);
      expect(await stored(), 'private');
      await tester.tap(
        find.descendant(of: dialog, matching: find.byType(TextButton)),
      );
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(publications, isEmpty);
      expect(await stored(), 'private');

      await tester.tap(option('friends'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(
            language == 'ar' ? 'الأصدقاء فقط' : 'Friends only',
          ),
        ),
        findsOneWidget,
      );
      expect(publications, isEmpty);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(publications, ['friends']);
      expect(await stored(), 'friends');

      await tester.tap(option('private'));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(publications, ['friends', 'private']);
      expect(await stored(), 'private');

      await tester.tap(option('public'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => signIn('new-diary-owner'));
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(publications, ['friends', 'private']);
      expect(await stored(), 'private');
      expect(tester.takeException(), isNull);
    });
  }
}
