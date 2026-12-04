import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../community/services/community_owner_operation.dart';
import '../domain/community_deep_link.dart';
import 'community_push_service.dart';

/// Resolves a provider tap to its recipient-owned destination. The original
/// notification's deep link is deliberately absent from this interface.
final class CommunityPushTapAuthority {
  CommunityPushTapAuthority(this.client, {PushTokenProvider? tokenProvider})
    : _tokenProvider = tokenProvider ?? const NativePushTokenProvider();

  final SupabaseClient client;
  final PushTokenProvider _tokenProvider;
  int _generation = 0;

  Future<void> open({
    required String outboxId,
    required String owner,
    required bool Function() visitIsCurrent,
    required void Function(String route) navigate,
    required void Function() onUnavailable,
  }) async {
    if (!CommunityDeepLink.isContentId(outboxId)) return;
    final generation = ++_generation;
    try {
      await CommunityOwnerOperation.run<void>(
        client: client,
        ownerId: owner,
        isCurrentOwner: () => generation == _generation && visitIsCurrent(),
        action: (operation) async {
          String? route;
          try {
            route = await _resolve(outboxId, operation);
          } on CommunityOwnerOperationCancelled {
            rethrow;
          } on Object {
            // Denial, expiry, and delivery infrastructure errors have the
            // same local outcome. Never expose private lookup details.
          }
          operation.check();
          if (route == null) {
            onUnavailable();
          } else {
            navigate(route);
          }
        },
      );
    } on Object {
      // A cancelled or retired account must not navigate or show feedback.
    }
  }

  Future<String?> _resolve(
    String outboxId,
    CommunityOwnerOperation operation,
  ) async {
    final token = await _tokenProvider.existingPermissionToken().timeout(
      const Duration(seconds: 10),
    );
    operation.check();
    if (token == null || token.isEmpty) return null;
    // Registration hashes this same string on the server. Never send,
    // log or normalize the token in the notification lookup.
    final digest = sha256.convert(utf8.encode(token)).toString();
    final result = await client
        .rpc<Object?>(
          'bil_resolve_my_community_push_tap_v1',
          params: {
            'p_outbox_id': outboxId.toLowerCase(),
            'p_device_token_fingerprint': digest,
          },
        )
        .timeout(const Duration(seconds: 10));
    return result is String ? _verifiedRoute(result) : null;
  }

  static String? _verifiedRoute(String value) {
    if (value.length > 512) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'bil' ||
        uri.host != 'community' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasFragment) {
      return null;
    }
    final segments = uri.pathSegments;
    if (segments.length == 2 && segments.first == 'post') {
      final id = segments[1];
      return !uri.hasQuery &&
              CommunityDeepLink.isContentId(id) &&
              value == 'bil://community/post/$id'
          ? '/community/post/${id.toLowerCase()}'
          : null;
    }
    final route = CommunityDeepLink.routeFor(uri);
    if (route == null) return null;
    if (route.startsWith('/community/content/')) return route;
    if (value != 'bil:/$route') return null;
    return const {
              '/community',
              '/community/connections',
              '/community/messages',
              '/community/notifications',
            }.contains(route) ||
            route.startsWith('/community/chat/')
        ? route
        : null;
  }
}
