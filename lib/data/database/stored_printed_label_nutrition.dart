import 'dart:convert';

import '../../features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'app_database.dart';

/// Stores label qualifiers alongside the existing nutrition evidence without
/// changing its legacy wire format. A meal holds the confirmed basis it used.
abstract final class StoredPrintedLabelNutrition {
  static bool matchesBasis(
    ConfirmedPrintedLabelNutrition evidence,
    double quantity,
    String unit,
  ) => evidence.basisQuantity == quantity && evidence.basisUnit == unit;

  static String? encodeFood(
    ConfirmedPrintedLabelNutrition? evidence, {
    required double quantity,
    required String unit,
    required int revision,
  }) {
    if (evidence == null) return null;
    if (!matchesBasis(evidence, quantity, unit)) {
      throw ArgumentError('The confirmed label basis must match the food.');
    }
    return jsonEncode({
      'revision': revision,
      'label': evidence.encodeForStorage(),
    });
  }

  static ConfirmedPrintedLabelNutrition? readFood(Food food) {
    final raw = food.printedLabelNutritionJson;
    if (!food.isCustom || raw == null || raw.length > 8192) return null;
    try {
      final envelope = jsonDecode(raw);
      if (envelope is! Map<String, dynamic> ||
          envelope.length != 2 ||
          envelope['revision'] != food.revision ||
          envelope['label'] is! String) {
        return null;
      }
      return _readBasis(
        envelope['label'] as String,
        food.servingSize,
        food.servingUnit,
      );
    } on FormatException {
      return null;
    }
  }

  static ConfirmedPrintedLabelNutrition? readMeal(MealItem item) => _readBasis(
    item.printedLabelNutritionJson,
    item.servingSizeSnapshot,
    item.servingUnitSnapshot,
  );

  static String freezeDayNet(DailyLog log, String ownerKey, double? net) {
    if (log.lifecycleState != 'closed' ||
        log.closedAt == null ||
        !_validDayNet(net)) {
      throw const FormatException('Invalid printed-label day total.');
    }
    return jsonEncode({
      'schema': 'bil.printed-label.closed-net.v1',
      'ownerKey': ownerKey,
      'dayKey': log.dayKey,
      'uuid': log.uuid,
      'closedAt': log.closedAt!.toUtc().toIso8601String(),
      'netGrams': net,
    });
  }

  static double? readClosedDayNet(DailyLog log, String ownerKey) {
    final raw = log.finalPrintedLabelNetJson;
    if (raw == null ||
        raw.length > 2048 ||
        log.lifecycleState != 'closed' ||
        log.closedAt == null) {
      return null;
    }
    try {
      final snapshot = jsonDecode(raw);
      if (snapshot is! Map<String, dynamic> ||
          snapshot.length != 6 ||
          snapshot['schema'] != 'bil.printed-label.closed-net.v1' ||
          snapshot['ownerKey'] != ownerKey ||
          snapshot['dayKey'] != log.dayKey ||
          snapshot['uuid'] != log.uuid ||
          snapshot['closedAt'] != log.closedAt!.toUtc().toIso8601String() ||
          !snapshot.containsKey('netGrams') ||
          !_validDayNet(snapshot['netGrams'])) {
        return null;
      }
      return (snapshot['netGrams'] as num?)?.toDouble();
    } on FormatException {
      return null;
    }
  }

  static bool _validDayNet(Object? value) =>
      value == null ||
      (value is num && value.isFinite && value >= 0 && value <= 1e13);

  static ConfirmedPrintedLabelNutrition? _readBasis(
    String? raw,
    double quantity,
    String unit,
  ) {
    if (raw == null) return null;
    try {
      final evidence = ConfirmedPrintedLabelNutrition.decodeFromStorage(raw);
      return matchesBasis(evidence, quantity, unit) ? evidence : null;
    } on FormatException {
      return null;
    }
  }
}
