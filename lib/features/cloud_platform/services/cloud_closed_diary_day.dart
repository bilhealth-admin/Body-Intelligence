import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/database_scope.dart';
import '../../../data/database/diary_day_sync_intents.dart';
import '../../../data/database/nutrient_evidence.dart';
import '../../../data/database/stored_printed_label_nutrition.dart';

/// Cleartext carried inside the owner-bound nutrition cipher. The server sees
/// an opaque record ID, transition kind and ciphertext only.
final class CloudClosedDiaryDay {
  const CloudClosedDiaryDay._(this.data);

  static const schema = 'bil.nutrition.closed-day.v1';
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final _digest = RegExp(r'^[0-9a-f]{64}$');
  static final _civilDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static const _core = ['calories', 'protein', 'carbs', 'fat'];

  final Map<String, Object?> data;
  String get dayKey => data['day_key']! as String;
  String get transitionId => data['transition_id']! as String;
  String get mutation => data['mutation']! as String;
  DateTime get occurredAt => _requiredUtc(data['occurred_at']);
  String? get previousId => data['previous_close_id'] as String?;
  DateTime? get previousClosedAt => data['previous_closed_at'] == null
      ? null
      : _requiredUtc(data['previous_closed_at']);
  List<String> get mealFingerprints =>
      (data['meal_fingerprints']! as List).cast<String>();
  Map<String, Object?>? get totals =>
      data['frozen_totals'] as Map<String, Object?>?;

  /// The restore journal decides revision precedence before this call. Apply
  /// only after every active meal in this civil day has an accepted revision.
  Future<bool> install({
    required AppDatabase database,
    required String ownerId,
    required bool Function() ownerIsCurrent,
    required Iterable<String> acceptedMealFingerprints,
    String? knownCloseTransitionId,
    bool reviewedReplacement = false,
  }) {
    void checkOwner() {
      if (!ownerIsCurrent() ||
          data['owner_id'] != ownerId ||
          database.localOwnerId != ownerId) {
        throw StateError('Closed diary owner changed');
      }
    }

    checkOwner();
    final roster = acceptedMealFingerprints.toList()..sort();
    if (jsonEncode(roster) != jsonEncode(mealFingerprints)) {
      return Future.value(false);
    }
    return database.transaction(() async {
      checkOwner();
      final days = database.dailyLogs;
      final existing = await (database.select(
        days,
      )..where((row) => row.dayKey.equals(dayKey))).getSingleOrNull();
      checkOwner();
      if (existing?.finalVisionNutrientEvidenceJson != null) return false;
      if (mutation == 'reopen') {
        if (existing == null || existing.lifecycleState != 'closed') {
          return true;
        }
        if (!reviewedReplacement &&
            (previousId == null ||
                previousId != knownCloseTransitionId ||
                existing.closedAt?.isAtSameMomentAs(previousClosedAt!) !=
                    true)) {
          return false;
        }
        await (database.update(
          days,
        )..where((row) => row.id.equals(existing.id))).write(
          DailyLogsCompanion(
            lifecycleState: const Value('open'),
            closedAt: const Value(null),
            finalPrintedLabelNetJson: const Value(null),
            updatedAt: Value(DateTime.now()),
          ),
        );
        checkOwner();
        return true;
      }

      final values = totals!;
      final ownerKey = LocalDatabaseScope.keyForOwner(ownerId);
      final net = (values['printed_net_grams'] as num?)?.toDouble();
      final fiber = (values['fiber'] as num?)?.toDouble();
      final fiberMask = values['fiber_known'] == true
          ? NutrientEvidenceMask.bit(TrackedNutrient.fiber)
          : 0;
      final hasFrozenNet = values['printed_net_frozen'] == true;
      // A client may miss an intervening reopen. Only its previously
      // acknowledged close can be replaced by a later server revision.
      if (!reviewedReplacement &&
          existing?.lifecycleState == 'closed' &&
          (knownCloseTransitionId == null ||
              knownCloseTransitionId == transitionId)) {
        final day = existing!;
        return day.closedAt?.isAtSameMomentAs(occurredAt) == true &&
            day.calories == values['calories'] &&
            day.protein == values['protein'] &&
            day.carbs == values['carbs'] &&
            day.fats == values['fat'] &&
            day.finalFiber == fiber &&
            (day.finalNutrientEvidenceMask ?? 0) == fiberMask &&
            day.finalPrintedLabelNetJson ==
                (hasFrozenNet
                    ? StoredPrintedLabelNutrition.freezeDayNet(
                        day,
                        ownerKey,
                        net,
                      )
                    : null);
      }
      final patch = DailyLogsCompanion(
        lifecycleState: const Value('closed'),
        closedAt: Value(occurredAt),
        calories: Value(values['calories'] as int?),
        protein: Value(values['protein'] as int?),
        carbs: Value(values['carbs'] as int?),
        fats: Value(values['fat'] as int?),
        finalFiber: Value(fiber),
        finalNutrientEvidenceMask: Value(fiberMask),
        finalPrintedLabelNetJson: const Value(null),
        updatedAt: Value(DateTime.now()),
      );
      if (existing == null) {
        await database
            .into(days)
            .insert(
              patch.copyWith(
                date: Value(DateTime.parse(dayKey)),
                dayKey: Value(dayKey),
              ),
            );
      } else {
        await (database.update(
          days,
        )..where((row) => row.id.equals(existing.id))).write(patch);
      }
      if (hasFrozenNet) {
        final installed = await (database.select(
          days,
        )..where((row) => row.dayKey.equals(dayKey))).getSingle();
        final value = StoredPrintedLabelNutrition.freezeDayNet(
          installed,
          ownerKey,
          net,
        );
        await (database.update(days)
              ..where((row) => row.id.equals(installed.id)))
            .write(DailyLogsCompanion(finalPrintedLabelNetJson: Value(value)));
      }
      checkOwner();
      return true;
    });
  }

