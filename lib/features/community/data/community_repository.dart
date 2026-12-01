import '../../../app/environment/app_environment.dart';
import '../../../app/services/scoped_media_file_cache.dart';
import 'community_feed_cache.dart';
import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../ads/services/admob_qa_native_identity.dart';
import '../../nutrition/domain/barcode_identity.dart';
import '../activity_rewards/community_moderation_content_loader.dart';
import '../domain/community_attention.dart';
import '../domain/community_content_policy.dart';
import '../domain/community_composer_persistence.dart';
import '../domain/community_circles.dart';
import '../domain/community_feed_modes.dart';
import '../domain/community_models.dart';
import '../domain/community_polls.dart';
import '../domain/community_post_context.dart';
import '../domain/community_referral.dart';
import '../domain/community_reference_parity.dart';
import '../domain/community_rewards.dart';
import '../domain/community_review_snapshot.dart';
import '../domain/community_text_policy.dart';
import '../domain/community_text_limits.dart';
import '../../safety_moderation/domain/ai_coach_safety_report.dart';
import '../domain/community_topics.dart';
import '../services/community_post_image_picker.dart';
import '../services/community_owner_operation.dart';
import '../services/community_publish_operation_service.dart';
import 'community_post_cloud_store.dart';
import 'community_feed_repository_mixin.dart';
import 'community_social_repository_mixin.dart';

part 'community_repository_composer_persistence_mixin.dart';
part 'community_repository_connections_messaging_mixin.dart';
part 'community_message_delivery_validation.dart';
part 'community_message_deletion.dart';
part 'community_repository_discovery_mixin.dart';
part 'community_repository_profile_moderation_mixin.dart';
part 'community_repository_reference_parity_mixin.dart';
part 'community_repository_publishing_mixin.dart';
part 'community_repository_cached_feed.dart';
part 'community_repository_author_identity.dart';
part 'community_repository_circle_reports.dart';
part 'community_repository_review_v2.dart';
part 'community_repository_safety_review.dart';

/// The server kept an existing active report and did not add the new note.
class CommunityReportAlreadyPending implements Exception {
  const CommunityReportAlreadyPending();
}

