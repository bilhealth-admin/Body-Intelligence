import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../features/daily_log/domain/diary_meal_slot.dart';
import 'preferences_repository.dart';

/// Preferences are stored in the same account-scoped database as the diary.
/// Each meal continues to reference its existing stable string type.
final class DiaryMealSlotsRepository {
  const DiaryMealSlotsRepository(this._preferences);

  final PreferencesRepository _preferences;
  static const _layoutKey = 'diary.mealSlots.v1';
  static String _legacyNameKey(int index) => 'diary.mealName.$index';
  static final _keys = [
    _layoutKey,
    for (var index = 0; index < legacyDiaryMealSlotIds.length; index++)
      _legacyNameKey(index),
  ];

  Stream<List<DiaryMealSlot>> watch() =>
      _preferences.watchSnapshot(_keys).map(_decode);

  Future<Map<String, String?>> _read() async => Map.fromEntries(
    await Future.wait(
      _keys.map((key) async => MapEntry(key, await _preferences.get(key))),
    ),
  );

  Future<List<DiaryMealSlot>> get() async => _decode(await _read());

  /// Captures custom slot definitions in the caller's owner database
  /// transaction. Legacy names, relative order and archive state stay local.
  Future<List<DiaryCustomMealSlotDefinition>>
  captureCustomSlotsInCurrentTransaction({
    required String ownerId,
    required bool Function() ownerIsCurrent,
  }) async {
    _checkTransferOwner(ownerId, ownerIsCurrent);
    final slots = _decode({_layoutKey: await _preferences.get(_layoutKey)});
    _checkTransferOwner(ownerId, ownerIsCurrent);
    return _customDefinitions(slots);
  }

  /// Applies an admitted full custom-slot layout in the caller's transaction.
  /// [expectedLocal] comes from the conflict decision, not from a fresh read
  /// made just before applying. Incoming absence is never treated as deletion.
  Future<void> applyCustomSlotsInCurrentTransaction({
    required String ownerId,
    required bool Function() ownerIsCurrent,
    required List<DiaryCustomMealSlotDefinition> definitions,
    required List<DiaryCustomMealSlotDefinition> expectedLocal,
  }) async {
    _checkTransferOwner(ownerId, ownerIsCurrent);
    final incoming = List<DiaryCustomMealSlotDefinition>.of(
      definitions,
      growable: false,
    );
    final expected = List<DiaryCustomMealSlotDefinition>.of(
      expectedLocal,
      growable: false,
    );
    final incomingIds = validateDiaryCustomMealSlotDefinitions(incoming);
    validateDiaryCustomMealSlotDefinitions(expected);
    final slots = _decode({_layoutKey: await _preferences.get(_layoutKey)});
    _checkTransferOwner(ownerId, ownerIsCurrent);
    final current = _customDefinitions(slots);
    if (_sameDefinitions(current, incoming)) return;
    if (!_sameDefinitions(current, expected)) {
      throw StateError('meal_slot_transfer_local_changed');
    }
    if (current.any((definition) => !incomingIds.contains(definition.id))) {
      throw StateError('meal_slot_transfer_missing_existing_slot');
    }
    final legacy = slots.where((slot) => slot.isLegacy).toList();
    final next = <DiaryMealSlot>[];
    var cursor = 0;
    for (var before = 0; before <= legacy.length; before++) {
      while (cursor < incoming.length &&
          incoming[cursor].legacySlotsBefore == before) {
        final definition = incoming[cursor++];
        next.add(
          DiaryMealSlot(
            id: definition.id,
            name: definition.name,
            archived: definition.archived,
          ),
        );
      }
      if (before < legacy.length) next.add(legacy[before]);
    }
    if (next.every((slot) => slot.archived)) {
      throw StateError('meal_slot_transfer_requires_active_slot');
    }
    await _preferences.setManyInCurrentTransaction({
      _layoutKey: _encodeLayout(next),
    });
    _checkTransferOwner(ownerId, ownerIsCurrent);
  }

  void _checkTransferOwner(String ownerId, bool Function() ownerIsCurrent) {
    if (ownerId.isEmpty ||
        _preferences.localOwnerId != ownerId ||
        !ownerIsCurrent()) {
      throw StateError('meal_slot_transfer_owner_changed');
    }
  }

  static List<DiaryCustomMealSlotDefinition> _customDefinitions(
    List<DiaryMealSlot> slots,
  ) {
    var legacySlotsBefore = 0;
    final definitions = <DiaryCustomMealSlotDefinition>[];
    for (final slot in slots) {
      if (slot.isLegacy) {
        legacySlotsBefore++;
      } else {
        definitions.add(
          DiaryCustomMealSlotDefinition(
            id: slot.id,
            name: slot.name!,
            archived: slot.archived,
            legacySlotsBefore: legacySlotsBefore,
          ),
        );
      }
    }
    return List.unmodifiable(definitions);
  }

  static bool _sameDefinitions(
    List<DiaryCustomMealSlotDefinition> left,
    List<DiaryCustomMealSlotDefinition> right,
  ) =>
      left.length == right.length &&
      left.indexed.every((entry) => entry.$2 == right[entry.$1]);

  /// Authorizes new writes but does not limit readback of archived history.
  Future<DiaryMealSlot?> findWritableSlot(String id) async {
    if (!isDiaryMealSlotId(id)) return null;
    final slots = _decode({_layoutKey: await _preferences.get(_layoutKey)});
    return slots.where((slot) => slot.id == id && !slot.archived).firstOrNull;
  }

