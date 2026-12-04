import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../daily_log/domain/diary_meal_slot.dart';
import '../domain/conditional_meal_reminder.dart';
import 'bil_notification_service.dart';

typedef _ReminderDeadline = ({int due, bool suppressed, int? customId});

/// Reconciles a bounded set of native one-shots. The journal retains a
/// slot/day that reached its deadline even if the phone time later changes
/// or an already-recorded meal suppressed delivery.
final class ConditionalMealSchedule {
  ConditionalMealSchedule(this._notifications, {this.clock = DateTime.now});

  final BilNotificationService _notifications;
  final DateTime Function() clock;
  static const _activeOwnerKey = 'bil.conditional-meals.active-owner.v1';
  static const _localeKey = 'bil.conditional-meals.active-locale.v1';
  static const _journalKey = 'bil.conditional-meals.journal.v1.';
  static const _baseId = 14600;
  static const _idDays = 14;
  static const _customBaseId = 14700;
  static const _customIdCount = 56;
  static const _maxPendingMealReminders = 28;
  Future<void> _tail = Future.value();

  Future<void> reconcile({
    required String? ownerScope,
    required List<MealReminderOccurrence> plan,
    Set<MealReminderEligibility> recordedSlots = const {},
    required String languageCode,
    required bool Function() isCurrent,
  }) {
    final update = _tail.then((_) async {
      if (isCurrent()) {
        await _reconcile(
          ownerScope,
          plan,
          recordedSlots,
          languageCode,
          isCurrent,
        );
      }
    });
    _tail = update.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return update;
  }

  Future<void> _reconcile(
    String? ownerScope,
    List<MealReminderOccurrence> plan,
    Set<MealReminderEligibility> recordedSlots,
    String languageCode,
    bool Function() isCurrent,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final installedOwner = prefs.getString(_activeOwnerKey);
    final now = clock().millisecondsSinceEpoch;
    final pending = (await _notifications.pendingNotificationIds())
        .where(
          (id) =>
              (id >= _baseId &&
                  id < _baseId + _idDays * MealReminderSlot.values.length) ||
              _isCustomId(id),
        )
        .toSet();
    if (!isCurrent()) return;

    if (installedOwner != ownerScope || ownerScope == null) {
      for (final id in pending) {
        await _notifications.cancelConditionalMeal(id);
      }
      pending.clear();
      if (installedOwner != null) {
        final prior = _read(prefs, installedOwner)
          ..removeWhere(
            (_, deadline) => deadline.due > now && !deadline.suppressed,
          );
        await _save(prefs, installedOwner, prior);
      }
      if (!isCurrent()) return;
      final saved = ownerScope == null
          ? await prefs.remove(_activeOwnerKey)
          : await prefs.setString(_activeOwnerKey, ownerScope);
      if (!saved) throw StateError('Meal reminder owner was not persisted');
    }
    if (ownerScope == null || !isCurrent()) return;
    final prior = _read(prefs, ownerScope);
    final localeChanged = prefs.getString(_localeKey) != languageCode;
    final expired = now - const Duration(days: 7).inMilliseconds;
    final journal = <String, _ReminderDeadline>{
      for (final entry in prior.entries)
        if (entry.value.due > expired &&
            (entry.value.due <= now || entry.value.suppressed))
          entry.key: entry.value,
    };
    final next = <int, MealReminderOccurrence>{};
    final ordered = List.of(plan)
      ..sort((left, right) => left.deliveryAt.compareTo(right.deliveryAt));
    final reserved = {
      for (final entry in prior.entries)
        if (entry.value.due > now && entry.value.customId != null)
          entry.value.customId!: entry.key,
    };
    for (final row in ordered) {
      final key = _key(row.eligibility);
      final previous = journal[key];
      if (previous != null && previous.due <= now) continue;
      final due = row.deliveryAt.millisecondsSinceEpoch;
      if (recordedSlots.contains(row.eligibility)) {
        // Keep the first deadline for this occurrence while it is covered by
        // a meal. Undo may re-arm it before that deadline without rearming it
        // later after a clock, policy or setting change.
        final earlier = prior[key]?.due;
        final suppressedDue = earlier != null && earlier < due ? earlier : due;
        if (suppressedDue > expired) {
          journal[key] = (due: suppressedDue, suppressed: true, customId: null);
        }
      } else if (due > now && next.length < _maxPendingMealReminders) {
        final id = _notificationId(
          row.eligibility,
          reserved: reserved,
          used: next.keys.toSet(),
          priorCustomId: prior[key]?.customId,
        );
        if (id != null) next[id] = row;
      }
    }
    for (final id in pending.difference(next.keys.toSet())) {
      await _notifications.cancelConditionalMeal(id);
    }
    for (final entry in next.entries) {
      if (!isCurrent()) return;
      final row = entry.value;
      final key = _key(row.eligibility);
      final due = row.deliveryAt.millisecondsSinceEpoch;
      if (due <= clock().millisecondsSinceEpoch) continue;
      if (!pending.contains(entry.key) ||
          prior[key]?.due != due ||
          (_isCustomId(entry.key) && prior[key]?.customId != entry.key) ||
          localeChanged) {
        if (pending.contains(entry.key)) {
          await _notifications.cancelConditionalMeal(entry.key);
        }
        if (!isCurrent()) return;
        await _notifications.scheduleConditionalMeal(
          id: entry.key,
          at: row.deliveryAt,
          languageCode: languageCode,
        );
        if (!isCurrent()) {
          await _notifications.cancelConditionalMeal(entry.key);
          return;
        }
      }
      journal[key] = (
        due: due,
        suppressed: false,
        customId: _isCustomId(entry.key) ? entry.key : null,
      );
    }
    await _save(prefs, ownerScope, journal);
    if (localeChanged && !await prefs.setString(_localeKey, languageCode)) {
      throw StateError('Meal reminder language was not persisted');
    }
  }

