import 'package:body_intelligence_log/features/notifications/domain/conditional_meal_reminder.dart';
import 'package:body_intelligence_log/features/notifications/services/bil_notification_service.dart';
import 'package:body_intelligence_log/features/notifications/services/conditional_meal_schedule.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final morning = DateTime.utc(2026, 12, 3, 7);
  late _Phone phone;
  late ConditionalMealSchedule schedule;
  late DateTime now;

  MealReminderOccurrence breakfast(int hour) => (
    eligibility: (dayKey: '2026-12-03', mealSlotId: 'breakfast'),
    deliveryAt: tz.TZDateTime(tz.UTC, 2026, 12, 3, hour),
  );

  Future<void> refresh(
    String? scope,
    List<MealReminderOccurrence> plan, {
    String language = 'en',
    bool Function()? isCurrent,
    Set<MealReminderEligibility> recordedSlots = const {},
  }) => schedule.reconcile(
    ownerScope: scope,
    plan: plan,
    recordedSlots: recordedSlots,
    languageCode: language,
    isCurrent: isCurrent ?? () => true,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = morning;
    phone = _Phone();
    schedule = ConditionalMealSchedule(_Service(phone), clock: () => now);
  });

  test(
    'food commit cancels only its one-shot and deletion can restore it before delivery',
    () async {
      phone.dates[7100] = tz.TZDateTime.from(morning, tz.UTC);
      await refresh('owner-a', [breakfast(8)]);
      final id = phone.dates.keys.singleWhere((key) => key != 7100);
      expect(phone.repeating, isFalse);
      expect(phone.lastMessage, isNot(contains('Breakfast')));
      await refresh('owner-a', [breakfast(8)]);
      expect(phone.scheduledIds, [id]);
      await refresh(
        'owner-a',
        [breakfast(8)],
        recordedSlots: {breakfast(8).eligibility},
      );
      expect(phone.dates.keys, [7100]);
      await refresh('owner-a', [breakfast(8)]);
      expect(phone.scheduledIds, [id, id]);
    },
  );

  test(
    'a recorded slot stays retired after undo, time edit and restart',
    () async {
      final first = breakfast(8);
      await refresh('owner-a', [first], recordedSlots: {first.eligibility});
      expect(phone.dates, isEmpty);
      final later = breakfast(11);
      await refresh('owner-a', [later], recordedSlots: {later.eligibility});
      await refresh('owner-b', []);

      now = morning.add(const Duration(hours: 2));
      schedule = ConditionalMealSchedule(_Service(phone), clock: () => now);
      await refresh('owner-a', [later]);
      expect(phone.dates, isEmpty);
      expect(phone.scheduledIds, isEmpty);

      await refresh('owner-b', [later]);
      expect(phone.dates.values, [later.deliveryAt]);
    },
  );

  test(
    'elapsed slot stays retired after changing its time, even after restart',
    () async {
      await refresh('owner-a', [breakfast(8)]);
      final id = phone.dates.keys.single;
      now = morning.add(const Duration(hours: 2));
      phone.dates.remove(id); // Native one-shot has fired.
      schedule = ConditionalMealSchedule(_Service(phone), clock: () => now);
      await refresh('owner-a', [breakfast(10)]);
      expect(phone.dates, isEmpty);
      expect(phone.scheduledIds, [id]);
    },
  );

  test(
    'account change clears old requests before reusing their native IDs',
    () async {
      await refresh('owner-a', [breakfast(8)]);
      final id = phone.dates.keys.single;
      await refresh('owner-b', [breakfast(8)]);
      expect(phone.operations, ['schedule:$id', 'cancel:$id', 'schedule:$id']);
      await refresh(null, []);
      expect(phone.dates, isEmpty);
      await refresh('owner-a', [breakfast(8)], isCurrent: () => false);
      expect(phone.dates, isEmpty);
    },
  );

  test(
    'permission loss clears pending delivery and locale changes update generic copy',
    () async {
      await refresh('owner-a', [breakfast(8)]);
      final id = phone.dates.keys.single;
      final english = phone.lastMessage;
      await refresh('owner-a', [breakfast(8)], language: 'ar');
      expect(phone.operations, ['schedule:$id', 'cancel:$id', 'schedule:$id']);
      expect(phone.lastMessage, isNot(english));
      await refresh('owner-a', []);
      expect(phone.dates, isEmpty);
    },
  );

  test(
    'custom meal IDs survive restart and clear independently on archive',
    () async {
      const a = 'meal_0123456789ab4def8000000000000001';
      const b = 'meal_0123456789ab4def8000000000000002';
      MealReminderOccurrence custom(String id, int hour) => (
        eligibility: (dayKey: '2026-12-03', mealSlotId: id),
        deliveryAt: tz.TZDateTime(tz.UTC, 2026, 12, 3, hour),
      );
      final first = custom(a, 9);
      final second = custom(b, 10);
      final ordinary = breakfast(8);
      await refresh('owner-a', [second, ordinary, first]);
      final idsByTime = {
        for (final entry in phone.dates.entries) entry.value: entry.key,
      };
      expect(idsByTime.keys, hasLength(3));
      now = morning.add(const Duration(minutes: 1));
      schedule = ConditionalMealSchedule(_Service(phone), clock: () => now);
      await refresh('owner-a', [first, second, ordinary]);
      expect(phone.scheduledIds, hasLength(3));

      await refresh('owner-a', [second, ordinary]);
      expect(phone.dates[idsByTime[first.deliveryAt]], isNull);
      expect(phone.dates[idsByTime[second.deliveryAt]], second.deliveryAt);
      expect(phone.dates[idsByTime[ordinary.deliveryAt]], ordinary.deliveryAt);

      await refresh(
        'owner-a',
        [second, ordinary],
        recordedSlots: {second.eligibility},
      );
      expect(phone.dates.values, [ordinary.deliveryAt]);
      await refresh('owner-a', [second, ordinary]);
      expect(
        phone.dates.values,
        unorderedEquals([ordinary.deliveryAt, second.deliveryAt]),
      );
      await refresh('owner-b', []);
      expect(phone.dates, isEmpty);
    },
  );
}

class _Service extends BilNotificationService {
  _Service(this.phone) : super(phone);

  final _Phone phone;

  @override
  Future<Set<int>> pendingNotificationIds() async => phone.dates.keys.toSet();
}

class _Phone implements FlutterLocalNotificationsPlugin {
  final dates = <int, tz.TZDateTime>{};
  final scheduledIds = <int>[];
  final operations = <String>[];
  bool repeating = false;
  String lastMessage = '';

  @override
  Future<void> cancel({required int id, String? tag}) async {
    dates.remove(id);
    operations.add('cancel:$id');
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? title,
    String? body,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    dates[id] = scheduledDate;
    scheduledIds.add(id);
    operations.add('schedule:$id');
    repeating = matchDateTimeComponents != null;
    lastMessage = '$title $body';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
