import 'package:body_intelligence_log/features/community/domain/community_attention.dart';
import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/community/data/community_repository.dart';
import 'package:body_intelligence_log/features/community/domain/community_content_policy.dart';
import 'package:body_intelligence_log/features/community/domain/community_feed_modes.dart';
import 'package:body_intelligence_log/features/community/domain/community_models.dart';
import 'package:body_intelligence_log/features/community/domain/community_text_policy.dart';
import 'package:body_intelligence_log/features/community/presentation/community_connections_page.dart';
import 'package:body_intelligence_log/features/community/presentation/community_messages_page.dart';
import 'package:body_intelligence_log/features/community/presentation/community_hub_page.dart';
import 'package:body_intelligence_log/features/community/presentation/community_people_page.dart';
import 'package:body_intelligence_log/features/community/presentation/community_notifications_page.dart';
import 'package:body_intelligence_log/features/community/presentation/community_profile_page.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _acceptedPolicy = CommunityContentPolicy.fromJson({
  'version': 'community-policy-v1',
  'locale_code': 'en',
  'document_url': 'https://www.bilhealth.com/community-guidelines',
  'effective_at': '2026-09-08T00:00:00Z',
});

final class _CommunityInteractionRepository extends CommunityRepository {
  _CommunityInteractionRepository()
    : super(
        SupabaseClient(
          'https://interaction.invalid',
          'interaction-anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      ) {
    conversationChanges = StreamController<void>.broadcast(
      onCancel: () => conversationSubscriptionCancelled = true,
    );
  }

  static const currentId = '11111111-1111-4111-8111-111111111111';
  static const otherId = '22222222-2222-4222-8222-222222222222';
  static const friendshipId = '33333333-3333-4333-8333-333333333333';
  String friendshipStatus = 'pending';
  bool hasFriendship = true;
  int responseCalls = 0;
  int profileSaves = 0;
  int profilePrivacySaves = 0;
  int profileLoads = 0;
  int loadFailuresRemaining = 0;
  bool failDeletion = false;
  int deletionRequests = 0;
  int friendRequests = 0;
  int searchCalls = 0;
  int searchFailuresRemaining = 0;
  int updatesFailuresRemaining = 0;
  int attentionLoadCalls = 0;
  bool inboxRead = false;
  bool hasInbox = true;
  int inboxLoadCalls = 0;
  final StreamController<void> inboxChanges =
      StreamController<void>.broadcast();
  int conversationVersion = 0;
  int conversationLoadCalls = 0;
  int conversationReadCalls = 0;
  final confirmedMessageReads = <String>{};
  bool conversationSubscriptionCancelled = false;
  late final StreamController<void> conversationChanges;
  bool failPublish = false;
  bool policyRejectPublish = false;
  bool ownFeedPost = false;
  int publishCalls = 0;
  int deletePostCalls = 0;
  int reportCalls = 0;
  String? reportedTargetKind;
  String? reportedTargetId;
  int foodSubmissionCalls = 0;
  CommunityFoodDraft? submittedFood;
  bool failFoodSubmission = false;
  int sentMessageCalls = 0;
  String? sentMessageBody;

  @override
  String get currentUserId => currentId;

  @override
  Future<CommunityPolicyState> loadCommunityPolicyState({
    required String localeCode,
  }) async => CommunityPolicyState.accepted(
    _acceptedPolicy,
    acceptedVersion: _acceptedPolicy.version,
  );

  @override
  Future<CommunityAttention> loadAttention() async {
    attentionLoadCalls++;
    final friends = await loadFriendshipsWithProfiles();
    final messages = await loadInboxMessages();
    return CommunityAttention(
      unreadMessages: messages.where((m) => m['read_at'] == null).length,
      incomingRequests: friends.where((f) => f['status'] == 'pending').length,
    );
  }

  @override
  Future<List<CommunityNotification>> loadCommunityNotifications({
    DateTime? before,
    String? beforeId,
    List<CommunityNotificationKind>? kinds,
    int limit = 30,
  }) async => const <CommunityNotification>[];

  @override
  Future<List<Map<String, dynamic>>> loadFriendshipsWithProfiles() async {
    if (!hasFriendship) return [];
    if (updatesFailuresRemaining > 0) {
      updatesFailuresRemaining--;
      throw StateError('injected updates failure');
    }
    return [
      {
        'id': friendshipId,
        'requester_id': otherId,
        'addressee_id': currentId,
        'other_user_id': otherId,
        'status': friendshipStatus,
        'profile': {'display_name': 'BIL QA Partner', 'avatar_url': null},
      },
    ];
  }

  @override
  Future<void> respondToFriendship(String id, {required bool accept}) async {
    responseCalls++;
    friendshipStatus = accept ? 'accepted' : 'declined';
  }

  @override
  Future<CommunityProfile?> loadMyProfile() async {
    profileLoads++;
    if (loadFailuresRemaining > 0) {
      loadFailuresRemaining--;
      throw StateError('injected profile load failure');
    }
    return const CommunityProfile(
      userId: currentId,
      displayName: 'BIL QA Member',
      localeCode: 'en',
      discoverable: true,
      bio: 'Non-personal test profile',
    );
  }

  @override
  Future<CommunityProfileOverview> loadProfileOverview(String userId) async {
    expect(userId, currentId);
    return CommunityProfileOverview.fromProfile((await loadMyProfile())!);
  }

  @override
  Future<CommunityPublicCode> loadPublicCode() async =>
      CommunityPublicCode.fromJson({
        'code': '0123456789abcdef0123456789abcdef',
        'uri': 'bil://community/member/0123456789abcdef0123456789abcdef',
        'handle': 'bil_qa_member',
      });

  @override
  Future<CommunityFeedBatch> loadProfilePosts({
    required String userId,
    DateTime? before,
    String? beforeId,
    int limit = 24,
  }) async {
    expect(userId, currentId);
    return CommunityFeedBatch(
      posts: (await loadFeed(
        limit: limit,
      )).where((post) => post.authorId == userId).toList(growable: false),
      hasMore: false,
    );
  }

  @override
  Future<CommunitySocialIdentity> loadSocialIdentity() async =>
      const CommunitySocialIdentity(
        handle: 'bil_qa_member',
        chosen: true,
        discoverable: true,
      );

  @override
  Future<void> saveMyProfile({
    required String displayName,
    required String localeCode,
    required bool discoverable,
    String? bio,
    CommunityProfileVisibility visibility = CommunityProfileVisibility.friends,
    bool allowFriendRequests = true,
    bool allowFollows = false,
    CommunityMessagePermission allowMessagesFrom =
        CommunityMessagePermission.friends,
  }) async {
    profileSaves++;
  }

  @override
  Future<void> saveMyProfilePrivacy({
    String? countryCode,
    required bool showFollowers,
    required bool showFollowing,
    required bool showFriends,
    required bool showPosts,
    required bool showMembershipTier,
  }) async {
    profilePrivacySaves++;
  }

  @override
  Future<void> requestAccountDeletion({String? reason}) async {
    deletionRequests++;
    if (failDeletion) {
      throw StateError('injected deletion failure');
    }
  }

  @override
  Future<List<Map<String, dynamic>>> searchProfiles(String query) async {
    searchCalls++;
    if (searchFailuresRemaining > 0) {
      searchFailuresRemaining--;
      throw StateError('injected search failure');
    }
    return [
      {
        'user_id': otherId,
        'handle': 'bil_qa_partner',
        'display_name': 'BIL QA Partner',
        'avatar_url': null,
      },
    ];
  }

  @override
  Future<CommunityFriendRequestStatus> requestFriend(String addresseeId) async {
    expect(addresseeId, otherId);
    friendRequests++;
    return CommunityFriendRequestStatus.pending;
  }

  @override
  Future<List<CommunityPost>> loadFeed({int limit = 40}) async => [
    CommunityPost(
      id: '66666666-6666-4666-8666-666666666666',
      authorId: ownFeedPost ? currentId : otherId,
      authorName: ownFeedPost ? 'BIL QA Member' : 'BIL QA Partner',
      body: 'Non-personal test post',
      createdAt: DateTime.utc(2026, 8, 15),
    ),
  ];

  @override
  Future<CommunityFeedModeBatch> loadCommunityFeedMode({
    required CommunityFeedMode mode,
    int? beforePriority,
    DateTime? before,
    String? beforeId,
    int limit = 30,
  }) async {
    final posts = await loadFeed(limit: limit);
    final refs = posts
        .map(
          (post) => CommunityFeedReference(
            postId: post.id,
            createdAt: post.createdAt,
            priority: 0,
            reasons: const [],
          ),
        )
        .toList(growable: false);
    final cursor = refs.isEmpty ? null : refs.last;
    return CommunityFeedModeBatch(
      posts: posts,
      references: refs,
      hasMore: false,
      nextPriority: cursor?.priority,
      nextBefore: cursor?.createdAt,
      nextBeforeId: cursor?.postId,
    );
  }

  @override
  Future<void> publishPost(String body) async {
    publishCalls++;
    if (policyRejectPublish) {
      throw const CommunityTextPolicyException(
        surface: CommunityTextSurface.post,
        kind: CommunityTextViolationKind.email,
      );
    }
    if (failPublish) throw StateError('injected publish failure');
  }

  @override
  Future<void> deletePost(String postId) async {
    deletePostCalls++;
  }

  @override
  Future<void> report({
    required String targetKind,
    required String targetId,
    required String reason,
  }) async {
    reportCalls++;
    reportedTargetKind = targetKind;
    reportedTargetId = targetId;
  }

  @override
  Future<List<Map<String, dynamic>>> loadMyFoodSubmissions() async => const [];

  @override
  Future<void> submitFood(CommunityFoodDraft draft) async {
    foodSubmissionCalls++;
    submittedFood = draft;
    if (failFoodSubmission) {
      throw StateError('injected food submission failure');
    }
  }

  Map<String, dynamic> _message(bool incoming) => {
    'id': incoming
        ? '44444444-4444-4444-8444-444444444444'
        : '55555555-5555-4555-8555-555555555555',
    'sender_id': incoming ? otherId : currentId,
    'recipient_id': incoming ? currentId : otherId,
    'body': incoming
        ? '[BIL-SUBJECT]Inbox subject\nInbox body'
        : '[BIL-SUBJECT]Sent subject\nSent body',
    'created_at': DateTime.utc(2026, 8, 15).toIso8601String(),
    'read_at': incoming && !inboxRead
        ? null
        : DateTime.utc(2026, 8, 15, 9).toIso8601String(),
    'profile': {'display_name': 'BIL QA Partner', 'avatar_url': null},
  };

  @override
  Future<List<Map<String, dynamic>>> loadInboxMessages() async {
    inboxLoadCalls++;
    return hasInbox ? [_message(true)] : const [];
  }

  @override
  Stream<void> watchInboxChanges() => inboxChanges.stream;

  @override
  Future<List<CommunityMessage>> loadMessages(String otherUserId) async {
    expect(otherUserId, otherId);
    conversationLoadCalls++;
    return [
      CommunityMessage(
        id: '77777777-7777-4777-8777-777777777777',
        senderId: currentId,
        recipientId: otherId,
        body: 'Initial chat message',
        createdAt: DateTime.utc(2026, 8, 15, 10),
      ),
      if (conversationVersion >= 1)
        CommunityMessage(
          id: '88888888-8888-4888-8888-888888888888',
          senderId: otherId,
          recipientId: currentId,
          body: 'Incoming realtime message',
          createdAt: DateTime.utc(2026, 8, 15, 10, 1),
        ),
      if (conversationVersion >= 2)
        CommunityMessage(
          id: '99999999-9999-4999-8999-999999999999',
          senderId: currentId,
          recipientId: otherId,
          body: 'Outgoing realtime message',
          createdAt: DateTime.utc(2026, 8, 15, 10, 2),
          readAt: DateTime.utc(2026, 8, 15, 10, 3),
        ),
    ];
  }

  @override
  Future<int> markVisibleMessagesRead(List<String> ids) async {
    conversationReadCalls++;
    confirmedMessageReads.addAll(ids);
    return ids.length;
  }

  @override
  Future<Set<String>> loadReadMessageIds(String peer, List<String> ids) async =>
      confirmedMessageReads.intersection(ids.toSet());

  @override
  Future<void> sendMessageOperation(
    String recipientId,
    String body, {
    required String requestId,
  }) => sendMessage(recipientId, body);

  @override
  Future<void> sendMessage(String recipientId, String body) async {
    expect(recipientId, otherId);
    sentMessageCalls++;
    sentMessageBody = body;
  }

  @override
  Stream<void> watchConversationChanges(String otherUserId) {
    expect(otherUserId, otherId);
    return conversationChanges.stream;
  }

  @override
  Future<List<Map<String, dynamic>>> loadSentMessages() async => [
    _message(false),
  ];
}

Widget _app(Widget home) => ProviderScope(
  overrides: [
    verifiedSubscriptionStateProvider.overrideWithValue(
      AsyncData(FreePlan.createState()),
    ),
  ],
  child: MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: home,
  ),
);