  /// Lets another preference mutation verify the slot was not archived while
  /// its current editor was open.
  Future<Map<String, String?>?> expectedWritableSlotPreferences(
    String id,
  ) async {
    if (!isDiaryMealSlotId(id)) return null;
    final raw = await _preferences.get(_layoutKey);
    final expected = {_layoutKey: raw};
    return _decode(expected).any((slot) => slot.id == id && !slot.archived)
        ? expected
        : null;
  }

  Future<bool> add(String name, {required bool Function() isCurrent}) {
    final slot = DiaryMealSlot(
      id: 'meal_${const Uuid().v4().replaceAll('-', '')}',
      name: _validatedName(name),
    );
    return _change((slots) => [...slots, slot], isCurrent: isCurrent);
  }

  Future<bool> rename(
    String id,
    String name, {
    required bool Function() isCurrent,
  }) => _change(
    (slots) => [
      for (final slot in slots)
        if (slot.id == id)
          DiaryMealSlot(
            id: id,
            name: _validatedName(name),
            archived: slot.archived,
          )
        else
          slot,
    ],
    isCurrent: isCurrent,
    expectedId: id,
  );

  Future<bool> setArchived(
    String id,
    bool archived, {
    required bool Function() isCurrent,
  }) => _change(
    (slots) => [
      for (final slot in slots)
        if (slot.id == id)
          DiaryMealSlot(id: id, name: slot.name, archived: archived)
        else
          slot,
    ],
    isCurrent: isCurrent,
    expectedId: id,
  );

  Future<bool> move(
    String id,
    int direction, {
    required bool Function() isCurrent,
  }) => _change(
    (slots) {
      if (direction != -1 && direction != 1) {
        throw ArgumentError.value(direction, 'direction');
      }
      final active = slots.where((slot) => !slot.archived).toList();
      final position = active.indexWhere((slot) => slot.id == id);
      final destination = position + direction;
      if (position < 0 || destination < 0 || destination >= active.length) {
        return slots;
      }
      final next = List.of(slots);
      final movingIndex = next.indexOf(active[position]);
      final otherIndex = next.indexOf(active[destination]);
      final moving = next[movingIndex];
      next[movingIndex] = next[otherIndex];
      next[otherIndex] = moving;
      return next;
    },
    isCurrent: isCurrent,
    expectedId: id,
  );

  Future<bool> _change(
    List<DiaryMealSlot> Function(List<DiaryMealSlot>) change, {
    required bool Function() isCurrent,
    String? expectedId,
  }) async {
    if (!isCurrent()) return false;
    final original = await _read();
    if (!isCurrent()) return false;
    final slots = _decode(original);
    if (expectedId != null && !slots.any((slot) => slot.id == expectedId)) {
      return false;
    }
    final next = change(slots);
    if (next.every((slot) => slot.archived)) return false;
    final names = {
      for (final slot in next)
        if (slot.isLegacy)
          _legacyNameKey(legacyDiaryMealSlotIds.indexOf(slot.id)): slot.name,
    };
    return _preferences.mutateIfUnchanged(
      expected: original,
      set: {
        _layoutKey: _encodeLayout(next),
        for (final entry in names.entries) entry.key: ?entry.value,
      },
      remove: [
        for (final entry in names.entries)
          if (entry.value == null) entry.key,
      ],
      isCurrent: isCurrent,
    );
  }

  static String _encodeLayout(List<DiaryMealSlot> slots) => jsonEncode([
    for (final slot in slots)
      {
        'id': slot.id,
        if (!slot.isLegacy) 'name': slot.name,
        if (slot.archived) 'archived': true,
      },
  ]);

  static List<DiaryMealSlot> _decode(Map<String, String?> snapshot) {
    final raw = snapshot[_layoutKey];
    final names = {
      for (final (index, id) in legacyDiaryMealSlotIds.indexed)
        id: snapshot[_legacyNameKey(index)]?.trim(),
    };
    if (raw == null) {
      return List.unmodifiable([
        for (final entry in names.entries)
          DiaryMealSlot(id: entry.key, name: entry.value),
      ]);
    }
    final rows = jsonDecode(raw);
    if (rows is! List) throw const FormatException('Invalid meal slots.');
    final ids = <String>{};
    final slots = <DiaryMealSlot>[];
    for (final row in rows) {
      if (row case {
        'id': final String id,
      } when isDiaryMealSlotId(id) && ids.add(id)) {
        final legacy = names.containsKey(id);
        final archived = row['archived'];
        final name = legacy ? names[id] : row['name'];
        if ((archived != null && archived is! bool) ||
            (name != null && name is! String) ||
            (!legacy &&
                (name == null || !isValidDiaryMealSlotName(name as String)))) {
          throw const FormatException('Invalid meal slot.');
        }
        slots.add(
          DiaryMealSlot(
            id: id,
            name: name as String?,
            archived: archived == true,
          ),
        );
      } else {
        throw const FormatException('Invalid meal slot.');
      }
    }
    if (!ids.containsAll(legacyDiaryMealSlotIds) ||
        slots.every((slot) => slot.archived)) {
      throw const FormatException('Missing active or historical meal slots.');
    }
    return List.unmodifiable(slots);
  }

  static String _validatedName(String value) {
    final name = value.trim();
    if (!isValidDiaryMealSlotName(name)) {
      throw ArgumentError('Invalid meal slot name.');
    }
    return name;
  }
}
