import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// An ordinary app visit with an account-scoped database and a ready diary policy.
final class QuickAddDiaryFixture {
  QuickAddDiaryFixture() {
    addTearDown(database.close);
  }

  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: 'quick-add-navigation-owner',
  );
  final enteredAt = DateTime(2026, 12, 3, 12);

  List<Override> get overrides => [
    databaseProvider.overrideWithValue(database),
    dailyLogCalendarClockProvider.overrideWithValue(() => enteredAt),
    diaryDayPolicyProvider.overrideWithValue(
      const AsyncData(DiaryDayPolicy.calendar()),
    ),
  ];

  void expectAdmission(Object? extra) {
    final day = DiaryRouteDay.fromExtra(extra);
    expect(day, isNotNull, reason: 'Quick Add must attach its diary admission');
    expect(day!.database, same(database));
    expect(day.selectedDateFor(database), enteredAt);
    expect(
      day.selectedAssignmentFor(database)?.source,
      DiaryDaySource.deviceCalendar,
    );
  }
}
