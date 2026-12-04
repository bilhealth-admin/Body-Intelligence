import 'dart:convert';

import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/recipe_import/domain/recipe_share_link.dart';
import 'package:body_intelligence_log/features/recipe_import/presentation/recipe_share_preview_page.dart';
import 'package:body_intelligence_log/features/recipe_import/providers/recipe_share_providers.dart';
import 'package:body_intelligence_log/features/recipe_import/providers/trusted_recipe_providers.dart';
import 'package:body_intelligence_log/features/recipe_import/repositories/trusted_recipe_repository.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_share_client.dart';
import 'package:body_intelligence_log/features/recipe_import/services/recipe_share_owner_store.dart';
import 'package:body_intelligence_log/features/recipe_import/services/trusted_recipe_parser.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const backend = 'https://tkwtnoycdelthnxwtpdo.supabase.co';
  const web = 'https://recipe-preview.example';
  final token = 'Aa${'B' * 41}';
  const id = '13bf3302-90e2-4a6a-8860-adfb494c3900';
  final sample = <String, Object?>{
    'name': 'Rice bowl',
    'servings': 4,
    'cookedWeightGrams': 800.0,
    'prepMinutes': 5,
    'cookMinutes': 20,
    'sourceUrl': 'https://name:secret@food.example/lunch?tracking=mine#private',
    'ingredients': [
      {
        'name': 'Rice',
        'quantity': 160,
        'unit': 'g',
        'sourceRecordId': 'local:private',
      },
      {
        'name': 'Beans',
        'quantity': 80,
        'unit': 'g',
        'sourceRecordId': 'usda:2411',
      },
    ],
    'steps': ['Cook the rice.'],
    'nutrition': {
      'caloriesKcal': 200,
      'proteinG': 10,
      'carbohydrateG': 30,
      'fatG': 5,
      'provenance': {
        'source': 'BIL calculated from selected food records',
        'recordId': 'sample-recipe',
        'verifiedAt': '2025-01-01T00:00:00Z',
      },
    },
  };
  final draft = TrustedRecipeParser.parse(jsonEncode(sample));

  RecipeShareConfiguration? configuration({
    bool enabled = true,
    bool isolated = true,
    String installed = backend,
    String expected = backend,
    String preview = web,
  }) => RecipeShareConfiguration.isolated(
    enabled: enabled,
    isIsolatedProfile: isolated,
    installedBackend: installed,
    expectedBackend: expected,
    previewOrigin: preview,
  );

  test(
    'requires opt-in and exact isolated origins; accepts only case-sensitive capability',
    () {
      expect(configuration(enabled: false), isNull);
      expect(configuration(isolated: false), isNull);
      expect(configuration(installed: web), isNull);
      for (final host in [
        AppEnvironment.productionSupabaseHost,
        '${AppEnvironment.productionSupabaseHost}.',
      ]) {
        expect(
          configuration(installed: 'https://$host', expected: 'https://$host'),
          isNull,
        );
      }
      expect(configuration(preview: 'https://www.bilhealth.com.'), isNull);
      expect(
        configuration(preview: 'https://user@recipe-preview.example'),
        isNull,
      );
      final config = configuration()!;
      final uri = '$web/recipe-share/$token';
      final link = RecipeShareLink.parse(Uri.parse(uri), config)!;
      expect(link.token, token);
      expect(link.url(config).toString(), uri);
      for (final invalid in [
        '$uri?analytics=1',
        '$uri#hidden',
        'https://recipe-preview.example.evil/recipe-share/$token',
        'https://recipe-preview.example/recipe-share/$token/extra',
        'bil://recipe-share/$token',
        'bil://recipe-share:443/$token',
        'bil://recipe-share/not-a-token',
      ]) {
        expect(RecipeShareLink.parse(Uri.parse(invalid), config), isNull);
      }
      expect(RecipeShareLink.pagePath, isNot(contains(token)));
    },
  );

  test('recipe sharing stays disabled for unresolved or shared origins', () {
    for (final candidate in [
      '',
      'https://other-project.supabase.co',
      'https://api.bilhealth.com',
      '$backend/',
      '$backend:443',
    ]) {
      expect(configuration(installed: candidate, expected: candidate), isNull);
    }
    for (final candidate in [
      '',
      'https://bilhealth.com',
      'https://community.bilhealth.com',
      'https://recipes.a.bilhealth.com',
      'https://BILHEALTH.com',
      'https://recipes.bilhealth.com.',
      'https://bilhealth%2Ecom',
      'https://workers.dev',
      'https://pages.dev',
      backend,
      '$web/',
      '$web:9443',
    ]) {
      expect(configuration(preview: candidate), isNull);
    }
    final config = configuration()!;
    expect(config.endpoint.toString(), '$backend/functions/v1/recipe-share-v1');
    for (final privatePreview in [
      'https://recipe-preview.qa-account.workers.dev',
      'https://bil-recipe-preview.pages.dev',
    ]) {
      expect(
        configuration(preview: privatePreview)?.webOrigin.origin,
        privatePreview,
      );
    }
    expect(
      RecipeShareLink.fromToken(token)!.url(config).toString(),
      '$web/recipe-share/$token',
    );
  });

  test('export keeps portion weight and public source only', () {
    final fields = recipeShareSnapshot(draft);
    expect(fields['cookedWeightGrams'], 800.0);
    expect(fields['servings'], 4);
    expect(fields['sourceUrl'], 'https://food.example/lunch');
    final ingredients = fields['ingredients']! as List;
    expect(ingredients.first['sourceRecordId'], isNull);
    expect(ingredients.last['sourceRecordId'], 'usda:2411');
    expect(fields.keys, isNot(contains('ownerId')));
  });

  test(
    'reviewed cups export canonical grams without sharing local evidence',
    () {
      const cup = {
        'portionId': 'usda:172421:cup:90596',
        'catalogVersion': 'reviewed-local-revision',
        'definition': 'cup',
        'cups': 1.25,
        'gramsPerCup': 160,
      };
      final reviewedDraft = TrustedRecipeParser.parse(
        jsonEncode({
          ...sample,
          'ingredients': [
            {
              'name': 'Rice',
              'quantity': 200,
              'unit': 'g',
              'sourceRecordId': 'usda:172421',
              'reviewedCup': cup,
            },
          ],
        }),
      );

      final exported = recipeShareSnapshot(reviewedDraft);
      expect(exported['ingredients'], [
        {
          'name': 'Rice',
          'quantity': 200,
          'unit': 'g',
          'sourceRecordId': 'usda:172421',
        },
      ]);
      final localIngredient = reviewedDraft.toJson()['ingredients']! as List;
      expect(localIngredient.single['reviewedCup'], cup);
    },
  );

  test('owner list requires a server-provided link deadline', () async {
    final row = <String, Object?>{
      'id': id,
      'name': 'Rice bowl',
      'createdAt': '2026-11-01T12:34:56Z',
      'expiresAt': '2026-12-01T12:34:56Z',
    };
    final client = RecipeShareClient(
      configuration: configuration()!,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer session');
        expect(jsonDecode(request.body), {'action': 'list'});
        return http.Response(
          jsonEncode({
            'shares': [row],
            'next': null,
          }),
          200,
        );
      }),
      publishableKey: 'pub',
      accessToken: (owner) => owner == 'owner' ? 'session' : null,
    );
    final valid = (await client.list(owner: 'owner')).shares.single;
    expect(
      valid.expiresAt.difference(valid.createdAt),
      const Duration(days: 30),
    );
    final retry = isA<RecipeShareException>().having(
      (error) => error.reason,
      'reason',
      RecipeShareFailure.retry,
    );
    row['expiresAt'] = row['createdAt'];
    await expectLater(client.list(owner: 'owner'), throwsA(retry));
    row.remove('expiresAt');
    await expectLater(client.list(owner: 'owner'), throwsA(retry));
  });

  test('retired original request clears only its pending link', () async {
    final database = AppDatabase.forTesting(
      NativeDatabase.memory(),
      localOwnerId: 'owner',
    );
    addTearDown(database.close);
    FlutterSecureStorage.setMockInitialValues({});
    final repository = TrustedRecipeRepository(PreferencesRepository(database));
    final saved = await repository.saveReviewed(draft);
    final requests = <Map<String, Object?>>[];
    final store = RecipeShareOwnerStore(
      owner: 'owner',
      client: RecipeShareClient(
        configuration: configuration()!,
        httpClient: MockClient((request) async {
          requests.add(jsonDecode(request.body) as Map<String, Object?>);
          return switch (requests.length) {
            1 => http.Response('{}', 410),
            2 => http.Response('{"error":"recipe_share_request_retired"}', 410),
            _ => http.Response(jsonEncode({'id': id}), 200),
          };
        }),
        publishableKey: 'pub',
        accessToken: (owner) => owner == 'owner' ? 'session' : null,
      ),
      recipes: repository,
      stillCurrent: () => true,
      storage: const FlutterSecureStorage(),
    );
    Matcher failure(RecipeShareFailure reason) => isA<RecipeShareException>()
        .having((error) => error.reason, 'reason', reason);
    await expectLater(
      store.create(saved),
      throwsA(failure(RecipeShareFailure.retry)),
    );
    final stale = (await store.load()).single;
    await expectLater(
      store.retry(stale.requestId),
      throwsA(failure(RecipeShareFailure.requestRetired)),
    );
    expect(await store.load(), isEmpty);
    expect(requests, hasLength(2));
    expect(requests[0], requests[1]);
    final fresh = await store.create(saved);
    expect(fresh.remoteId, id);
    expect(fresh.requestId, isNot(stale.requestId));
    expect(fresh.link.token, isNot(stale.link.token));
  });

  test(
    'pending creation retries exact payload across reopen; owner can revoke',
    () async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: 'owner',
      );
      addTearDown(database.close);
      final repository = TrustedRecipeRepository(
        PreferencesRepository(database),
      );
      final saved = await repository.saveReviewed(draft);
      FlutterSecureStorage.setMockInitialValues({});
      final requests = <Map<String, Object?>>[];
      var current = true;
      final client = RecipeShareClient(
        configuration: configuration()!,
        httpClient: MockClient((request) async {
          expect(
            request.url.toString(),
            '$backend/functions/v1/recipe-share-v1',
          );
          expect(request.headers['authorization'], 'Bearer session');
          expect(request.followRedirects, isFalse);
          final body = jsonDecode(request.body) as Map<String, Object?>;
          requests.add(body);
          return switch (body['action']) {
            'create' when requests.length == 1 => http.Response('', 503),
            'create' => http.Response(jsonEncode({'id': id}), 200),
            'revoke' => http.Response('{"revoked":true}', 200),
            _ => throw StateError('unexpected operation'),
          };
        }),
        publishableKey: 'pub',
        accessToken: (owner) => owner == 'owner' && current ? 'session' : null,
      );
      RecipeShareOwnerStore open() => RecipeShareOwnerStore(
        owner: 'owner',
        client: client,
        recipes: repository,
        stillCurrent: () => current,
        storage: const FlutterSecureStorage(),
      );
      await expectLater(
        open().create(saved),
        throwsA(isA<RecipeShareException>()),
      );
      final store = open();
      final pending = (await store.load()).single;
      expect(pending.remoteId, isNull);
      expect(pending.link.token, hasLength(43));
      expect((await store.retry(pending.requestId)).remoteId, id);
      expect(requests[0], requests[1]);
      expect(
        requests.first.keys,
        unorderedEquals(['action', 'requestId', 'token', 'recipe']),
      );
      expect((await store.load()).single.pending, isNull);
      await store.revoke(id);
      expect(await store.load(), isEmpty);
      current = false;
      await expectLater(store.load(), throwsA(isA<RecipeShareException>()));
      expect(requests, hasLength(3));
    },
  );

  for (final revoked in [true, false]) {
    testWidgets(
      revoked
          ? 'recipient keeps nothing if owner revokes between preview and save'
          : 'recipient saves an independent copy and can choose a portion',
      (tester) async {
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        final repository = TrustedRecipeRepository(
          PreferencesRepository(database),
        );
        final snapshot = recipeShareSnapshot(draft);
        var reads = 0;
        final api = RecipeShareClient(
          configuration: configuration()!,
          httpClient: MockClient((request) async {
            expect(request.headers['authorization'], isNull);
            expect(jsonDecode(request.body), {
              'action': 'resolve',
              'token': token,
            });
            reads++;
            return reads == 1 || !revoked
                ? http.Response(jsonEncode({'recipe': snapshot}), 200)
                : http.Response('', 404);
          }),
          publishableKey: 'pub',
          accessToken: (_) =>
              throw StateError('anonymous preview requested a session'),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              trustedRecipeRepositoryProvider.overrideWithValue(repository),
              recipeShareClientProvider.overrideWithValue(api),
            ],
            child: MaterialApp(
              localizationsDelegates: const [AppLocalizations.delegate],
              home: RecipeSharePreviewPage(
                link: RecipeShareLink.fromToken(token)!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cooked portion weight 200.0 g'), findsOneWidget);
        final save = find.text('Save copy to My recipes');
        await tester.ensureVisible(save);
        await tester.pump();
        expect(save.hitTestable(), findsOneWidget);
        await tester.runAsync(() async {
          final confirmed = revoked
              ? null
              : repository.watch().firstWhere((rows) => rows.isNotEmpty);
          await tester.tap(save);
          await confirmed?.timeout(const Duration(seconds: 5));
        });
        await tester.pumpAndSettle();
        expect(reads, 2);
        final rows = (await tester.runAsync(repository.load))!;
        if (revoked) {
          expect(find.text('This recipe link is unavailable.'), findsOneWidget);
          expect(rows, isEmpty);
        } else {
          expect(rows.single.recipe.cookedWeightGrams, 800.0);
          expect(find.text('Saved to My recipes.'), findsOneWidget);
          expect(find.text('Adjust and log a portion'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
