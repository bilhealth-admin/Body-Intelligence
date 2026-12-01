import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_community_circle_metrics.dart';
import 'package:body_intelligence_log/features/community/circle_management/circle_management.dart';
import 'package:body_intelligence_log/features/community/circle_management/presentation/circle_management_surfaces.dart';
import 'package:body_intelligence_log/features/community/domain/community_circles.dart';
import 'package:body_intelligence_log/features/community/presentation/community_hub_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../parallel/bil06/circle_management_client_fixture.dart';
import '../../parallel/bil06/circle_management_ui_fixture.dart';

const _cover = Key('bil06-circle-detail-cover');
const _artwork = Key('bil06-circle-detail-cover-fallback');
const _retry = Key('circle-verified-media-retry');

class _Repository extends Bil06UiRepository {
  _Repository(super.client);

  @override
  Future<CommunityCirclePostBatch> loadCommunityCirclePosts({
    required String slug,
    DateTime? before,
    String? beforeId,
    int limit = 30,
  }) async => const CommunityCirclePostBatch(posts: [], hasMore: false);

  @override
  Future<Map<String, int>> loadCommunityPostViewCounts(
    List<String> postIds,
  ) async => const {};
}

ManagedCommunityCircle _walkingCircle({CircleMediaReference? cover}) =>
    ManagedCommunityCircle(
      circle: const CommunityCircle(
        slug: '10k-steps',
        titleCopyKey: 'community_circle_10k_steps',
        descriptionCopyKey: 'community_circle_10k_steps_body',
        rulesCopyKey: 'community_circle_standard_rules',
        access: CommunityCircleAccess.public,
        joinPolicy: CommunityCircleJoinPolicy.open,
        featured: true,
        memberCount: 1,
        postCount: 1,
      ),
      cover: cover,
    );

const _reference = CircleMediaReference(
  bucket: circleMediaBucket,
  objectPath: '$bil06OwnerA/10k-steps/cover/$bil06MediaId.jpg',
  mimeType: 'image/jpeg',
  byteLength: 100,
  width: 120,
  height: 90,
);

Future<_Repository> _repository(WidgetTester tester) async {
  final client = await tester.runAsync(() async {
    final client = SupabaseClient(
      'https://circle-presentation.invalid',
      'synthetic-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final payload = base64Url
        .encode(
          utf8.encode(jsonEncode({'sub': bil06OwnerA, 'exp': 4102444800})),
        )
        .replaceAll('=', '');
    await client.auth.recoverSession(
      jsonEncode({
        'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.fixture',
        'refresh_token': 'synthetic-refresh',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': bil06OwnerA,
          'email': 'circle@example.invalid',
          'app_metadata': <String, Object?>{},
          'user_metadata': <String, Object?>{},
          'aud': 'authenticated',
          'created_at': '2026-10-07T00:00:00Z',
        },
      }),
    );
    return client;
  });
  addTearDown(() => tester.runAsync(client!.dispose));
  return _Repository(client!);
}

void main() {
  test('circle metric plurals cover all released locale variants', () {
    expect(CommunityCircleMetricCopy.coversSupportedLocales, isTrue);
    const members = CommunityCircleMetric.members;
    const posts = CommunityCircleMetric.posts;
    expect(CommunityCircleMetricCopy.label(0, 'en', posts), '0 posts');
    expect(CommunityCircleMetricCopy.label(1, 'en', posts), '1 post');
    expect(CommunityCircleMetricCopy.label(1, 'en', members), '1 member');
    expect(CommunityCircleMetricCopy.label(2, 'en', members), '2 members');
    expect(CommunityCircleMetricCopy.label(1, 'ar', posts), 'منشور واحد');
    expect(CommunityCircleMetricCopy.label(2, 'ar', members), 'عضوان');
    expect(CommunityCircleMetricCopy.label(2, 'ru', posts), '2 публикации');
    expect(CommunityCircleMetricCopy.label(5, 'ru', posts), '5 публикаций');
    expect(CommunityCircleMetricCopy.label(22, 'uk', posts), '22 дописи');
    expect(CommunityCircleMetricCopy.label(1, 'zh-Hans', posts), '1 篇帖子');
    expect(CommunityCircleMetricCopy.label(1, 'zh-Hant', posts), '1 篇貼文');
    expect(CommunityCircleMetricCopy.label(1, 'pt-BR', posts), '1 publicação');
    expect(CommunityCircleMetricCopy.label(2, 'pt-PT', posts), '2 publicações');
    for (final tag in BilLocalePolicy.productionTags) {
      for (final value in [0, 1, 2, 5, 21, 1234]) {
        for (final metric in CommunityCircleMetric.values) {
          final label = CommunityCircleMetricCopy.label(value, tag, metric);
          expect(label, isNotEmpty, reason: '$tag $value $metric');
          expect(label, isNot(contains('{n}')));
        }
      }
    }
  });

  testWidgets(
    'a circle without a cover shows compact artwork and singular metrics',
    (tester) async {
      await bil06UiSize(tester, width: 320);
      final repository = await _repository(tester);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: CommunityCirclePage(
            repository: repository,
            circle: _walkingCircle(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('10K Steps'), findsOneWidget);
      expect(find.byKey(_artwork), findsOneWidget);
      expect(tester.getSize(find.byKey(_cover)).height, 84);
      expect(find.byKey(_retry), findsNothing);
      expect(
        find.descendant(of: find.byKey(_cover), matching: find.byType(Image)),
        findsNothing,
      );
      expect(find.text('Image unavailable'), findsNothing);
      expect(find.text('1 post'), findsOneWidget);
      expect(find.text('1 member'), findsOneWidget);
      expect(find.text('1 posts'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final url in [null, 'https://circle-cdn.invalid/expired.jpg']) {
    testWidgets(
      'managed cover retries once after ${url == null ? 'missing signature' : 'HTTP failure'}',
      (tester) async {
        await bil06UiSize(tester);
        final repository = await _repository(tester);
        final response = Completer<ManagedCommunityCircle?>();
        final gateway = Bil06FakeGateway(circleSlug: '10k-steps')
          ..onReadCircle = (slug) {
            expect(slug, '10k-steps');
            return response.future;
          };
        await tester.pumpWidget(
          MaterialApp(
            home: CommunityCirclePage(
              repository: repository,
              circle: _walkingCircle(cover: _reference.withSignedUrl(url)),
              managementGatewayFactory: (_, _, _, _) => gateway,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(_artwork), findsOneWidget);
        expect(tester.getSize(find.byKey(_cover)).height, 144);
        expect(find.byKey(_retry).hitTestable(), findsOneWidget);
        expect(gateway.readCircleCalls, 0);
        await tester.tap(find.byKey(_retry));
        await tester.pump();
        expect(find.byKey(_retry), findsNothing);
        expect(gateway.readCircleCalls, 1);
        // The server can remove a previously published image before retry.
        response.complete(_walkingCircle());
        await tester.pumpAndSettle();
        expect(find.byKey(_artwork), findsOneWidget);
        expect(tester.getSize(find.byKey(_cover)).height, 84);
        expect(find.byKey(_retry), findsNothing);
        expect(find.text('Image unavailable'), findsNothing);
        expect(gateway.readCircleCalls, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
