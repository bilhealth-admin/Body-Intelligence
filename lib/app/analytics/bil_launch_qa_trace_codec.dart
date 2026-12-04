import 'bil_launch_event.dart';

/// The device store and a manually shared QA snapshot use the same event
/// envelope. Only qualified event names and UTC timestamps are permitted.
abstract final class BilLaunchQaTraceCodec {
  static const schema = 'BIL_QA_FOOD_LOG_TRACE_V1';
  static const _allowed = {
    BilLaunchEventName.firstDayOpened,
    BilLaunchEventName.firstMealCommitted,
    BilLaunchEventName.returnVisitMealCommitted,
  };

  static List<BilLaunchEvent> decode(Object? data) {
    if (data is! Map ||
        data.length != 2 ||
        data['schema'] != schema ||
        data['events'] is! List) {
      throw const FormatException('Invalid QA trace envelope');
    }
    final rows = data['events'] as List;
    if (rows.length > 4) throw const FormatException('Invalid QA event count');
    final events = <BilLaunchEvent>[];
    for (final row in rows) {
      if (row is! Map || row.length != 2 || row['at'] is! String) {
        throw const FormatException('Invalid QA event shape');
      }
      final at = DateTime.tryParse(row['at'] as String);
      final name = _allowed
          .where((event) => event.name == row['name'])
          .firstOrNull;
      if (at == null || !at.isUtc || name == null) {
        throw const FormatException('Invalid QA event');
      }
      events.add(BilLaunchEvent(name: name, occurredAt: at));
    }
    if (!_valid(events)) throw const FormatException('Invalid QA event order');
    return List.unmodifiable(events);
  }

  static Map<String, Object> encode(List<BilLaunchEvent> events) {
    if (!_valid(events)) throw const FormatException('Invalid QA launch trace');
    return {
      'schema': schema,
      'events': [
        for (final event in events)
          {'name': event.name.name, 'at': event.occurredAt.toIso8601String()},
      ],
    };
  }

  static bool _valid(List<BilLaunchEvent> events) {
    if (events.isEmpty) return true;
    if (events.length > 4 ||
        events.first.name != BilLaunchEventName.firstDayOpened) {
      return false;
    }
    if (events.length > 1 &&
        events[1].name != BilLaunchEventName.firstMealCommitted) {
      return false;
    }
    final first = events.first.occurredAt;
    final startDay = DateTime.utc(first.year, first.month, first.day);
    final returned = <int>{};
    var prior = first;
    for (var index = 0; index < events.length; index++) {
      final event = events[index];
      final at = event.occurredAt;
      if (!_allowed.contains(event.name) ||
          !event.privacySafe ||
          at.isBefore(prior)) {
        return false;
      }
      prior = at;
      if (index < 2) continue;
      final offset = DateTime.utc(
        at.year,
        at.month,
        at.day,
      ).difference(startDay).inDays;
      if (event.name != BilLaunchEventName.returnVisitMealCommitted ||
          (offset != 7 && offset != 30) ||
          !returned.add(offset)) {
        return false;
      }
    }
    return true;
  }
}
