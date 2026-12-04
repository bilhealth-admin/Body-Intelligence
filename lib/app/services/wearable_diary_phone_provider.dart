import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/database/database_provider.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../features/commerce/providers/commerce_providers.dart';
import '../../features/daily_log/domain/diary_day_policy.dart';
import '../../features/daily_log/providers/daily_log_provider.dart';
import '../../features/daily_log/providers/diary_day_policy_provider.dart';
import '../../features/global_platform/wearables/diary/wearable_diary_phone.dart';
import '../../features/global_platform/wearables/diary/wearable_diary_protocol.dart';
import '../environment/app_environment.dart';

final wearableDiaryPhoneProvider = Provider<WearableDiaryPhone>((ref) {
  final phone = WearableDiaryPhone(
    () => _sessionVisit(_auth()?.currentSession),
    () => ref.read(databaseProvider),
    (database) async {
      final stored = await PreferencesRepository(
        database,
      ).get(diaryDayPolicyPreferenceKey);
      if (stored == null) return const DiaryDayPolicy.calendar();
      final zoneData = await ref.read(diaryDayTimeZonesProvider.future);
      return DiaryDayPolicy.decode(stored, locationForId: zoneData.get);
    },
    visitChanges: _auth()?.onAuthStateChange.map(
      (event) => _sessionVisit(event.session),
    ),
    defaultGoal: () => ref.read(defaultNutritionGoalTargetProvider),
    verifiedAccess: (owner) =>
        ref.read(verifiedEntitlementOwnerIdProvider) == owner
        ? ref.read(verifiedSubscriptionAccessProvider).asData?.value
        : null,
  );
  ref.onDispose(phone.dispose);
  return phone;
});

GoTrueClient? _auth() =>
    AppEnvironment.supabaseRuntimeReady ? Supabase.instance.client.auth : null;

WearableDiaryVisit? _sessionVisit(Session? session) {
  if (session == null || session.user.id.isEmpty) return null;
  // The already authenticated SDK session supplies the owner. The claim only
  // fences a pairing across logout and reauthentication, including after restart.
  final parts = session.accessToken.split('.');
  if (parts.length != 3) return null;
  try {
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    if (claims is! Map || claims['sub'] != session.user.id) return null;
    final id = wearableUuid(claims['session_id']);
    return id == null ? null : (owner: session.user.id, session: id);
  } on FormatException {
    return null;
  }
}