  static CloudClosedDiaryDay? capture({
    required String ownerId,
    required String recordId,
    required String keyId,
    required DailyLog day,
    required DiaryDaySyncIntent intent,
    required Iterable<String> acceptedMealFingerprints,
  }) {
    if (day.finalVisionNutrientEvidenceJson != null ||
        day.uuid != intent.dayUuid ||
        day.dayKey != intent.dayKey ||
        (intent.mutation == 'close' &&
            (day.lifecycleState != 'closed' ||
                day.closedAt == null ||
                !day.closedAt!.isAtSameMomentAs(intent.occurredAt))) ||
        (intent.mutation == 'reopen' &&
            (day.lifecycleState != 'open' || day.closedAt != null))) {
      return null;
    }
    Map<String, Object?>? nutrition;
    if (intent.mutation == 'close') {
      final ownerKey = LocalDatabaseScope.keyForOwner(ownerId);
      final storedNet = day.finalPrintedLabelNetJson;
      final net = StoredPrintedLabelNutrition.readClosedDayNet(day, ownerKey);
      if (storedNet != null &&
          storedNet !=
              StoredPrintedLabelNutrition.freezeDayNet(day, ownerKey, net)) {
        throw const FormatException('Invalid closed diary net evidence');
      }
      nutrition = {
        'calories': day.calories,
        'protein': day.protein,
        'carbs': day.carbs,
        'fat': day.fats,
        'fiber': day.finalFiber,
        'fiber_known': NutrientEvidenceMask.contains(
          day.finalNutrientEvidenceMask ?? 0,
          TrackedNutrient.fiber,
        ),
        'printed_net_frozen': storedNet != null,
        'printed_net_grams': net,
      };
    }
    return decode(
      {
        'schema': schema,
        'owner_id': ownerId,
        'record_id': recordId,
        'key_id': keyId,
        'day_key': intent.dayKey,
        'transition_id': intent.transitionId,
        'mutation': intent.mutation,
        'occurred_at': intent.occurredAt.toUtc().toIso8601String(),
        'previous_close_id': intent.previousCloseTransitionId,
        'previous_closed_at': intent.previousClosedAt
            ?.toUtc()
            .toIso8601String(),
        'meal_fingerprints': acceptedMealFingerprints.toList()..sort(),
        'frozen_totals': nutrition,
      },
      ownerId: ownerId,
      recordId: recordId,
      keyId: keyId,
      mutation: intent.mutation,
    );
  }

