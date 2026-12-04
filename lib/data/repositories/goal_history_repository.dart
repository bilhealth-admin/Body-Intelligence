import 'dart:convert';

import 'package:drift/drift.dart';

import '../../features/nutrition/domain/nutrition_goal_snapshot.dart';
import '../../features/nutrition/domain/nutrition_pace_intent.dart';
import '../database/app_database.dart';
import '../database/database_ids.dart';
import '../database/database_scope.dart';

enum GoalChangeKind {
  weight,
  nutrition,
  schedule,
  plan,
  pace,
  steps,
  archivedReset,
  coachUndo,
}

final class GoalChange {
  const GoalChange({
    required this.id,
    required this.dayKey,
    required this.kind,
    required this.before,
    required this.after,
    this.utcOnlyDate = false,
    this.orderKey = '',
  });

  final String id;
  final String dayKey;
  final GoalChangeKind kind;
  final Map<String, Object> before;
  final Map<String, Object> after;
  final bool utcOnlyDate;
  final String orderKey;
}

/// Account-local records. Capture only semantic values, never profile,
/// conversation or transport payloads.
class GoalHistoryRepository {
  GoalHistoryRepository(this.database, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase database;
  final DateTime Function() _clock;
  static const _resetPrefix = 'goal.backup.v1.';
  static const _scheduleKey = 'goals.nutritionSchedule.v1';
  static const _stepKey = 'steps.dailyGoal';
  String get _owner => LocalDatabaseScope.keyForOwner(database.localOwnerId);
  String get _prefix => 'reportGoalEventV1.$_owner.';
  String get _coachPrefix => 'coachNativeOperationV1.$_owner.';

  static bool tracksPreference(String key) =>
      NutritionGoalSnapshot.units.containsKey(key) ||
      key == _scheduleKey ||
      key == _stepKey ||
      key == NutritionPaceIntent.storageKey;

  Future<Map<String, String>> preferencePreimage(Iterable<String> keys) async {
    if (database.localOwnerId == null) return const {};
    final tracked = keys.where(tracksPreference).toSet();
    if (tracked.isEmpty) return const {};
    final rows = await (database.select(
      database.preferences,
    )..where((p) => p.key.isIn(tracked.toList()))).get();
    return {for (final row in rows) row.key: row.value};
  }

  /// Call inside the same transaction as the mutation.
  Future<void> recordPreferences(
    Map<String, String> before,
    Map<String, String> set,
    Iterable<String> remove,
  ) async {
    if (database.localOwnerId == null) return;
    final keys = {...set.keys, ...remove}.where(tracksPreference).toSet();
    if (keys.isEmpty) return;
    final after = {
      for (final key in keys)
        if (set.containsKey(key)) key: set[key]!,
    };
    final resetKey = set.keys
        .where((key) => key.startsWith(_resetPrefix))
        .firstOrNull;

    if (keys.any(NutritionGoalSnapshot.units.containsKey)) {
      await record(
        GoalChangeKind.nutrition,
        _nutrition(before),
        _nutrition(after),
        supersedesReset: resetKey,
      );
    }
    if (keys.contains(_scheduleKey)) {
      await record(
        GoalChangeKind.schedule,
        _schedule(before[_scheduleKey]),
        _schedule(after[_scheduleKey]),
      );
    }
    if (keys.contains(NutritionPaceIntent.storageKey)) {
      await record(GoalChangeKind.pace, _pace(before), _pace(after));
    }
    if (keys.contains(_stepKey)) {
      await record(GoalChangeKind.steps, _steps(before), _steps(after));
    }
  }

  /// Call inside the caller's SQLite transaction. A failed save rolls back its history.
  Future<void> record(
    GoalChangeKind kind,
    Map<String, Object> before,
    Map<String, Object> after, {
    String? supersedesReset,
    String? goalRevision,
  }) async {
    if (database.localOwnerId == null) return;
    final id = newDatabaseId();
    final timestamp = _clock();
    final change = _change(
      id,
      _dayKey(timestamp),
      kind,
      before,
      after,
      orderKey: timestamp.toIso8601String(),
    );
    if (change == null) return;
    await database
        .into(database.preferences)
        .insert(
          PreferencesCompanion.insert(
            key: '$_prefix$id',
            value: jsonEncode({
              'v': 1,
              'owner': _owner,
              'instant': timestamp.toUtc().toIso8601String(),
              'offsetMinutes': timestamp.timeZoneOffset.inMinutes,
              'dayKey': change.dayKey,
              'orderKey': change.orderKey,
              'kind': change.kind.name,
              'before': change.before,
              'after': change.after,
              'supersedesReset': ?supersedesReset,
              'goalRevision': ?goalRevision,
            }),
          ),
        );
  }

  Stream<List<GoalChange>> watch({
    required DateTime first,
    required DateTime last,
  }) {
    if (database.localOwnerId == null) return Stream.value(const []);
    final from = _dayKey(first);
    final to = _dayKey(last);
    return (database.select(database.preferences)..where(
          (p) =>
              p.key.like('$_prefix%') |
              p.key.like('$_coachPrefix%') |
              p.key.like('$_resetPrefix%'),
        ))
        .watch()
        .map((rows) {
          final out = <GoalChange>[];
          final replaced = <String>{};
          final weightRevisions = <String>{};
          final backups = <Preference>[];
          final coachReceipts = <Preference>[];
          for (final row in rows) {
            if (row.key.startsWith(_prefix)) {
              final body = _object(row.value);
              if (body == null || body['v'] != 1 || body['owner'] != _owner) {
                continue;
              }
              final kind = GoalChangeKind.values
                  .where((kind) => kind.name == body['kind'])
                  .firstOrNull;
              final day = _storedDay(body['dayKey']);
              final recordedAt = body['orderKey'];
              if (kind == null ||
                  day == null ||
                  recordedAt is! String ||
                  _receiptDay(recordedAt) != day) {
                continue;
              }
              final change = _change(
                row.key,
                day,
                kind,
                _storedFields(body['before']),
                _storedFields(body['after']),
                orderKey: recordedAt,
              );
              if (change == null) continue;
              if (body['supersedesReset'] case final String backup) {
                replaced.add(backup);
              }
              if (body['goalRevision'] case final String revision) {
                weightRevisions.add(revision);
              }
              out.add(change);
            } else if (row.key.startsWith(_coachPrefix)) {
              coachReceipts.add(row);
            } else if (row.key.startsWith(_resetPrefix)) {
              backups.add(row);
            }
          }
          for (final receipt in coachReceipts) {
            out.addAll(_coachChanges(receipt, weightRevisions));
          }
          for (final backup in backups) {
            if (replaced.contains(backup.key)) continue;
            final change = _archivedReset(backup);
            if (change != null) out.add(change);
          }
          return out
              .where(
                (change) =>
                    change.dayKey.compareTo(from) >= 0 &&
                    change.dayKey.compareTo(to) <= 0,
              )
              .toList()
            ..sort((a, b) {
              final day = b.dayKey.compareTo(a.dayKey);
              if (day != 0) return day;
              final instant = b.orderKey.compareTo(a.orderKey);
              return instant == 0 ? a.id.compareTo(b.id) : instant;
            });
        });
  }

  Iterable<GoalChange> _coachChanges(
    Preference row,
    Set<String> weightRevisions,
  ) sync* {
    final body = _object(row.value);
    final command = body?['command'];
    if (body == null ||
        body['schema'] != 1 ||
        body['ownerScope'] != _owner ||
        command is! Map ||
        command['kind'] != 'goal' ||
        command['operationId'] != row.key.substring(_coachPrefix.length) ||
        body['argumentsDigest'] is! String) {
      return;
    }
    final day = _receiptDay(body['committedAt']);
    if (day == null || body['after'] is! Map || command['before'] is! Map) {
      return;
    }
    final beforeSnapshot = command['before'] as Map;
    final afterGoal = _coachGoal(body['after'] as Map);
    final beforeGoal = _coachGoal(beforeSnapshot);
    if (afterGoal == null ||
        (beforeSnapshot['goal'] != null && beforeGoal == null)) {
      return;
    }
    final after = weight(afterGoal);
    if (after.isEmpty) return;
    if (!weightRevisions.contains(revisionKey(afterGoal))) {
      final commit = _change(
        row.key,
        day,
        GoalChangeKind.weight,
        weight(beforeGoal),
        after,
        orderKey: body['committedAt'] as String,
      );
      if (commit != null) yield commit;
    }
    final undoDay = _receiptDay(body['undoneAt']);
    if (undoDay != null && body['undoAfter'] is Map) {
      final undoSnapshot = body['undoAfter'] as Map;
      final undoGoal = _coachGoal(undoSnapshot);
      if (undoSnapshot['goal'] != null && undoGoal == null) return;
      final undo = _change(
        '${row.key}.undo',
        undoDay,
        GoalChangeKind.coachUndo,
        after,
        weight(undoGoal),
        orderKey: body['undoneAt'] as String,
      );
      if (undo != null) yield undo;
    }
  }

  GoalChange? _archivedReset(Preference row) {
    final body = _object(row.value);
    final values = body?['values'];
    final micros = int.tryParse(row.key.substring(_resetPrefix.length));
    if (body == null ||
        body['version'] != 1 ||
        (body['reason'] != 'explicit_restore_all' &&
            body['reason'] != 'explicit_restore') ||
        micros == null ||
        micros <= 0 ||
        micros >= 253402300800000000 ||
        values is! Map) {
      return null;
    }
    final before = _nutrition({
      for (final entry in values.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    });
    if (before.isEmpty) return null;
    final instant = DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);
    return GoalChange(
      id: row.key,
      dayKey: _dayKey(instant),
      kind: GoalChangeKind.archivedReset,
      before: before,
      after: const {},
      utcOnlyDate: true,
      orderKey: instant.toIso8601String(),
    );
  }

  static Map<String, Object> weight(Goal? goal) => {
    if (goal != null && goal.deletedAt == null) ...{
      'weightKg': goal.targetWeight,
      'weightDirection': goal.type,
      if (goal.targetDate != null)
        'weightTargetDate': _dayKey(goal.targetDate!),
    },
  };

  static String revisionKey(Goal goal) => '${goal.uuid}:${goal.revision}';

  static Map<String, Object> plan(PlanSetting? plan) => {
    if (plan?.overrideCalories case final int value) 'goal.calories': value,
    if (plan?.overrideProtein case final int value) 'goal.proteinGrams': value,
    if (plan?.overrideCarbs case final int value) 'goal.carbsGrams': value,
    if (plan?.overrideFats case final int value) 'goal.fatGrams': value,
    if (plan?.overrideFiber case final int value) 'goal.fiber': value,
    if (plan?.overrideWater case final int value) 'waterMl': value,
  };

  static Goal? _coachGoal(Map raw) {
    if (raw['goal'] is! Map) return null;
    try {
      return Goal.fromJson(Map<String, dynamic>.from(raw['goal'] as Map));
    } on Object {
      return null;
    }
  }

  static Map<String, Object> _nutrition(Map<String, String> values) => {
    for (final key in NutritionGoalSnapshot.units.keys)
      if (_num(values[key]) case final double value) key: value,
  };

  static Map<String, Object> _pace(Map<String, String> values) {
    try {
      final value = NutritionPaceIntent.decode(
        values[NutritionPaceIntent.storageKey],
      ).weeklyPaceKg;
      return value == null ? const {} : {'weeklyPaceKg': value};
    } on FormatException {
      return const {};
    }
  }

  static Map<String, Object> _steps(Map<String, String> values) => {
    if (int.tryParse(values[_stepKey] ?? '') case final int value
        when value >= 0)
      'steps': value,
  };

  static Map<String, Object> _schedule(String? raw) {
    final body = _object(raw);
    if (body == null) return const {};
    final out = <String, Object>{};
    for (final (group, slots) in [
      ('days', const ['1', '2', '3', '4', '5', '6', '7']),
      ('meals', const ['breakfast', 'lunch', 'dinner', 'snack']),
    ]) {
      final targets = body[group];
      if (targets is! Map) continue;
      for (final slot in slots) {
        final target = targets[slot];
        if (target is! Map) continue;
        for (final field in [
          'calories',
          'carbsGrams',
          'proteinGrams',
          'fatGrams',
        ]) {
          if (_num(target[field]) case final double value) {
            out['$group.$slot.$field'] = value;
          }
        }
      }
    }
    return out;
  }

  static Map<String, Object> _storedFields(Object? raw) => raw is Map
      ? {
          for (final e in raw.entries)
            if (e.key case final String key when _validField(key, e.value))
              e.key as String: e.value as Object,
        }
      : const {};

  static bool _validField(String key, Object? value) {
    if (key == 'weightTargetDate') return _storedDay(value) != null;
    if (key == 'weightDirection') {
      return const {'lose', 'maintain', 'gain'}.contains(value);
    }
    if (value is! num || !value.isFinite) return false;
    if (key == 'weeklyPaceKg') return value >= -1 && value <= .5;
    if (value < 0) return false;
    return NutritionGoalSnapshot.units.containsKey(key) ||
        const {'weightKg', 'waterMl', 'steps'}.contains(key) ||
        _scheduleField.hasMatch(key);
  }

  static final _scheduleField = RegExp(
    r'^(days\.[1-7]|meals\.(breakfast|lunch|dinner|snack))\.(calories|carbsGrams|proteinGrams|fatGrams)$',
  );

  static Map<dynamic, dynamic>? _object(String? raw) {
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map ? value : null;
    } on FormatException {
      return null;
    }
  }

