import 'package:supabase_flutter/supabase_flutter.dart';

import '../../community/services/community_owner_operation.dart';

final class CommunityPushQuietHours {
  const CommunityPushQuietHours._({
    required this.ownerId,
    required this.enabled,
    required this.startMinute,
    required this.endMinute,
    required this.revision,
  });

  static CommunityPushQuietHours _fromReceipt(Object? data, String ownerId) {
    if (data is! Map) {
      throw const FormatException('Invalid quiet hours receipt');
    }
    final enabled = data['enabled'];
    final start = data['start_minute'];
    final end = data['end_minute'];
    final revision = data['revision'];
    if (enabled is! bool ||
        start is! int ||
        end is! int ||
        revision is! int ||
        revision < 0 ||
        !valid(enabled, start, end)) {
      throw const FormatException('Invalid quiet hours receipt');
    }
    return CommunityPushQuietHours._(
      ownerId: ownerId,
      enabled: enabled,
      startMinute: start,
      endMinute: end,
      revision: revision,
    );
  }

  final String ownerId;
  final bool enabled;
  final int startMinute;
  final int endMinute;
  final int revision;

  static bool valid(bool enabled, int start, int end) =>
      start >= 0 &&
      start < 1440 &&
      end >= 0 &&
      end < 1440 &&
      (!enabled || start != end);
}

final class CommunityPushQuietHoursUnsupported implements Exception {
  const CommunityPushQuietHoursUnsupported();
}

/// Owner-bound server settings for Community phone alerts.
final class CommunityPushQuietHoursService {
  const CommunityPushQuietHoursService(this._client);

  final SupabaseClient _client;

  String? get currentOwner => _client.auth.currentUser?.id;

  Stream<String?> get ownerChanges => _client.auth.onAuthStateChange.map(
    (state) =>
        communityOwnerEventSession(state, _client.auth.currentSession)?.user.id,
  );

  Future<CommunityPushQuietHours> load() =>
      _read('bil_get_my_community_push_quiet_hours_v1');

  Future<CommunityPushQuietHours> save({
    required CommunityPushQuietHours previous,
    required bool enabled,
    required int startMinute,
    required int endMinute,
  }) async {
    if (!CommunityPushQuietHours.valid(enabled, startMinute, endMinute)) {
      throw ArgumentError('Invalid community quiet hours');
    }
    final receipt = await _read(
      'bil_set_my_community_push_quiet_hours_v1',
      expectedOwner: previous.ownerId,
      params: {
        'p_enabled': enabled,
        'p_start_minute': startMinute,
        'p_end_minute': endMinute,
        'p_expected_revision': previous.revision,
      },
    );
    final changed =
        previous.enabled != enabled ||
        previous.startMinute != startMinute ||
        previous.endMinute != endMinute;
    if (receipt.enabled != enabled ||
        receipt.startMinute != startMinute ||
        receipt.endMinute != endMinute ||
        receipt.revision != previous.revision + (changed ? 1 : 0)) {
      throw const FormatException('Quiet hours save was not acknowledged');
    }
    return receipt;
  }

  Future<CommunityPushQuietHours> _read(
    String rpc, {
    String? expectedOwner,
    Map<String, dynamic>? params,
  }) {
    final owner = currentOwner;
    if (owner == null || (expectedOwner != null && expectedOwner != owner)) {
      throw const CommunityOwnerOperationCancelled();
    }
    return CommunityOwnerOperation.run(
      client: _client,
      ownerId: owner,
      action: (operation) async {
        try {
          final response = await _client.rpc(rpc, params: params);
          operation.check();
          return CommunityPushQuietHours._fromReceipt(response, owner);
        } on PostgrestException catch (error) {
          operation.check();
          if (error.code == 'PGRST202' || error.code == '42883') {
            throw const CommunityPushQuietHoursUnsupported();
          }
          rethrow;
        }
      },
    );
  }
}
