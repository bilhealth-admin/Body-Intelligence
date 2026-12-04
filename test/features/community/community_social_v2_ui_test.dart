import 'dart:async';

import 'package:body_intelligence_log/app/theme/bil_flat_icon.dart';
import 'package:body_intelligence_log/app/theme/bil_semantic_icons.dart';
import 'package:body_intelligence_log/features/community/presentation/community_sapphire.dart';
import 'package:body_intelligence_log/shared/widgets/bil_native_symbols.dart';
import 'package:body_intelligence_log/shared/widgets/bil_refresh_indicator.dart';

import 'package:body_intelligence_log/features/community/data/community_repository.dart';
import 'package:body_intelligence_log/features/community/domain/community_comment_threads.dart';
import 'package:body_intelligence_log/features/community/domain/community_content_policy.dart';
import 'package:body_intelligence_log/features/community/domain/community_models.dart';
import 'package:body_intelligence_log/features/community/presentation/community_hub_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import '../../support/community_interaction_test_support.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _policy = CommunityContentPolicy.fromJson({
  'version': 'community-policy-v1',
  'locale_code': 'en',
  'document_url': 'https://www.bilhealth.com/community-guidelines',
  'effective_at': '2026-09-08T00:00:00Z',
});

final class _SocialV2Repository extends CommunityRepository {
  _SocialV2Repository()
    : super(
        SupabaseClient(
          'https://social-v2.invalid',
          'social-v2-test-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  static const currentId = '11111111-1111-4111-8111-111111111111';
  static const authorId = '22222222-2222-4222-8222-222222222222';
  static const postId = '33333333-3333-4333-8333-333333333333';
  static const myPostId = '66666666-6666-4666-8666-666666666666';
  static const rootId = '44444444-4444-4444-8444-444444444444';
  static const replyId = '55555555-5555-4555-8555-555555555555';

  String rootBody = 'Root comment can be selected';
  String postBody = 'A real Community Social v2 post';
  String replyAuthorId = currentId;
  final reportedCommentIds = <String>[];
  bool saved = false;
  bool postLiked = false;
  int postLikeCount = 2;
  int commentCount = 2;
  int addFailuresRemaining = 0;
  int savedMutations = 0;
  int postLikeMutations = 0;
  int commentLikeMutations = 0;
  int commentReports = 0;
  int blocks = 0;
  int friendRequests = 0;
  String? postLocation;
  final List<String> submittedClientIds = [];
  final List<String> submittedBodies = [];
  final List<String?> submittedParentIds = [];
  final List<CommunityComment> added = [];

  CommunityPost get post => CommunityPost(
    id: postId,
    authorId: authorId,
    authorName: 'BIL Training Partner',
    body: postBody,
    createdAt: DateTime.utc(2026, 9, 8, 9),
    likeCount: postLikeCount,
    liked: postLiked,
    commentCount: commentCount,
    saved: saved,
    authorHandle: 'training_partner',
    locationLabel: postLocation,
    authorRelationship: CommunityRelationshipStatus.none,
    authorCanRequest: true,
  );

  CommunityPost get myPost => CommunityPost(
    id: myPostId,
    authorId: currentId,
    authorName: 'BIL Tester',
    body: 'My pending Community post',
    createdAt: DateTime.utc(2026, 9, 8, 12),
    moderationStatus: CommunityPostModerationStatus.pending,
  );

  CommunityPostStats get stats => CommunityPostStats(
    postId: postId,
    likeCount: postLikeCount,
    liked: postLiked,
    commentCount: commentCount,
  );

  List<CommunityComment> get comments => [
    CommunityComment(
      id: rootId,
      authorId: authorId,
      body: rootBody,
      createdAt: DateTime.utc(2026, 9, 8, 10),
      likeCount: 1,
      liked: false,
      authorName: 'BIL Training Partner',
      authorHandle: 'training_partner',
    ),
    CommunityComment(
      id: replyId,
      authorId: replyAuthorId,
      parentId: rootId,
      body: 'One-level reply',
      createdAt: DateTime.utc(2026, 9, 8, 10, 1),
      likeCount: 0,
      liked: false,
      authorName: 'BIL Tester',
      authorHandle: 'bil_tester',
    ),
    ...added,
  ];

  @override
  String get currentUserId => currentId;

  @override
  Future<bool> isCommunityModerator() async => false;

  @override
  Future<CommunityProfile?> loadMyProfile() async => const CommunityProfile(
    userId: currentId,
    displayName: 'BIL Tester',
    localeCode: 'en',
    discoverable: true,
  );

  @override
  Future<CommunityPolicyState> loadCommunityPolicyState({
    required String localeCode,
  }) async =>
      CommunityPolicyState.accepted(_policy, acceptedVersion: _policy.version);

  @override
  Future<List<CommunityPost>> loadFeed({int limit = 40}) async => [post];

  @override
  Future<CommunityFeedBatch> loadMyPosts({
    DateTime? before,
    String? beforeId,
    int limit = 40,
  }) async => CommunityFeedBatch(posts: [myPost], hasMore: false);

  @override
  Future<List<Map<String, dynamic>>> loadFriendshipsWithProfiles() async => [];

  @override
  Future<List<Map<String, dynamic>>> loadMyFoodSubmissions() async => [];

  @override
  Future<List<CommunityPostStats>> loadPostStats(List<String> postIds) async =>
      [stats];

  @override
  Future<CommunityPostStats> setPostLiked(
    String targetPostId, {
    required bool liked,
  }) async {
    expect(targetPostId, postId);
    postLikeMutations++;
    postLiked = liked;
    postLikeCount += liked ? 1 : -1;
    return stats;
  }

  @override
  Future<CommunitySavedState> setPostSaved(
    String targetPostId, {
    required bool saved,
  }) async {
    expect(targetPostId, postId);
    savedMutations++;
    this.saved = saved;
    return CommunitySavedState(postId: postId, saved: saved);
  }

  @override
  Future<CommunitySavedPostBatch> loadSavedPosts({
    DateTime? before,
    String? beforeId,
    int limit = 30,
  }) async => CommunitySavedPostBatch(
    posts: saved ? [post.withSaved(true)] : const [],
    hasMore: false,
  );

  @override
  Future<List<CommunityComment>> loadPostComments(
    String targetPostId, {
    DateTime? after,
    String? afterId,
    int limit = 30,
  }) async {
    expect(targetPostId, postId);
    return after == null ? comments : const [];
  }

  @override
  Future<CommunityComment> addPostComment({
    required String postId,
    required String body,
    required String clientId,
    String? parentId,
  }) async {
    submittedClientIds.add(clientId);
    submittedBodies.add(body);
    submittedParentIds.add(parentId);
    if (addFailuresRemaining > 0) {
      addFailuresRemaining--;
      throw StateError('injected retryable failure');
    }
    final comment = CommunityComment(
      id: clientId,
      authorId: currentId,
      parentId: parentId,
      body: body,
      createdAt: DateTime.utc(2026, 9, 8, 11, added.length),
      likeCount: 0,
      liked: false,
      authorName: 'BIL Tester',
      authorHandle: 'bil_tester',
    );
    added.add(comment);
    commentCount++;
    return comment;
  }

  @override
  Future<CommunityComment> setCommentLiked(
    CommunityComment comment, {
    required bool liked,
  }) async {
    commentLikeMutations++;
    return comment.copyWith(
      liked: liked,
      likeCount: comment.likeCount + (liked ? 1 : -1),
    );
  }

  @override
  Future<void> reportComment(String commentId, {required String reason}) async {
    commentReports++;
    reportedCommentIds.add(commentId);
  }

  @override
  Future<void> blockMember(String userId) async {
    expect(userId, authorId);
    blocks++;
  }

  @override
  Future<CommunityFriendRequestStatus> requestFriend(String addresseeId) async {
    expect(addresseeId, authorId);
    friendRequests++;
    return CommunityFriendRequestStatus.pending;
  }
}

Widget _app(CommunityRepository repository) => MaterialApp(
  locale: const Locale('en'),
  home: CommunityHubPage(repository: repository),
);

final class _EmptyCommentsRefreshRepository extends _SocialV2Repository {
  _EmptyCommentsRefreshRepository() {
    commentCount = 0;
  }

  Completer<List<CommunityCommentThread>>? nextComments;
  bool visible = true;

  @override
  Future<List<CommunityPostStats>> loadPostStats(List<String> ids) async => [
    if (visible && ids.contains(_SocialV2Repository.postId)) stats,
  ];

  @override
  CommunityPost get post => CommunityPost(
    id: _SocialV2Repository.postId,
    authorId: _SocialV2Repository.authorId,
    authorName: 'Photo author',
    body: 'A photo from today',
    createdAt: DateTime.utc(2026, 9, 8),
    mediaObjectPath: 'owner/photo.png',
    mediaUrl: 'asset://assets/branding/google_translate_color.png',
    mediaMimeType: 'image/png',
    mediaWidth: 600,
    mediaHeight: 480,
    mediaBytes: 100,
  );

  @override
  Future<List<CommunityCommentThread>> loadPostCommentThreads(
    String postId, {
    DateTime? after,
    String? afterId,
    int limit = 20,
  }) => nextComments?.future ?? Future.value(const []);
}

final class _ReplyRaceRepository extends _SocialV2Repository {
  final pendingReplies = Completer<List<CommunityComment>>();
  bool refreshed = false;
  int replyLoads = 0;

  @override
  bool get useServerThreadedCommunityComments => true;

  @override
  Future<List<CommunityCommentThread>> loadPostCommentThreads(
    String postId, {
    DateTime? after,
    String? afterId,
    int limit = 20,
  }) async => [
    CommunityCommentThread(
      root: comments.first.copyWith(replyCount: refreshed ? 0 : 4),
      replies: refreshed ? [] : [comments[1]],
      replyCount: refreshed ? 0 : 4,
    ),
  ];

  @override
  Future<List<CommunityComment>> loadCommentReplies(
    String rootId, {
    DateTime? after,
    String? afterId,
    int limit = 20,
  }) {
    replyLoads++;
    return pendingReplies.future;
  }
}

void main() {
  testWidgets(
    'dragging an expanded long post scrolls the actual Explore feed',
    (tester) async {
      tester.view.physicalSize = const Size(390, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _SocialV2Repository()
        ..postBody = List.filled(
          55,
          'نص من منشور طويل يمكن قراءته وتحديده.',
        ).join('\n');
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      final toggle = find.byKey(
        const Key('community-post-expand-${_SocialV2Repository.postId}'),
      );
      await tapCommunityControl(tester, toggle);
      await tester.pumpAndSettle();
      final feed = find.descendant(
        of: find.byKey(const Key('community-public-feed')),
        matching: find.byType(CustomScrollView),
      );
      final view = tester.widget<CustomScrollView>(feed);
      final scroll = view.controller!.position;
      final body = find.byKey(
        const Key('community-post-body-${_SocialV2Repository.postId}'),
      );
      expect(tester.widget(body), isA<SelectableText>());
      final rect = tester.getRect(feed).intersect(tester.getRect(body));
      expect(rect.height, greaterThan(80));
      final offset = scroll.pixels;
      await tester.dragFrom(rect.center, const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(scroll.pixels, greaterThan(offset + 85));
      expect(tester.widget(body), isA<SelectableText>());
    },
  );

  testWidgets(
    'refreshing an open photo post preserves its scroll surface with zero comments',
    (tester) async {
      final repository = _EmptyCommentsRefreshRepository();
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-post-comments-${_SocialV2Repository.postId}'),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byKey(const Key('community-post-detail-list'));
      final media = find.descendant(
        of: list,
        matching: find.byKey(
          const Key('community-post-image-${_SocialV2Repository.postId}'),
        ),
      );
      final scroll = Scrollable.of(tester.element(media));
      scroll.position.jumpTo(20);
      await tester.pump();
      final imageElement = tester.element(media);
      final image = find.descendant(of: media, matching: find.byType(Image));
      expect(image, findsOneWidget);
      final mediaRect = tester.getRect(media);
      final scrollOffset = scroll.position.pixels;
      final held = repository.nextComments =
          Completer<List<CommunityCommentThread>>();
      final refresh = tester
          .widget<BilRefreshIndicator>(
            find
                .ancestor(of: list, matching: find.byType(BilRefreshIndicator))
                .first,
          )
          .onRefresh();
      await tester.pump();
      try {
        expect(list, findsOneWidget);
        expect(tester.element(media), same(imageElement));
        expect(tester.getRect(media), mediaRect);
        expect(scroll.position.pixels, scrollOffset);
        expect(
          find.descendant(of: list, matching: find.text('A photo from today')),
          findsOneWidget,
        );
      } finally {
        held.complete(const []);
        await refresh;
        await tester.pumpAndSettle();
      }
      final failed = repository.nextComments =
          Completer<List<CommunityCommentThread>>();
      final failedRefresh = tester
          .widget<BilRefreshIndicator>(
            find
                .ancestor(of: list, matching: find.byType(BilRefreshIndicator))
                .first,
          )
          .onRefresh();
      failed.completeError(
        TimeoutException('comments temporarily unavailable'),
      );
      await failedRefresh;
      await tester.pump();
      await tester.pump();
      expect(tester.element(media), same(imageElement));
      final retry = find.byKey(const Key('community-post-detail-retry'));
      expect(retry.hitTestable(), findsOneWidget);
      expect(scroll.position.pixels, scrollOffset);
      repository.nextComments = null;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(list, findsOneWidget);
      expect(tester.element(media), same(imageElement));
      expect(tester.getRect(media), mediaRect);
      expect(scroll.position.pixels, scrollOffset);
      repository.visible = false;
      final denied = repository.nextComments =
          Completer<List<CommunityCommentThread>>();
      final rejected = tester
          .widget<BilRefreshIndicator>(
            find
                .ancestor(of: list, matching: find.byType(BilRefreshIndicator))
                .first,
          )
          .onRefresh();
      await tester.pump();
      await tester.pump();
      expect(
        media,
        findsNothing,
        reason: 'the stats RPC no longer returns this visible post',
      );
      expect(list, findsNothing);
      denied.complete(const []);
      await rejected;
      await tester.pumpAndSettle();
      expect(retry.hitTestable(), findsOneWidget);
    },
  );
  group('comment Unicode retention', () {
    late _SocialV2Repository repository;

    // Keep the Supabase JSON/process lifecycle in the real runner zone.
    setUp(() => repository = _SocialV2Repository());
    tearDown(() => repository.communitySocialClient.dispose());

    final boundaries = {
      'astral emoji': List.filled(1200, '😀').join(),
      'joined emoji': '${List.filled(1197, 'a').join()}👩‍💻',
    };
    for (final boundary in boundaries.entries) {
      testWidgets('${boundary.key} overflow and retry keep the whole comment', (
        tester,
      ) async {
        await tester.pumpWidget(_app(repository));
        await tester.pumpAndSettle();
        await tapCommunityControl(
          tester,
          find.byKey(
            const Key('community-post-comments-${_SocialV2Repository.postId}'),
          ),
        );
        await tester.pumpAndSettle();

        final editor = find.byKey(const Key('community-comment-composer'));
        final submit = find.byKey(const Key('community-comment-submit'));
        final body = boundary.value;
        final overflow = '${body}a';
        await tester.enterText(editor, overflow);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(editor).controller!.text, overflow);
        expect(find.text('1201 / 1200'), findsOneWidget);
        await tapCommunityControl(tester, submit);
        await tester.pumpAndSettle();
        expect(repository.submittedClientIds, isEmpty);
        expect(repository.submittedBodies, isEmpty);
        expect(tester.widget<TextField>(editor).controller!.text, overflow);

        repository.addFailuresRemaining = 1;
        await tester.enterText(editor, body);
        await tester.pumpAndSettle();
        expect(find.text('1200 / 1200'), findsOneWidget);
        await tapCommunityControl(tester, submit);
        await tester.pumpAndSettle();
        expect(repository.submittedBodies, [body]);
        expect(repository.added, isEmpty);
        expect(tester.widget<TextField>(editor).controller!.text, body);

        // Invalid edits do not mint a new id for an uncertain write. Restoring
        // the exact failed payload must retain its original idempotency key.
        await tester.enterText(editor, overflow);
        await tapCommunityControl(tester, submit);
        await tester.pumpAndSettle();
        expect(repository.submittedBodies, [body]);
        expect(tester.widget<TextField>(editor).controller!.text, overflow);
        await tester.enterText(editor, body);
        await tapCommunityControl(tester, submit);
        await tester.pumpAndSettle();
        expect(repository.submittedBodies, [body, body]);
        expect(repository.submittedClientIds, hasLength(2));
        expect(
          repository.submittedClientIds.last,
          repository.submittedClientIds.first,
        );
        expect(repository.added.single.body, body);
        expect(tester.widget<TextField>(editor).controller!.text, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }
  });

  testWidgets('late reply page cannot override an authoritative refresh', (
    tester,
  ) async {
    final repository = _ReplyRaceRepository();
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await tapCommunityControl(
      tester,
      find.byKey(
        const Key('community-post-comments-${_SocialV2Repository.postId}'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('One-level reply'), findsNothing);
    await tapCommunityControl(
      tester,
      find.byKey(
        const Key(
          'community-comment-view-replies-${_SocialV2Repository.rootId}',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('One-level reply'), findsOneWidget);
    final more = find.byKey(
      const Key('community-comment-load-replies-${_SocialV2Repository.rootId}'),
    );
    final detailScrollable = find
        .descendant(
          of: find.byKey(const Key('community-post-detail-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    // The ListView owns the first Scrollable. Descendants also include the
    // read-only selectable comment TextFields' internal scrollables.
    expect(detailScrollable, findsOneWidget);
    expect(
      tester.widget<Scrollable>(detailScrollable).axisDirection,
      AxisDirection.down,
    );
    expect(
      tester
          .state<ScrollableState>(detailScrollable)
          .position
          .viewportDimension,
      greaterThan(200),
    );
    await tester.scrollUntilVisible(more, 300, scrollable: detailScrollable);
    expect(more.hitTestable(), findsOneWidget);
    await tapCommunityControl(tester, more.hitTestable());
    await tester.pump();
    expect(repository.replyLoads, 1);
    repository.refreshed = true;
    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator).last)
        .onRefresh();
    await tester.pump();
    // The same root still exists; only its authoritative replies were removed.
    expect(find.text('Root comment can be selected'), findsOneWidget);
    expect(find.text('One-level reply'), findsNothing);
    repository.pendingReplies.complete([
      CommunityComment(
        id: '77777777-7777-4777-8777-777777777777',
        authorId: _SocialV2Repository.authorId,
        parentId: _SocialV2Repository.rootId,
        body: 'Stale blocked reply',
        createdAt: DateTime.utc(2026, 9, 8, 10, 2),
        likeCount: 0,
        liked: false,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Stale blocked reply'), findsNothing);
    expect(
      find.byKey(
        const Key(
          'community-comment-hide-replies-${_SocialV2Repository.rootId}',
        ),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Community opens on posts with one settings entry and preserves BIL Code inside it',
    (tester) async {
      await tester.pumpWidget(_app(_SocialV2Repository()));
      await tester.pumpAndSettle();

      expect(find.byType(TabBar), findsNothing);
      expect(tester.widget<AppBar>(find.byType(AppBar)).actions, hasLength(3));
      for (final key in const [
        'community-search',
        'community-updates',
        'community-settings',
      ]) {
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byKey(Key(key)),
          ),
          findsOneWidget,
        );
      }
      expect(find.byKey(const Key('community-my-bil-code')), findsNothing);
      expect(
        tester
            .widget<Semantics>(find.byKey(const Key('community-public-feed')))
            .properties
            .label,
        'Shared with BIL members',
      );
      await tapCommunityControl(
        tester,
        find.byKey(const Key('community-settings')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('community-my-bil-code')), findsOneWidget);
      expect(find.byKey(const Key('community-nav-messages')), findsOneWidget);
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('ordinary flat icons retain native symbols on $platform', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: const Scaffold(
            body: BilFlatIcon(kind: BilSemanticIconKind.community),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final native = tester.widget<BilNativeSymbolGlyph>(
        find.byType(BilNativeSymbolGlyph),
      );
      expect(native.symbol, BilSettingsSymbol.people);
      expect(tester.takeException(), isNull);
    });

    group('Community action glyph fixtures on $platform', () {
      late _SocialV2Repository repository;
      // Match the existing Unicode fixture: SDK workers live outside WidgetFakeAsync.
      setUp(() => repository = _SocialV2Repository());
      tearDown(() => repository.communitySocialClient.dispose());

      for (final brightness in Brightness.values) {
        testWidgets(
          'Community action glyphs stay distinct through the badge on $platform $brightness',
          (tester) async {
            try {
              await tester.pumpWidget(
                MaterialApp(
                  theme: ThemeData(platform: platform, brightness: brightness),
                  locale: const Locale('en'),
                  home: CommunityHubPage(repository: repository),
                ),
              );
              await tester.pumpAndSettle();
              await tapCommunityControl(
                tester,
                find.byKey(const Key('community-settings')),
              );
              await tester.pumpAndSettle();

              const actions = {
                'community-nav-account': Icons.account_circle_outlined,
                'community-nav-messages': Icons.chat_bubble_outline_rounded,
                'community-nav-channels': Icons.forum_outlined,
                'community-nav-friends': Icons.people_outline_rounded,
                'community-my-bil-code': Icons.qr_code_2_rounded,
              };
              final renderedGlyphs = <IconData>{};
              for (final action in actions.entries) {
                final row = find.byKey(Key(action.key));
                await tester.scrollUntilVisible(
                  row,
                  180,
                  scrollable: find
                      .descendant(
                        of: find.byKey(const Key('community-navigation-sheet')),
                        matching: find.byType(Scrollable),
                      )
                      .first,
                );
                await tester.pumpAndSettle();
                final badge = find.descendant(
                  of: row,
                  matching: find.byType(BilSemanticIconBadge),
                );
                expect(
                  find.descendant(of: row, matching: find.byType(BilFlatIcon)),
                  findsOneWidget,
                );
                expect(badge, findsOneWidget);
                // This checks the production branch before host/native selection:
                // no category bitmap can replace these explicit action glyphs.
                expect(
                  find.descendant(
                    of: badge,
                    matching: find.byType(BilNativeSymbolGlyph),
                  ),
                  findsNothing,
                );
                final glyph = tester.widget<Icon>(
                  find.descendant(of: badge, matching: find.byType(Icon)),
                );
                expect(glyph.icon, action.value);
                expect(glyph.size, 22);
                expect(
                  glyph.color,
                  CommunitySapphire.actionBlue(tester.element(row)),
                );
                expect(tester.getSize(badge), const Size(42, 42));
                renderedGlyphs.add(glyph.icon!);
              }
              expect(renderedGlyphs, hasLength(actions.length));
              expect(tester.takeException(), isNull);
            } finally {
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pump();
            }
          },
        );
      }
    });
  }

  testWidgets('feed author name and avatar open the correct profile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _SocialV2Repository()..postLocation = 'Jordan';
    final router = GoRouter(
      initialLocation: '/community',
      routes: [
        GoRoute(
          path: '/community',
          builder: (context, state) => CommunityHubPage(repository: repository),
        ),
        GoRoute(
          path: '/community/profile/:userId',
          builder: (context, state) => Scaffold(
            body: Text('Profile: ${state.pathParameters['userId']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('@training_partner'), findsNothing);
    final age = find.byKey(
      const Key('community-post-age-${_SocialV2Repository.postId}'),
    );
    expect(age, findsOneWidget);
    final country = find.byKey(
      const Key('community-post-location-${_SocialV2Repository.postId}'),
    );
    expect(tester.widget<Text>(country).data, 'Jordan');
    expect(tester.getCenter(age).dx, lessThan(tester.getCenter(country).dx));
    for (final element in ['name', 'avatar']) {
      final target = find.byKey(
        Key('community-post-author-$element-${_SocialV2Repository.postId}'),
      );
      expect(tester.getSize(target).height, greaterThanOrEqualTo(44));
      await tapCommunityControl(tester, target);
      await tester.pumpAndSettle();
      expect(
        find.text('Profile: ${_SocialV2Repository.authorId}'),
        findsOneWidget,
      );
      router.pop();
      await tester.pumpAndSettle();
    }
    expect(repository.friendRequests, 0);
  });

  testWidgets('save action is authoritative and saved collection is private', (
    tester,
  ) async {
    final repository = _SocialV2Repository();
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();

    expect(find.text('@training_partner'), findsNothing);

    await tapCommunityControl(
      tester,
      find.byKey(
        const Key('community-post-save-${_SocialV2Repository.postId}'),
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.saved, isTrue);
    expect(repository.savedMutations, 1);
    expect(find.byTooltip('Remove from saved'), findsOneWidget);

    await tapCommunityControl(
      tester,
      find.byKey(const Key('community-settings')),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('community-saved-posts')),
      180,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('community-navigation-sheet')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tapCommunityControl(
      tester,
      find.byKey(const Key('community-saved-posts')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saved posts'), findsOneWidget);
    expect(find.text('A real Community Social v2 post'), findsOneWidget);

    await tapCommunityControl(
      tester,
      find.byKey(
        const Key('community-post-save-${_SocialV2Repository.postId}'),
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.saved, isFalse);
    expect(repository.savedMutations, 2);
    expect(
      find.text('Posts you save are private and appear here.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'My posts exposes pending posts privately and does not offer invalid social actions',
    (tester) async {
      final repository = _SocialV2Repository();
      await tester.pumpWidget(
        MaterialApp(home: CommunityMyPostsPage(repository: repository)),
      );
      await tester.pumpAndSettle();

      expect(find.text('My posts'), findsOneWidget);
      expect(find.text('My pending Community post'), findsOneWidget);
      expect(
        find.byKey(
          const Key('community-post-status-${_SocialV2Repository.myPostId}'),
        ),
        findsOneWidget,
      );
      final like = tester.widget<TextButton>(
        find.byKey(
          const Key('community-post-like-${_SocialV2Repository.myPostId}'),
        ),
      );
      final comments = tester.widget<TextButton>(
        find.byKey(
          const Key('community-post-comments-${_SocialV2Repository.myPostId}'),
        ),
      );
      expect(like.onPressed, isNull);
      expect(comments.onPressed, isNull);
    },
  );

  testWidgets(
    'post detail supports likes, one-level replies, reports, and retry-safe comments',
    (tester) async {
      final repository = _SocialV2Repository()..addFailuresRemaining = 1;
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-post-comments-${_SocialV2Repository.postId}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const Key('community-comment-body-${_SocialV2Repository.rootId}'),
        ),
        findsOneWidget,
      );
      expect(find.text('One-level reply'), findsNothing);
      await tapCommunityControl(
        tester,
        find.byKey(
          const Key(
            'community-comment-view-replies-${_SocialV2Repository.rootId}',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('One-level reply'), findsOneWidget);

      await tapCommunityControl(
        tester,
        find.byKey(const Key('community-post-detail-like')),
      );
      await tester.pumpAndSettle();
      expect(repository.postLikeMutations, 1);

      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-comment-like-${_SocialV2Repository.rootId}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.commentLikeMutations, 1);

      await tester.enterText(
        find.byKey(const Key('community-comment-composer')),
        'Retry-safe comment',
      );
      await tapCommunityControl(
        tester,
        find.byKey(const Key('community-comment-submit')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry-safe comment'), findsOneWidget);
      await tapCommunityControl(
        tester,
        find.byKey(const Key('community-comment-submit')),
      );
      await tester.pumpAndSettle();
      expect(repository.submittedClientIds, hasLength(2));
      expect(
        repository.submittedClientIds.first,
        repository.submittedClientIds.last,
      );
      expect(repository.submittedParentIds, everyElement(isNull));

      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-comment-reply-${_SocialV2Repository.rootId}'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('community-comment-composer')),
        'Bounded reply',
      );
      await tapCommunityControl(
        tester,
        find.byKey(const Key('community-comment-submit')),
      );
      await tester.pumpAndSettle();
      expect(repository.submittedParentIds.last, _SocialV2Repository.rootId);

      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-comment-actions-${_SocialV2Repository.rootId}'),
        ),
      );
      await tester.pumpAndSettle();
      await tapCommunityControl(tester, find.text('Report'));
      await tester.pumpAndSettle();
      expect(repository.commentReports, 0);
      await tapCommunityControl(
        tester,
        find.byKey(const Key('community-report-reason-tap-harassment')),
      );
      await tapCommunityControl(
        tester,
        find.byKey(const Key('community-report-submit')),
      );
      await tester.pumpAndSettle();
      expect(repository.commentReports, 1);

      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-comment-actions-${_SocialV2Repository.rootId}'),
        ),
      );
      await tester.pumpAndSettle();
      await tapCommunityControl(tester, find.text('Block member'));
      await tester.pumpAndSettle();
      expect(repository.blocks, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'expanded real comment collapses on composer tap without losing input or sending a mutation',
    (tester) async {
      final repository = _SocialV2Repository()
        ..rootBody = List.filled(30, 'Long community comment.').join(' ');
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-post-comments-${_SocialV2Repository.postId}'),
        ),
      );
      await tester.pumpAndSettle();
      final arrow = find.byKey(
        const Key('community-comment-expand-${_SocialV2Repository.rootId}'),
      );
      await tapCommunityControl(tester, arrow);
      await tester.pumpAndSettle();
      final body = find.byKey(
        const Key('community-comment-body-${_SocialV2Repository.rootId}'),
      );
      expect(tester.widget<SelectableText>(body).data, repository.rootBody);
      final composer = find.byKey(const Key('community-comment-composer'));
      await tester.tap(composer);
      await tester.pump();
      await tester.enterText(composer, 'Keep this draft');
      expect(tester.widget<Text>(body).maxLines, 3);
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Keep this draft',
      );
      expect(repository.submittedBodies, isEmpty);
      expect(repository.commentLikeMutations, 0);
      expect(repository.commentReports, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'expanded comment and reply report their own IDs only after the matching confirmation',
    (tester) async {
      final repository = _SocialV2Repository()
        ..rootBody = List.filled(20, 'Long root comment text').join(' ')
        ..replyAuthorId = _SocialV2Repository.authorId;
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-post-comments-${_SocialV2Repository.postId}'),
        ),
      );
      await tester.pumpAndSettle();
      await tapCommunityControl(
        tester,
        find.byKey(
          const Key('community-comment-expand-${_SocialV2Repository.rootId}'),
        ),
      );
      await tester.pumpAndSettle();
      for (final id in [
        _SocialV2Repository.rootId,
        _SocialV2Repository.replyId,
      ]) {
        if (id == _SocialV2Repository.replyId) {
          await tapCommunityControl(
            tester,
            find.byKey(
              const Key(
                'community-comment-view-replies-${_SocialV2Repository.rootId}',
              ),
            ),
          );
          await tester.pumpAndSettle();
        }
        await tapCommunityControl(
          tester,
          find.byKey(Key('community-comment-actions-$id')),
        );
        await tester.pumpAndSettle();
        await tapCommunityControl(tester, find.text('Report'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            id == _SocialV2Repository.rootId
                ? 'Report comment'
                : 'Report reply',
          ),
          findsOneWidget,
        );
        expect(repository.reportedCommentIds.contains(id), isFalse);
        await tapCommunityControl(
          tester,
          find.byKey(const Key('community-report-reason-tap-harassment')),
        );
        await tapCommunityControl(
          tester,
          find.byKey(const Key('community-report-submit')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Your report is on file.'), findsWidgets);
        expect(find.text('Report sent for human review.'), findsNothing);
      }
      expect(repository.reportedCommentIds, [
        _SocialV2Repository.rootId,
        _SocialV2Repository.replyId,
      ]);
      expect(repository.commentReports, 2);
      expect(repository.submittedBodies, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
