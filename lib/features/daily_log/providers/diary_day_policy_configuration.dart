import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// timezone 0.11.2's public initializer also resets its shared local zone.
// Its decoder can read the packaged database into a diary-local instance.
// ignore: implementation_imports
import 'package:timezone/src/tzdb.dart' show tzdbDeserialize;
import 'package:timezone/timezone.dart' as tz;

const diaryDayPolicyPreferenceKey = 'diary.dayPolicy.v1';

final diaryDayTimeZonesProvider = FutureProvider<tz.LocationDatabase>((
  ref,
) async {
  final data = await rootBundle.load('packages/timezone/data/latest.tzf');
  final database = tz.LocationDatabase();
  for (final location in tzdbDeserialize(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  )) {
    database.add(location);
  }
  if (!database.isInitialized) {
    throw const FormatException('Missing diary time-zone data');
  }
  return database;
});