class CommunityRepository
    with
        CommunitySocialRepositoryMixin,
        CommunityFeedRepositoryMixin,
        _CommunityReviewV2RepositoryMixin,
        _CommunitySafetyReviewRepositoryMixin,
        _CommunityComposerPersistenceRepositoryMixin,
        _CommunityDiscoveryRepositoryMixin,
        _CommunityProfileModerationRepositoryMixin,
        _CommunityReferenceParityRepositoryMixin,
        _CommunityPublishingRepositoryMixin,
        _CommunityConnectionsMessagingRepositoryMixin {
  CommunityRepository(
    this._client, {
    CommunityPostStoreContract? postStore,
    CommunityFeedCache? feedCache,
  })
    // Keep the public injection seam named `postStore` while its field stays private.
    // ignore: prefer_initializing_formals
    : _postStore = postStore,
       _feedCache = feedCache ?? CommunityFeedCache.instance;

  @override
  final SupabaseClient _client;
  final CommunityPostStoreContract? _postStore;
  final CommunityFeedCache _feedCache;

  @override
  SupabaseClient get communitySocialClient => _client;

  /// Sender-owned erasure and bounded RLS presence use the same owner fences
  /// as the existing message repository operations.
  Future<void> deleteMessageForEveryone(CommunityMessage message) =>
      _deleteMessageForEveryoneOwned(message);

  Future<Set<String>> loadVisibleConversationMessageIds(
    String peer,
    List<String> messageIds,
  ) => _loadVisibleConversationMessageIds(peer, messageIds);

  /// Server-authorized review enrichment; overridable by synthetic QA
  /// repositories without changing production moderator permissions.
  @override
  Future<List<CommunityPost>> hydrateModerationReviewContents(
    List<CommunityPost> posts,
  ) => CommunityModerationContentLoader.hydrate(
    client: communitySocialClient,
    posts: posts,
  );

  @override
  CommunityPostStoreContract get communityPostStore => _posts;

  @override
  bool get useServerRankedCommunityFeed =>
      _postStore == null && _client.auth.currentUser != null;

  @override
  bool get useServerThreadedCommunityComments =>
      _client.auth.currentUser != null;

  bool get useServerCommunityReferenceParity =>
      _client.auth.currentUser != null;

  @override
  bool get useServerIdempotentCommunityPublishing =>
      _postStore == null && _client.auth.currentUser != null;

  Future<bool> cancelPendingPublishOperation() => _runCommunityOwnerOperation(
    (_) => CommunityPublishOperationService(_client, _user.id).cancelPending(),
  );

  Future<T> runForCommunityOwner<T>(
    Future<T> Function() action, {
    required String ownerId,
    required bool Function() isCurrentOwner,
  }) => CommunityOwnerOperation.run(
    client: _client,
    ownerId: ownerId,
    readOwner: () => currentUserId,
    isCurrentOwner: isCurrentOwner,
    action: (_) => action(),
  );

  @override
  Future<T> _runCommunityOwnerOperation<T>(
    Future<T> Function(CommunityOwnerOperation operation) action,
  ) {
    String? readOwner() {
      try {
        return currentUserId;
      } on AuthException {
        return null;
      }
    }

    return CommunityOwnerOperation.run(
      client: _client,
      ownerId: readOwner(),
      readOwner: readOwner,
      action: action,
    );
  }

  @override
  Future<T> runCommunitySocialMutation<T>(Future<T> Function() mutation) =>
      _runCommunityMutation(mutation);

  @override
  Future<void> requireAcceptedCommunityPolicy() =>
      _requireAcceptedContentPolicy();

  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );
  static final RegExp _unsafeText = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');

  @override
  String get currentUserId => _user.id;

  @override
  User get _user {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Sign-in required');
    return user;
  }

  @override
  CommunityPostStoreContract get _posts =>
      _postStore ?? CommunityPostCloudStore(_client, _user);

  @override
  Future<void> _requireAcceptedContentPolicy() async {
    late final CommunityPolicyState state;
    try {
      // The production policy is a single canonical row. English is also the
      // repository's documented fallback when a localized row is unavailable.
      state = await loadCommunityPolicyState(localeCode: 'en');
    } on CommunityPolicyAccessException {
      rethrow;
    } on Object {
      throw const CommunityPolicyAccessException(
        failure: CommunityPolicyAccessFailure.verificationFailed,
      );
    }

    switch (state.status) {
      case CommunityPolicyStatus.unavailable:
        throw const CommunityPolicyAccessException(
          failure: CommunityPolicyAccessFailure.unavailable,
        );
      case CommunityPolicyStatus.acceptanceRequired:
        throw CommunityPolicyAccessException(
          failure: CommunityPolicyAccessFailure.acceptanceRequired,
          policyVersion: state.policy?.version,
        );
      case CommunityPolicyStatus.accepted:
        if (state.permitsCommunityPublishing) return;
        throw const CommunityPolicyAccessException(
          failure: CommunityPolicyAccessFailure.verificationFailed,
        );
    }
  }

  /// Performs the server-side membership and exact-policy-receipt assertion.
  ///
  /// This deliberately runs before an image store can send any bytes. The
  /// database INSERT guards repeat the checks to cover a state change between
  /// this preflight and the eventual post mutation.
  @override
  Future<void> assertCommunityPublishReady() => _runCommunityMutation(() async {
    await _client.rpc('bil_assert_community_publish_ready');
  });

  @override
  Future<Never> _rethrowPolicyStateAfterStorageFailure(
    StorageException error,
    StackTrace stackTrace,
  ) async {
    try {
      await assertCommunityPublishReady();
    } on CommunityPolicyAccessException catch (policyError, policyStackTrace) {
      Error.throwWithStackTrace(policyError, policyStackTrace);
    } on CommunityMembershipAccessException catch (
      membershipError,
      membershipStackTrace
    ) {
      Error.throwWithStackTrace(membershipError, membershipStackTrace);
    } on Object {
      // A diagnostic read failure must not replace the original Storage error.
    }
    Error.throwWithStackTrace(error, stackTrace);
  }

  @override
  Future<T> _runCommunityMutation<T>(Future<T> Function() mutation) async {
    try {
      CommunityOwnerOperation.checkCurrent();
      final result = await mutation();
      CommunityOwnerOperation.checkCurrent();
      return result;
    } on PostgrestException catch (error, stackTrace) {
      final message = error.message.toLowerCase();
      final policyFailure = switch (message) {
        'community_policy_unavailable' =>
          CommunityPolicyAccessFailure.unavailable,
        'community_policy_acceptance_required' =>
          CommunityPolicyAccessFailure.acceptanceRequired,
        _ => null,
      };
      if (policyFailure != null) {
        Error.throwWithStackTrace(
          CommunityPolicyAccessException(failure: policyFailure),
          stackTrace,
        );
      }
      final membershipFailure = switch (message) {
        'community_access_suspended' =>
          CommunityMembershipAccessFailure.suspended,
        'community_relationship_blocked' =>
          CommunityMembershipAccessFailure.relationshipBlocked,
        _ => null,
      };
      if (membershipFailure != null) {
        Error.throwWithStackTrace(
          CommunityMembershipAccessException(failure: membershipFailure),
          stackTrace,
        );
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> loadOpenModerationReports() async {
    final response = await _client.rpc('bil_list_open_community_reports');
    return (response as List).cast<Map<String, dynamic>>();
  }

  Future<List<AiCoachSafetyReport>> loadAiCoachSafetyReports() async {
    final response = await _client.rpc('bil_list_ai_coach_safety_reports_v1');
    if (response is! List) {
      throw const FormatException('invalid_ai_coach_safety_report_queue');
    }
    return response.map(AiCoachSafetyReport.fromJson).toList(growable: false);
  }

  Future<AiCoachSafetyReviewReceipt> reviewAiCoachSafetyReport({
    required String reportId,
    required String decision,
    required String operationId,
  }) async {
    final response = await _client.rpc(
      'bil_review_ai_coach_safety_report_v1',
      params: {
        'p_report_id': reportId,
        'p_decision': decision,
        'p_operation_id': operationId,
      },
    );
    return AiCoachSafetyReviewReceipt.fromJson(response);
  }

  Future<void> moderateReport({
    required String reportId,
    required String resolution,
    String action = 'none',
  }) => _client.rpc(
    'bil_moderate_community_report',
    params: {
      'p_report_id': reportId,
      'p_resolution': resolution,
      'p_action': action,
    },
  );

  Future<void> requestAccountDeletion({String? reason}) => _client.rpc(
    'bil_request_account_deletion',
    params: {'p_reason': reason?.trim()},
  );

  Future<void> markConversationRead(String otherUserId) async {
    await _client.rpc(
      'bil_mark_conversation_read',
      params: {'p_sender_id': otherUserId},
    );
  }

  Future<void> deletePost(String postId) async {
    await _posts.delete(postId);
    CommunityFeedCache.instance.invalidatePost(postId);
    await ScopedMediaFileCache.instance.invalidatePost(postId);
  }

  Future<CommunityFeedModeBatch> loadCommunityFeedCachedFirst({
    required CommunityFeedMode mode,
    required String locale,
    required bool Function() current,
    required void Function(CommunityFeedModeBatch) onRefresh,
    required void Function() onRefreshing,
    required void Function(Object) onRefreshError,
    int limit = 40,
  }) => _loadCommunityFeedCachedFirst(
    mode: mode,
    locale: locale,
    current: current,
    onRefresh: onRefresh,
    onRefreshing: onRefreshing,
    onRefreshError: onRefreshError,
    limit: limit,
  );

  Future<List<Map<String, dynamic>>> loadReviewableFoods() async {
    final response = await _client.rpc('bil_list_reviewable_products');
    return (response as List)
        .cast<Map<String, dynamic>>()
        .take(40)
        .toList(growable: false);
  }

  Future<void> reviewFood({
    required String submissionId,
    required String verdict,
    String? note,
  }) async {
    CommunityTextPolicy.enforceAll({CommunityTextSurface.peerReviewNote: note});
    await _client.from('bil_food_peer_reviews').upsert({
      'submission_id': submissionId,
      'reviewer_id': _user.id,
      'verdict': verdict,
      'note': note?.trim(),
    }, onConflict: 'submission_id,reviewer_id');
  }

  Future<void> finalizeFoodSubmission({
    required String submissionId,
    required String decision,
  }) async {
    await _client.rpc(
      'bil_finalize_food_submission',
      params: {'submission_id': submissionId, 'decision': decision},
    );
  }

  Future<void> submitFood(CommunityFoodDraft draft) async {
    if (!draft.servingGrams.isFinite ||
        draft.servingGrams <= 0 ||
        !draft.calories.isFinite ||
        draft.calories < 0 ||
        !draft.protein.isFinite ||
        draft.protein < 0 ||
        !draft.carbohydrate.isFinite ||
        draft.carbohydrate < 0 ||
        !draft.fat.isFinite ||
        draft.fat < 0) {
      throw const FormatException('Invalid community food values');
    }
    CommunityTextPolicy.enforce(
      draft.name,
      surface: CommunityTextSurface.foodName,
    );
    if (usesSharedFoodQa) {
      final barcode = draft.barcode?.trim();
      final country = draft.countryCode?.trim().toUpperCase();
      await _sharedFoodQaRpc(
        'bil_shared_food_submit_v1',
        params: {
          'p_request_id': draft.requestId ?? const Uuid().v4(),
          'p_food': {
            'name': draft.name.trim(),
            'serving_label': '${draft.servingGrams} g',
            'serving_grams': draft.servingGrams,
            'calories_kcal': draft.calories,
            'protein_g': draft.protein,
            'carbohydrate_g': draft.carbohydrate,
            'fat_g': draft.fat,
            if (barcode != null && barcode.isNotEmpty) 'barcode': barcode,
            if (country != null && country.isNotEmpty)
              'market_country': country,
          },
        },
      );
      return;
    }
    await _client.from('bil_community_food_submissions').insert({
      'contributor_id': _user.id,
      'canonical_name': draft.name.trim(),
      'localized_names': {'ar': draft.name.trim()},
      'serving_grams': draft.servingGrams,
      'calories_kcal': draft.calories,
      'protein_g': draft.protein,
      'carbohydrate_g': draft.carbohydrate,
      'fat_g': draft.fat,
      'barcode': draft.barcode,
      'country_code': draft.countryCode,
      'evidence_url': draft.evidenceUrl,
      'product_kind': 'food',
      'submission_source': 'user_submission',
      'submission_confidence': 'low',
      'status': 'pending',
    });
  }

  Future<void> submitProductReview(
    ProductReviewDraft draft,
  ) => _runCommunityOwnerOperation((operation) async {
    String? optional(String? value) {
      final normalized = value?.trim();
      return normalized == null || normalized.isEmpty ? null : normalized;
    }

    final brand = optional(draft.brand);
    final note = optional(draft.note);
    CommunityTextPolicy.enforceAll({
      CommunityTextSurface.foodName: draft.name,
      CommunityTextSurface.foodBrand: brand,
      CommunityTextSurface.foodReviewNote: note,
    });

    final contributorId = operation.ownerId;
    if (contributorId == null) {
      throw const AuthException('Product review requires an account');
    }
    String? correctionId;
    var barcode = draft.barcode.trim();
    var evidenceUrl = optional(draft.evidenceUrl);
    final country = optional(draft.countryCode)?.toUpperCase();
    final source = optional(draft.observedSource);
    if (draft.isLabelBackedCorrection) {
      final identity = BarcodeIdentity.parse(barcode);
      evidenceUrl = ProductReviewDraft.publicLabelUrl(evidenceUrl);
      if (!identity.isValid ||
          evidenceUrl == null ||
          source == null ||
          note == null) {
        throw ArgumentError(
          'A product correction needs a barcode, label and note',
        );
      }
      barcode = identity.digits;
      correctionId = const Uuid().v5(
        Namespace.url.value,
        jsonEncode([
          'bil:product-label-correction:v1',
          contributorId,
          barcode,
          draft.name.trim(),
          productKindWireValue(draft.kind),
          brand,
          country,
          evidenceUrl,
          note,
          source,
        ]),
      );
    }
    operation.check();
    final row = {
      'id': ?correctionId,
      'contributor_id': contributorId,
      'canonical_name': draft.name.trim(),
      'localized_names': <String, String>{},
      'barcode': barcode,
      'brand': brand,
      'product_kind': productKindWireValue(draft.kind),
      'country_code': country,
      'evidence_url': evidenceUrl,
      'review_note': note,
      'submission_source': 'user_submission',
      'submission_confidence': 'low',
      'observed_source': source,
      'observed_confidence': draft.observedConfidence == null
          ? null
          : productConfidenceWireValue(draft.observedConfidence!),
      'status': 'pending',
    };
    try {
      await _client.from('bil_community_food_submissions').insert(row);
      operation.check();
    } on PostgrestException catch (error) {
      if (correctionId == null || error.code != '23505') rethrow;
      // An identical retry may follow a response lost after insertion. Confirm
      // ownership without upserting or changing a moderator's review outcome.
      operation.check();
      final existing = await _client
          .from('bil_community_food_submissions')
          .select('id')
          .eq('id', correctionId)
          .eq('contributor_id', contributorId)
          .maybeSingle();
      operation.check();
      if (existing?['id'] != correctionId) rethrow;
    }
  });

  Future<List<Map<String, dynamic>>> loadMyFoodSubmissions() async {
    if (usesSharedFoodQa) {
      final rows =
          await _sharedFoodQaRpc(
                'bil_shared_food_history_v1',
                params: {'p_limit': 40},
              )
              as List<dynamic>;
      return [
        for (final row in rows.cast<Map<String, dynamic>>())
          {...row, 'canonical_name': row['name']},
      ];
    }
    return await _client
        .from('bil_community_food_submissions')
        .select()
        .eq('contributor_id', _user.id)
        .order('created_at', ascending: false);
  }

  bool get usesSharedFoodQa => const bool.fromEnvironment('BIL_SHARED_FOOD_QA');

  Future<bool> withdrawSharedFood(String id) async =>
      await _sharedFoodQaRpc(
        'bil_shared_food_withdraw_v1',
        params: {'p_id': id},
      ) ==
      true;

  Future<dynamic> _sharedFoodQaRpc(
    String function, {
    required Map<String, dynamic> params,
  }) => _runCommunityOwnerOperation((operation) async {
    final qa = AppEnvironment.adMobQa;
    if (!usesSharedFoodQa ||
        AppEnvironment.profile != EnvironmentProfile.testing ||
        !qa.enabled ||
        _client.rest.url != '${qa.approvedManagedOrigin}/rest/v1' ||
        !await verifyAdMobQaNativeIdentity()) {
      throw const FormatException('Shared food QA endpoint unavailable');
    }
    operation.check();
    if (operation.ownerId == null) {
      throw const AuthException('Shared food contributions require an account');
    }
    final result = await _client
        .rpc(function, params: params)
        .timeout(const Duration(seconds: 10));
    operation.check();
    return result;
  });

  Future<List<CommunityPostAuthorIdentity>> loadPostAuthorIdentities(
    List<String> userIds,
  ) => _readPostAuthorIdentities(userIds);

  Future<void> reportCircle({required String slug, required String reason}) =>
      _sendCircleReport(slug: slug, reason: reason);

  Future<void> report({
    required String targetKind,
    required String targetId,
    required String reason,
  }) => _runCommunityOwnerOperation((operation) async {
    final trimmed = reason.trim();
    if (!const {'post', 'profile', 'message', 'food'}.contains(targetKind) ||
        !_uuid.hasMatch(targetId) ||
        trimmed.runes.length < 3 ||
        trimmed.runes.length > 500 ||
        _unsafeText.hasMatch(trimmed)) {
      throw ArgumentError('Invalid Community report');
    }
    operation.check();
    final rows = await _client
        .from('bil_community_reports')
        .insert({
          'reporter_id': operation.ownerId,
          'target_kind': targetKind,
          'target_id': targetId,
          'reason': trimmed,
        })
        .select('id');
    operation.check();
    // The existing server guard returns NULL for an active duplicate. An HTTP
    // success alone therefore does not mean the new report/note was stored.
    if (rows.isEmpty) throw const CommunityReportAlreadyPending();
    if (rows.length != 1 ||
        rows.single['id'] is! String ||
        !_uuid.hasMatch(rows.single['id'] as String)) {
      throw const FormatException('Invalid Community report receipt');
    }
  });
}
