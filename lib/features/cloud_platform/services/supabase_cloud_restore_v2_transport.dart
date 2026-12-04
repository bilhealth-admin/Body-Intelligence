import 'package:supabase_flutter/supabase_flutter.dart';
import '../../community/services/community_owner_operation.dart';
import 'cloud_custom_diary_slots_transport.dart';
import 'cloud_restore_v2_transport.dart';

final class SupabaseCloudRestoreV2Transport
    implements
        CloudRestoreV2Transport,
        CloudNutritionSidecarTransport,
        CloudCustomDiarySlotsTransport {
  const SupabaseCloudRestoreV2Transport(
    this.client, {
    this.ownerId,
    this.isCurrent,
  });
  final SupabaseClient client;
  final String? ownerId;
  final bool Function()? isCurrent;
  static const _nutritionSidecars = 'bil_sync_nutrition_sidecars_v1';
  static const _customDiarySlots = 'bil_sync_custom_diary_slots_v1';
  static const _customDiarySlotsProtocolLimits = {
    'max_batch_size': 100,
    'max_batch_bytes': 4194304,
    'max_page_size': 100,
    'max_record_bytes': 65536,
  };

  Future<Map<String, Object?>> _rpc(
    String name, [
    Map<String, Object?>? args,
  ]) => CommunityOwnerOperation.run(
    client: client,
    ownerId: ownerId ?? client.auth.currentUser?.id,
    isCurrentOwner: isCurrent,
    action: (_) async {
      final value = await client
          .rpc<Object?>(name, params: args ?? const {})
          .timeout(const Duration(seconds: 20));
      if (value is! Map) {
        throw const FormatException('Invalid restore response');
      }
      return Map<String, Object?>.from(value);
    },
  );

  @override
  Future<Map<String, Object?>> capabilities() =>
      _rpc('bil_cloud_restore_capabilities_v2');

  @override
  Future<Map<String, Object?>> consent() =>
      _rpc('bil_cloud_restore_consent_v2');

  @override
  Future<Map<String, Object?>> exchange({
    required String deviceId,
    required String scope,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
  }) => _rpc('bil_sync_records_v2', {
    'p_device_id': deviceId,
    'p_scope': scope,
    'p_cursor': cursor,
    'p_operations': operations,
    'p_limit': limit,
  });

  @override
  Future<Set<String>> nutritionSidecarKinds() async {
    final Map<String, Object?> capability;
    try {
      capability = await _rpc(_nutritionSidecars);
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' || error.code == '42883') return const {};
      rethrow;
    }
    final kinds = capability['record_kinds'];
    if (capability['protocol_version'] != 1 ||
        capability['scope'] != 'nutrition' ||
        capability['consent_policy_version'] != '1' ||
        kinds is! List ||
        kinds.any((kind) => kind is! String) ||
        !kinds.contains('food_label') ||
        !kinds.contains('meal_item_label')) {
      throw const FormatException('Invalid nutrition sidecar capability');
    }
    return kinds.cast<String>().toSet();
  }

  @override
  Future<Map<String, Object?>> exchangeNutritionSidecars({
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
  }) => _rpc(_nutritionSidecars, {
    'p_device_id': deviceId,
    'p_cursor': cursor,
    'p_operations': operations,
    'p_limit': limit,
  });

  @override
  Future<Map<String, Object?>> customDiarySlotsCapabilities() async {
    final Map<String, Object?> capability;
    try {
      capability = await _rpc(_customDiarySlots, {'p_key_id': null});
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' || error.code == '42883') return const {};
      rethrow;
    }
    final version = capability['protocol_version'];
    final kinds = capability['record_kinds'];
    if (version is! int ||
        version != 1 ||
        capability['scope'] != 'nutrition' ||
        capability['consent_policy_version'] != '1' ||
        kinds is! List ||
        kinds.any((kind) => kind is! String) ||
        kinds.toSet().length != kinds.length ||
        !kinds.contains('slot_layout') ||
        !kinds.contains('slot_meal')) {
      throw const FormatException('Invalid custom diary slots capability');
    }
    for (final entry in _customDiarySlotsProtocolLimits.entries) {
      final limit = capability[entry.key];
      if (limit is! int || limit < 1 || limit > entry.value) {
        throw const FormatException('Invalid custom diary slots capability');
      }
    }
    return capability;
  }

  @override
  Future<Map<String, Object?>> syncCustomDiarySlots({
    required String deviceId,
    required int cursor,
    required List<Map<String, Object?>> operations,
    required int limit,
    required String keyId,
  }) async {
    try {
      return await _rpc(_customDiarySlots, {
        'p_device_id': deviceId,
        'p_cursor': cursor,
        'p_operations': operations,
        'p_limit': limit,
        'p_key_id': keyId,
      });
    } on PostgrestException catch (error) {
      if (error.code == '42501' &&
          error.message == 'cloud_key_revision_mismatch') {
        throw const CloudCustomDiaryKeyMismatch();
      }
      rethrow;
    }
  }
}