void main() {
  testWidgets(
    'Free member accepts a request and reloads the authoritative All tab',
    (tester) async {
      final repository = _CommunityInteractionRepository();
      await tester.pumpWidget(
        _app(CommunityConnectionsPage(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Accept'));
      await tester.pumpAndSettle();
      expect(repository.responseCalls, 1);
      expect(repository.friendshipStatus, 'accepted');
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('Friend'), findsOneWidget);
    },
  );

  testWidgets('accepted connection exposes a working report-user action', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()
      ..friendshipStatus = 'accepted';
    await tester.pumpWidget(
      _app(CommunityConnectionsPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report member'));
    await tester.pumpAndSettle();
    expect(repository.reportCalls, 0);
    await tester.tap(find.byKey(const Key('community-report-reason-tap-spam')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('community-report-submit')),
    );
    await tester.tap(find.byKey(const Key('community-report-submit')));
    await tester.pumpAndSettle();
    expect(repository.reportCalls, 1);
    expect(repository.reportedTargetKind, 'profile');
    expect(
      repository.reportedTargetId,
      _CommunityInteractionRepository.otherId,
    );
    expect(find.text('Report sent to moderation.'), findsOneWidget);
  });

  testWidgets('profile save is dispatched once from the authenticated editor', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository();
    await tester.pumpWidget(_app(CommunityProfilePage(repository: repository)));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('community-profile-save'));
    await tester.scrollUntilVisible(
      save,
      480,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.profileSaves, 1);
    expect(repository.profilePrivacySaves, 1);
    expect(find.text('Community profile saved.'), findsOneWidget);
  });

  testWidgets('profile load failure exposes Retry and recovers', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()
      ..loadFailuresRemaining = 1;
    await tester.pumpWidget(_app(CommunityProfilePage(repository: repository)));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load your community profile safely.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repository.profileLoads, 2);
    expect(find.text('BIL QA Member'), findsOneWidget);
  });

  testWidgets('deletion failure is explained and editor remains available', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()..failDeletion = true;
    await tester.pumpWidget(_app(CommunityProfilePage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -1400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete account and data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request deletion'));
    await tester.pumpAndSettle();
    expect(repository.deletionRequests, 1);
    expect(
      find.text('Could not request account deletion. Try again.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('community-profile-save')), findsOneWidget);
  });

  testWidgets(
    'messages exposes distinct repository-backed inbox and sent tabs',
    (tester) async {
      final repository = _CommunityInteractionRepository();
      await tester.pumpWidget(
        _app(CommunityMessagesPage(repository: repository)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Inbox subject'), findsOneWidget);
      await tester.tap(find.text('Sent'));
      await tester.pumpAndSettle();
      expect(find.text('Sent subject'), findsOneWidget);
      expect(find.text('Inbox subject'), findsNothing);
    },
  );

  testWidgets('empty inbox supports pull to refresh', (tester) async {
    final repository = _CommunityInteractionRepository()..hasInbox = false;
    await tester.pumpWidget(
      _app(CommunityMessagesPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('No messages'), findsOneWidget);
    expect(repository.inboxLoadCalls, 1);

    await tester.drag(find.text('No messages'), const Offset(0, 320));
    await tester.pumpAndSettle();

    expect(repository.inboxLoadCalls, 2);
  });

  testWidgets('inbox reloads when a realtime change arrives', (tester) async {
    final repository = _CommunityInteractionRepository()..hasInbox = false;
    await tester.pumpWidget(
      _app(CommunityMessagesPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('No messages'), findsOneWidget);

    repository.hasInbox = true;
    repository.inboxChanges.add(null);
    await tester.pumpAndSettle();

    expect(repository.inboxLoadCalls, 2);
    expect(find.text('Inbox subject'), findsOneWidget);
  });

  testWidgets('open chat reloads for realtime changes in both directions', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository();
    await tester.pumpWidget(
      _app(
        CommunityChatPage(
          userId: _CommunityInteractionRepository.otherId,
          displayName: 'BIL QA Partner',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Initial chat message'), findsOneWidget);
    expect(repository.conversationLoadCalls, 1);

    repository.conversationVersion = 1;
    repository.conversationChanges.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Incoming realtime message'), findsOneWidget);

    repository.conversationVersion = 2;
    repository.conversationChanges.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Outgoing realtime message'), findsOneWidget);
    expect(repository.conversationLoadCalls, 3);
    expect(
      find.text('Incoming realtime message').hitTestable(),
      findsOneWidget,
    );
    // Fetch is not read: complete the real foreground dwell before checking
    // the unchanged single incoming-message acknowledgement assertion.
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(
      repository.conversationReadCalls,
      1,
    ); // Only the visible incoming message.

    await tester.pumpWidget(_app(const SizedBox()));
    await tester.pump();
    expect(repository.conversationSubscriptionCancelled, isTrue);
  });

  testWidgets('Free member search dispatches one friend request', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()..hasFriendship = false;
    await tester.pumpWidget(_app(CommunityPeoplePage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('community-people-search')),
      'BIL QA',
    );
    await tester.pumpAndSettle();
    final handle = tester.widget<Text>(find.text('@bil_qa_partner'));
    expect(handle.softWrap, isFalse);
    expect(handle.maxLines, 1);
    expect(handle.overflow, TextOverflow.ellipsis);
    await tester.tap(find.byTooltip('Send request'));
    await tester.pumpAndSettle();
    expect(repository.friendRequests, 1);
    expect(find.text('Request sent.'), findsOneWidget);
    expect(find.byTooltip('Pending'), findsOneWidget);
    expect(find.byTooltip('Send request'), findsNothing);
  });

  testWidgets('people search failure retries the same query', (tester) async {
    final repository = _CommunityInteractionRepository()
      ..searchFailuresRemaining = 1;
    await tester.pumpWidget(_app(CommunityPeoplePage(repository: repository)));
    await tester.pumpAndSettle();
    expect(
      find.text('Search is unavailable right now. Try again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repository.searchCalls, 2);
    expect(find.text('BIL QA Partner'), findsOneWidget);
  });

  testWidgets('community updates derive requests and unread messages', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository();
    await tester.pumpWidget(
      _app(CommunityNotificationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Friend requests'), findsOneWidget);
    expect(find.text('Unread messages'), findsOneWidget);
    expect(repository.attentionLoadCalls, 1);
    expect(
      tester
          .widget<Text>(
            find.byKey(const Key('community-attention-requests-count')),
          )
          .data,
      '1',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const Key('community-attention-messages-count')),
          )
          .data,
      '1',
    );
    expect(find.text('You are all caught up'), findsNothing);
    expect(repository.responseCalls, 0);
    expect(repository.friendshipStatus, 'pending');
    expect(repository.inboxRead, isFalse);
  });

  testWidgets('community updates failure exposes working Retry', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()
      ..updatesFailuresRemaining = 1;
    await tester.pumpWidget(
      _app(CommunityNotificationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Notifications are unavailable'), findsOneWidget);
    expect(repository.attentionLoadCalls, 1);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repository.attentionLoadCalls, 2);
    expect(find.text('Friend requests'), findsOneWidget);
    expect(find.text('Unread messages'), findsOneWidget);
    expect(find.text('Notifications are unavailable'), findsNothing);
    expect(repository.friendshipStatus, 'pending');
    expect(repository.inboxRead, isFalse);
  });

  testWidgets('community updates reload after returning from requests', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()..inboxRead = true;
    final router = GoRouter(
      initialLocation: '/community/notifications',
      routes: [
        GoRoute(
          path: '/community/notifications',
          builder: (_, _) => CommunityNotificationsPage(repository: repository),
        ),
        GoRoute(
          path: '/community/connections',
          builder: (context, _) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {
                  repository.friendshipStatus = 'accepted';
                  context.pop();
                },
                child: const Text('Accept fixture request'),
              ),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Friend requests'), findsOneWidget);
    expect(repository.attentionLoadCalls, 1);
    expect(repository.friendshipStatus, 'pending');
    await tester.tap(find.text('Friend requests'));
    await tester.pumpAndSettle();
    expect(repository.friendshipStatus, 'pending');
    expect(repository.responseCalls, 0);
    await tester.tap(find.text('Accept fixture request'));
    await tester.pumpAndSettle();
    expect(repository.attentionLoadCalls, 2);
    expect(repository.friendshipStatus, 'accepted');
    expect(find.text('Friend requests'), findsNothing);
    expect(find.text('Unread messages'), findsNothing);
    expect(find.text('You are all caught up'), findsOneWidget);
  });

  testWidgets(
    'unread summary refreshes after messages without accepting requests',
    (tester) async {
      final repository = _CommunityInteractionRepository();
      final router = GoRouter(
        initialLocation: '/community/notifications',
        routes: [
          GoRoute(
            path: '/community/notifications',
            builder: (_, _) =>
                CommunityNotificationsPage(repository: repository),
          ),
          GoRoute(
            path: '/community/messages',
            builder: (context, _) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    repository.inboxRead = true;
                    context.pop();
                  },
                  child: const Text('Read fixture message and return'),
                ),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unread messages'));
      await tester.pumpAndSettle();
      expect(repository.inboxRead, isFalse);
      expect(repository.friendshipStatus, 'pending');
      expect(repository.responseCalls, 0);
      await tester.tap(find.text('Read fixture message and return'));
      await tester.pumpAndSettle();
      expect(repository.attentionLoadCalls, 2);
      expect(find.text('Unread messages'), findsNothing);
      expect(find.text('Friend requests'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('community-attention-requests-count')),
            )
            .data,
        '1',
      );
      expect(find.text('You are all caught up'), findsNothing);
      expect(repository.friendshipStatus, 'pending');
      expect(repository.responseCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'community settings opens the member page and its profile edit route',
    (tester) async {
      final repository = _CommunityInteractionRepository();
      final router = GoRouter(
        initialLocation: '/community',
        routes: [
          GoRoute(
            path: '/community',
            builder: (_, _) => CommunityHubPage(repository: repository),
          ),
          GoRoute(
            path: '/community/profile',
            builder: (_, _) =>
                const Scaffold(body: Text('Profile destination')),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('community-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('community-nav-account')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('community-edit-profile')));
      await tester.pumpAndSettle();
      expect(find.text('Profile destination'), findsOneWidget);
    },
  );

  testWidgets(
    'empty community composer blocks publish with inline validation',
    (tester) async {
      final repository = _CommunityInteractionRepository();
      await tester.pumpWidget(_app(CommunityHubPage(repository: repository)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('community-create-post')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('community-post-publish')));
      await tester.pumpAndSettle();

      expect(repository.publishCalls, 0);
      expect(find.text('Write your post before publishing.'), findsOneWidget);
      expect(find.text('Complete all required values.'), findsNothing);
      expect(find.text('أكمل القيم المطلوبة.'), findsNothing);
    },
  );

  testWidgets('community food submission accepts Arabic digits and succeeds', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository();
    await tester.pumpWidget(_app(CommunityHubPage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('community-nav-foods')),
      160,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('community-navigation-sheet')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-nav-foods')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit food'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('community-food-input-name')),
      'خبز',
    );
    await tester.enterText(
      find.byKey(const Key('community-food-input-serving')),
      '١٠٠',
    );
    await tester.enterText(
      find.byKey(const Key('community-food-input-calories')),
      '٢٥٠',
    );
    await tester.enterText(
      find.byKey(const Key('community-food-input-protein')),
      '١٠',
    );
    await tester.enterText(
      find.byKey(const Key('community-food-input-carbohydrate')),
      '٤٠',
    );
    await tester.enterText(
      find.byKey(const Key('community-food-input-fat')),
      '٥',
    );
    await tester.ensureVisible(find.byKey(const Key('community-food-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-food-submit')));
    await tester.pumpAndSettle();

    expect(repository.foodSubmissionCalls, 1);
    expect(repository.submittedFood?.servingGrams, 100);
    expect(repository.submittedFood?.calories, 250);
    expect(
      find.text('Food submitted. You can follow its review here.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('community-food-submit')), findsNothing);
  });

  testWidgets('community food submission failure keeps the form open', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()
      ..failFoodSubmission = true;
    await tester.pumpWidget(_app(CommunityHubPage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('community-nav-foods')),
      160,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('community-navigation-sheet')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-nav-foods')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit food'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('community-food-input-name')),
      'خبز',
    );
    for (final entry in const {
      'community-food-input-serving': '100',
      'community-food-input-calories': '250',
      'community-food-input-protein': '10',
      'community-food-input-carbohydrate': '40',
      'community-food-input-fat': '5',
    }.entries) {
      await tester.enterText(find.byKey(Key(entry.key)), entry.value);
    }
    await tester.ensureVisible(find.byKey(const Key('community-food-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-food-submit')));
    await tester.pumpAndSettle();

    expect(repository.foodSubmissionCalls, 1);
    expect(find.byKey(const Key('community-food-submit')), findsOneWidget);
    expect(
      find.byKey(const Key('community-food-submit-error')),
      findsOneWidget,
    );
    expect(
      find.text(
        'Submission could not be confirmed. Your values are kept. '
        'Check your submissions before retrying.',
      ),
      findsOneWidget,
    );
    expect(find.text('خبز'), findsOneWidget);
  });

  testWidgets('friend chat sends the visible composer text', (tester) async {
    final repository = _CommunityInteractionRepository();
    await tester.pumpWidget(
      _app(
        CommunityChatPage(
          userId: _CommunityInteractionRepository.otherId,
          displayName: 'BIL QA Partner',
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'رسالة واضحة');
    await tester.tap(find.byKey(const Key('community-chat-send')));
    await tester.pumpAndSettle();

    expect(repository.sentMessageCalls, 1);
    expect(repository.sentMessageBody, 'رسالة واضحة');
  });

  testWidgets('feed publish failure retains draft for retry', (tester) async {
    final repository = _CommunityInteractionRepository()..failPublish = true;
    await tester.pumpWidget(_app(CommunityHubPage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-create-post')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('community-post-composer')),
      'Draft kept for retry',
    );
    await tester.tap(find.byKey(const Key('community-post-publish')));
    await tester.pumpAndSettle();
    expect(repository.publishCalls, 1);
    expect(find.text('Draft kept for retry'), findsOneWidget);
    expect(
      find.text('Could not publish now. Your text is kept so you can retry.'),
      findsOneWidget,
    );
  });

  testWidgets('feed policy rejection is localized and retains the draft', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()
      ..policyRejectPublish = true;
    await tester.pumpWidget(_app(CommunityHubPage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('community-create-post')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('community-post-composer')),
      'Contact me at person@example.com',
    );
    await tester.tap(find.byKey(const Key('community-post-publish')));
    await tester.pumpAndSettle();

    expect(repository.publishCalls, 1);
    expect(find.text('Contact me at person@example.com'), findsOneWidget);
    expect(
      find.text(CommunityTextPolicy.localizedMessages['en']!),
      findsOneWidget,
    );
  });

  testWidgets('feed owner deletion requires confirmation and dispatches once', (
    tester,
  ) async {
    final repository = _CommunityInteractionRepository()..ownFeedPost = true;
    await tester.pumpWidget(_app(CommunityHubPage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const Key(
          'community-post-actions-66666666-6666-4666-8666-666666666666',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete post?'), findsOneWidget);
    expect(repository.deletePostCalls, 0);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(repository.deletePostCalls, 1);
  });
}