  static double? _num(Object? raw) {
    final value = raw is num
        ? raw.toDouble()
        : raw is String
        ? double.tryParse(raw)
        : null;
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  static GoalChange? _change(
    String id,
    String day,
    GoalChangeKind kind,
    Map<String, Object> before,
    Map<String, Object> after, {
    required String orderKey,
  }) {
    final keys = {
      ...before.keys,
      ...after.keys,
    }.where((key) => before[key] != after[key]);
    if (keys.isEmpty) return null;
    return GoalChange(
      id: id,
      dayKey: day,
      kind: kind,
      orderKey: orderKey,
      before: {
        for (final key in keys)
          if (before.containsKey(key)) key: before[key]!,
      },
      after: {
        for (final key in keys)
          if (after.containsKey(key)) key: after[key]!,
      },
    );
  }

  static String _dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  static String? _storedDay(Object? raw) {
    if (raw is! String || raw.length != 10) return null;
    final date = DateTime.tryParse('${raw}T00:00:00Z');
    return date == null || _dayKey(date) != raw ? null : raw;
  }

  // Legacy Coach receipts contain the civil date as originally written. Do
  // not convert it using the report device's current offset.
  static String? _receiptDay(Object? raw) =>
      raw is String && raw.length > 10 && DateTime.tryParse(raw) != null
      ? _storedDay(raw.substring(0, 10))
      : null;
}
