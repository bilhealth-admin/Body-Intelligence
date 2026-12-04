import 'dart:convert';

import 'package:body_intelligence_log/features/community/data/community_repository.dart';
import 'package:body_intelligence_log/features/community/domain/community_models.dart';
import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_identity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _owner = '11111111-1111-4111-8111-111111111111';
const _barcode = '4006381333931';
const _label = 'https://manufacturer.example.invalid/label.png';

void main() {
  test(
    'an obsolete editor owner cannot submit through the current session',
    () async {
      final fixture = _CorrectionFixture();
      addTearDown(fixture.client.dispose);
      await fixture.signIn();

      await expectLater(
        fixture.repository.runForCommunityOwner(
          () => fixture.repository.submitProductReview(_draft()),
          ownerId: '22222222-2222-4222-8222-222222222222',
          isCurrentOwner: () => true,
        ),
        throwsA(isA<AuthException>()),
      );
      expect(fixture.posts, isEmpty);
    },
  );

  test(
    'unidentified product review keeps its optional evidence workflow',
    () async {
      final fixture = _CorrectionFixture();
      addTearDown(fixture.client.dispose);
      await fixture.signIn();

      await fixture.repository.submitProductReview(
        const ProductReviewDraft(
          name: 'Unidentified brand product',
          barcode: _barcode,
          kind: ProductKind.food,
        ),
      );
      expect(fixture.posts.single.containsKey('id'), isFalse);
      expect(fixture.posts.single['evidence_url'], isNull);
      expect(fixture.duplicateChecks, isEmpty);
    },
  );

  test('correction requires an HTTPS label before sending', () async {
    final fixture = _CorrectionFixture();
    addTearDown(fixture.client.dispose);
    await fixture.signIn();

    for (final evidence in [
      null,
      'http://manufacturer.example.invalid/label.png',
      'https:///label.png',
      'https://user:pass@manufacturer.example.invalid/label.png',
      'https://manufacturer.example.invalid/my label.png',
    ]) {
      await expectLater(
        fixture.repository.submitProductReview(_draft(label: evidence)),
        throwsArgumentError,
      );
    }
    await expectLater(
      fixture.repository.submitProductReview(_draft(note: '  ')),
      throwsArgumentError,
    );
    await expectLater(
      fixture.repository.submitProductReview(_draft(barcode: '4006381333932')),
      throwsArgumentError,
    );
    expect(fixture.posts, isEmpty);
  });

  test(
    'same owner and correction retry preserves a prior moderation row',
    () async {
      final fixture = _CorrectionFixture();
      addTearDown(fixture.client.dispose);
      await fixture.signIn();

      await fixture.repository.submitProductReview(_draft());
      await fixture.repository.submitProductReview(
        _draft(label: ' $_label ', barcode: '٤٠٠٦٣٨١٣٣٣٩٣١'),
      );
      expect(fixture.posts, hasLength(2));
      expect(fixture.posts.first, fixture.posts.last);
      final initial = fixture.posts.first;
      expect(initial['contributor_id'], _owner);
      expect(initial['barcode'], _barcode);
      expect(initial['evidence_url'], _label);
      expect(initial['observed_source'], 'Example public catalog');
      expect(initial['submission_source'], 'user_submission');
      expect(initial['status'], 'pending');
      for (final key in ['serving_grams', 'protein_g', 'calories_kcal']) {
        expect(initial.containsKey(key), isFalse);
      }
      expect(fixture.duplicateChecks.single['id'], 'eq.${initial['id']}');
      expect(fixture.duplicateChecks.single['contributor_id'], 'eq.$_owner');

      await fixture.repository.submitProductReview(
        _draft(note: 'Revised label shows a different portion unit.'),
      );
      expect(fixture.posts.last['id'], isNot(initial['id']));
      expect(fixture.duplicateChecks, hasLength(1));

      fixture.hideDuplicate = true;
      await expectLater(
        fixture.repository.submitProductReview(_draft()),
        throwsA(isA<PostgrestException>()),
      );
    },
  );
}

ProductReviewDraft _draft({
  String? label = _label,
  String barcode = _barcode,
  String note = 'The listed serving size differs from the label.',
}) => ProductReviewDraft(
  name: 'Label product',
  barcode: barcode,
  kind: ProductKind.food,
  evidenceUrl: label,
  note: note,
  observedSource: 'Example public catalog',
  isLabelBackedCorrection: true,
);

class _CorrectionFixture {
  late final client = SupabaseClient(
    'https://food-correction.invalid',
    'synthetic-only',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: CommunityOwnerHttpClient(MockClient(_send)),
  );
  late final repository = CommunityRepository(client);
  final posts = <Map<String, dynamic>>[];
  final insertedIds = <String>{};
  final duplicateChecks = <Map<String, String>>[];
  bool hideDuplicate = false;

  Future<void> signIn() async {
    await client.auth.signInWithPassword(
      email: 'qa@example.invalid',
      password: 'synthetic-only',
    );
  }

  Future<http.Response> _send(http.Request request) async {
    if (request.url.path == '/auth/v1/token') {
      final payload = base64Url
          .encode(utf8.encode(jsonEncode({'sub': _owner, 'exp': 4102444800})))
          .replaceAll('=', '');
      return _json({
        'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.fixture',
        'refresh_token': 'synthetic-refresh',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': _owner,
          'email': 'qa@example.invalid',
          'app_metadata': {},
          'user_metadata': {},
          'aud': 'authenticated',
          'created_at': '2026-10-19T00:00:00Z',
        },
      });
    }
    expect(request.url.path, '/rest/v1/bil_community_food_submissions');
    if (request.method == 'POST') {
      final data = jsonDecode(request.body) as Map<String, dynamic>;
      posts.add(data);
      final id = data['id'] as String?;
      if (id != null && !insertedIds.add(id)) {
        return _json(
          {'code': '23505', 'message': 'Existing ID'},
          status: 409,
          request: request,
        );
      }
      return http.Response('', 201, request: request);
    }
    expect(request.method, 'GET');
    final query = request.url.queryParameters;
    duplicateChecks.add(query);
    final id = query['id']!.substring(3);
    return _json([
      if (!hideDuplicate && insertedIds.contains(id)) {'id': id},
    ], request: request);
  }

  http.Response _json(Object body, {int status = 200, http.Request? request}) =>
      http.Response(
        jsonEncode(body),
        status,
        request: request,
        headers: {'content-type': 'application/json'},
      );
}