  static String _key(MealReminderEligibility row) =>
      '${row.dayKey}.${row.mealSlotId}';

  static bool _isCustomId(int id) =>
      id >= _customBaseId && id < _customBaseId + _customIdCount;

  static int? _notificationId(
    MealReminderEligibility row, {
    required Map<int, String> reserved,
    required Set<int> used,
    required int? priorCustomId,
  }) {
    final legacy = MealReminderSlot.values.indexWhere(
      (slot) => slot.name == row.mealSlotId,
    );
    if (legacy >= 0) return _legacyId(row.dayKey, legacy);
    if (!isCustomDiaryMealSlotId(row.mealSlotId)) return null;
    final key = _key(row);
    if (priorCustomId != null &&
        !used.contains(priorCustomId) &&
        reserved[priorCustomId] == key) {
      return priorCustomId;
    }
    for (var id = _customBaseId; id < _customBaseId + _customIdCount; id++) {
      if (!used.contains(id) && !reserved.containsKey(id)) return id;
    }
    return null;
  }

  static int _legacyId(String dayKey, int index) {
    final days = DateTime.parse(
      '${dayKey}T00:00:00Z',
    ).difference(DateTime.utc(1970)).inDays;
    return _baseId + index * _idDays + days % _idDays;
  }

  static Map<String, _ReminderDeadline> _read(
    SharedPreferences prefs,
    String scope,
  ) {
    final stored = prefs.getString('$_journalKey$scope');
    if (stored == null) return {};
    final decoded = jsonDecode(stored);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid meal reminder journal');
    }
    final deadlines = <String, _ReminderDeadline>{};
    for (final entry in decoded.entries) {
      switch (entry.value) {
        case final int due:
          deadlines[entry.key] = (due: due, suppressed: false, customId: null);
        case {'due': final int due, 'suppressed': true}:
          deadlines[entry.key] = (due: due, suppressed: true, customId: null);
        case {'due': final int due, 'customId': final int id}
            when _isCustomId(id):
          deadlines[entry.key] = (due: due, suppressed: false, customId: id);
      }
    }
    return deadlines;
  }

  static Future<void> _save(
    SharedPreferences prefs,
    String scope,
    Map<String, _ReminderDeadline> value,
  ) async {
    final key = '$_journalKey$scope';
    final encoded = jsonEncode({
      for (final entry in value.entries)
        entry.key: entry.value.suppressed
            ? {'due': entry.value.due, 'suppressed': true}
            : entry.value.customId != null
            ? {'due': entry.value.due, 'customId': entry.value.customId}
            : entry.value.due,
    });
    if (prefs.getString(key) == encoded) return;
    if (!await prefs.setString(key, encoded)) {
      throw StateError('Meal reminder deadlines were not persisted');
    }
  }
}