  static CloudClosedDiaryDay decode(
    Map<String, Object?> raw, {
    required String ownerId,
    required String recordId,
    required String keyId,
    required String mutation,
  }) {
    const fields = {
      'schema',
      'owner_id',
      'record_id',
      'key_id',
      'day_key',
      'transition_id',
      'mutation',
      'occurred_at',
      'previous_close_id',
      'previous_closed_at',
      'meal_fingerprints',
      'frozen_totals',
    };
    if (!_exact(raw, fields) ||
        raw['schema'] != schema ||
        ownerId.isEmpty ||
        raw['owner_id'] != ownerId ||
        !_digest.hasMatch(recordId) ||
        raw['record_id'] != recordId ||
        keyId.isEmpty ||
        raw['key_id'] != keyId ||
        !const {'close', 'reopen'}.contains(mutation) ||
        raw['mutation'] != mutation ||
        !_validDay(raw['day_key']) ||
        !_isUuid(raw['transition_id'])) {
      throw const FormatException('Invalid closed diary identity');
    }
    _requiredUtc(raw['occurred_at']);
    final previous = raw['previous_close_id'];
    final previousAt = raw['previous_closed_at'];
    final totals = raw['frozen_totals'];
    if (mutation == 'close') {
      if (previous != null ||
          previousAt != null ||
          totals is! Map<String, Object?>) {
        throw const FormatException('Invalid closed diary totals');
      }
      _validateTotals(totals);
    } else {
      if (totals != null ||
          previousAt == null ||
          (previous != null &&
              (!_isUuid(previous) || previous == raw['transition_id']))) {
        throw const FormatException('Invalid reopened diary witness');
      }
      _requiredUtc(previousAt);
    }
    final roster = raw['meal_fingerprints'];
    // Ten thousand SHA-256 values serialize below the RPC's encrypted 1 MiB cap.
    if (roster is! List ||
        roster.length > 10000 ||
        roster.any((value) => value is! String || !_digest.hasMatch(value)) ||
        roster.toSet().length != roster.length) {
      throw const FormatException('Invalid closed diary meal evidence');
    }
    final canonicalRoster = roster.cast<String>().toList()..sort();
    if (jsonEncode(canonicalRoster) != jsonEncode(roster)) {
      throw const FormatException('Invalid closed diary meal evidence order');
    }
    return CloudClosedDiaryDay._(
      Map.unmodifiable({
        ...raw,
        'meal_fingerprints': List.unmodifiable(canonicalRoster),
        if (totals case final Map<String, Object?> accepted)
          'frozen_totals': Map<String, Object?>.unmodifiable(accepted),
      }),
    );
  }

  static void _validateTotals(Map<String, Object?> totals) {
    if (!_exact(totals, {
          ..._core,
          'fiber',
          'fiber_known',
          'printed_net_frozen',
          'printed_net_grams',
        }) ||
        _core.any(
          (key) =>
              totals[key] != null &&
              (totals[key] is! int || !_number(totals[key])),
        ) ||
        totals['fiber_known'] != (totals['fiber'] != null) ||
        !_number(totals['fiber']) ||
        totals['printed_net_frozen'] is! bool ||
        !_number(totals['printed_net_grams']) ||
        (totals['printed_net_frozen'] == false &&
            totals['printed_net_grams'] != null)) {
      throw const FormatException('Invalid closed diary nutrition evidence');
    }
  }

  static bool _exact(Map<String, Object?> value, Set<String> keys) =>
      value.length == keys.length && value.keys.every(keys.contains);

  static bool _isUuid(Object? value) =>
      value is String && _uuid.hasMatch(value);

  static bool _number(Object? value) =>
      value == null ||
      (value is num && value.isFinite && value >= 0 && value <= 1e13);

  static bool _validDay(Object? value) {
    if (value is! String || !_civilDate.hasMatch(value)) return false;
    return DateTime.tryParse(
          '${value}T00:00:00Z',
        )?.toIso8601String().startsWith(value) ??
        false;
  }

  static DateTime _requiredUtc(Object? value) {
    final parsed = value is String ? DateTime.tryParse(value) : null;
    if (parsed == null || !parsed.isUtc || parsed.toIso8601String() != value) {
      throw const FormatException('Invalid closed diary time');
    }
    return parsed;
  }
}
