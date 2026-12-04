import 'dart:async';

import 'package:body_intelligence_log/features/notifications/domain/community_push_delivery_categories.dart';
import 'package:body_intelligence_log/features/notifications/domain/community_push_preferences.dart';
import 'package:body_intelligence_log/features/notifications/domain/daily_reminder.dart';
import 'package:body_intelligence_log/features/notifications/domain/notification_delivery_preferences.dart';
import 'package:body_intelligence_log/features/notifications/presentation/notification_settings_page.dart';
import 'package:body_intelligence_log/features/notifications/services/bil_notification_service.dart';
import 'package:body_intelligence_log/features/notifications/services/community_push_service.dart';
import 'package:body_intelligence_log/features/notifications/services/daily_reminder_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('permission probe failure does not hide saved reminders', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: NotificationSettingsPage(
            reminderStore: _ReminderStore(),
            deliveryStore: _DeliveryStore(),
            notificationService: _NotificationService(probeFails: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Saved setting could not be loaded. Tap to retry.'),
      findsNothing,
    );
    expect(
      find.text('Permission status is unavailable. Check phone settings.'),
      findsOneWidget,
    );
    expect(find.text('Open settings'), findsOneWidget);
    expect(find.byKey(const Key('add-reminder')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('daily-reminder-weight')),
      450,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('daily-reminder-weight')), findsOneWidget);
  });

  testWidgets('pending request is reported as scheduled on this phone', (
    tester,
  ) async {
    const reminder = DailyReminder(
      kind: DailyReminderKind.weight,
      hour: 8,
      minute: 0,
      enabled: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: NotificationSettingsPage(
            reminderStore: _ReminderStore(reminders: const [reminder]),
            deliveryStore: _DeliveryStore(),
            notificationService: _NotificationService(pendingIds: const {7100}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('daily-reminder-status-weight')),
      450,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.byKey(const Key('daily-reminder-status-weight')),
      findsOneWidget,
    );
    expect(find.text('Scheduled on this phone'), findsOneWidget);
  });

  testWidgets('sensitive preview stays in place until the server verifies it', (
    tester,
  ) async {
    final pushService = _PreviewPushService();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: NotificationSettingsPage(
            reminderStore: _ReminderStore(),
            deliveryStore: _DeliveryStore(),
            notificationService: _NotificationService(),
            communityPushService: pushService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.byKey(const Key('sensitive-lock-screen-preview'));
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    final messageCategory = find.descendant(
      of: find.byKey(const Key('notification-category-newMessage')),
      matching: find.byType(CheckboxListTile),
    );
    final unavailable = find.descendant(
      of: row,
      matching: find.byTooltip('Saved preference unavailable'),
    );
    await tester.scrollUntilVisible(
      row,
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final rowRect = tester.getRect(row);
    expect(tester.widget<Switch>(toggle).value, isFalse);

    final write = Completer<void>();
    final readback = Completer<CommunityPushPreferences>();
    pushService.pendingWrite = write.future;
    pushService.pendingRead = readback.future;
    await tester.tap(toggle);
    await tester.pump();
    expect(pushService.writes, [true]);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(tester.getRect(row), rowRect);

    write.complete();
    await tester.pump();
    expect(pushService.readCount, 2);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(tester.widget<CheckboxListTile>(messageCategory).value, isTrue);
    expect(tester.widget<CheckboxListTile>(messageCategory).onChanged, isNull);
    expect(tester.getRect(row), rowRect);

    readback.complete(
      const CommunityPushPreferences(
        enabled: false,
        timeZone: 'UTC',
        providerReady: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(unavailable, findsOneWidget);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(pushService.writes, [true]);

    pushService.pendingRead = Future.value(
      const CommunityPushPreferences(
        enabled: false,
        timeZone: 'Asia/Amman',
        sensitivePreviewAllowed: true,
      ),
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(unavailable, findsNothing);
    expect(pushService.writes, [true]);
  });
  testWidgets('an unreadable preview can be retried without writing consent', (
    tester,
  ) async {
    final pushService = _PreviewPushService()
      ..pendingRead = Future.value(
        const CommunityPushPreferences(
          enabled: true,
          timeZone: 'Asia/Amman',
          sensitivePreviewAllowed: null,
        ),
      );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: NotificationSettingsPage(
            reminderStore: _ReminderStore(),
            deliveryStore: _DeliveryStore(),
            notificationService: _NotificationService(),
            communityPushService: pushService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.byKey(const Key('sensitive-lock-screen-preview'));
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    final unavailable = find.descendant(
      of: row,
      matching: find.byTooltip('Saved preference unavailable'),
    );
    await tester.scrollUntilVisible(
      row,
      350,
      scrollable: find.byType(Scrollable).first,
    );
    final label = find.text('Allow sensitive previews');
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    expect(label.hitTestable(), findsOneWidget);
    final rowRect = tester.getRect(row);
    expect(unavailable, findsOneWidget);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(pushService.writes, isEmpty);

    pushService.pendingRead = Future.value(
      const CommunityPushPreferences(
        enabled: true,
        timeZone: 'Asia/Amman',
        sensitivePreviewAllowed: true,
      ),
    );
    await tester.tap(label);
    await tester.pumpAndSettle();

    expect(pushService.readCount, 2);
    expect(pushService.writes, isEmpty);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(tester.widget<Switch>(toggle).onChanged, isNotNull);
    expect(tester.getRect(row), rowRect);
  });
}

class _PreviewPushService implements CommunityPushService {
  final writes = <bool>[];
  int readCount = 0;
  Future<void>? pendingWrite;
  Future<CommunityPushPreferences>? pendingRead;

  @override
  Future<CommunityPushPreferences> loadPreferences() async {
    readCount++;
    return await pendingRead ??
        const CommunityPushPreferences(
          enabled: true,
          timeZone: 'Asia/Amman',
          deliveryCategories: CommunityPushDeliveryCategories(
            ownerId: 'owner',
            initialized: true,
            revision: 1,
            desired: {NotificationCategory.newMessage},
            effective: {NotificationCategory.newMessage},
            synchronized: true,
          ),
        );
  }

  @override
  Future<void> setSensitivePreviewAllowed(bool allowed) async {
    writes.add(allowed);
    await pendingWrite;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReminderStore extends DailyReminderStore {
  _ReminderStore({this.reminders = DailyReminderStore.defaults});

  final List<DailyReminder> reminders;

  @override
  Future<List<DailyReminder>> load() async => reminders;

  @override
  Future<void> save(List<DailyReminder> reminders) async {}
}

class _DeliveryStore extends NotificationDeliveryPreferencesStore {
  @override
  Future<NotificationDeliveryPreferences> load() async =>
      const NotificationDeliveryPreferences();

  @override
  Future<void> save(NotificationDeliveryPreferences value) async {}
}

class _NotificationService extends BilNotificationService {
  _NotificationService({this.probeFails = false, this.pendingIds = const {}})
    : super(FlutterLocalNotificationsPlugin());

  final bool probeFails;
  final Set<int> pendingIds;

  @override
  Future<BilNotificationPermissionState> permissionState() async {
    if (probeFails) throw StateError('platform permission channel unavailable');
    return BilNotificationPermissionState.granted;
  }

  @override
  Future<Set<int>> pendingNotificationIds() async => pendingIds;
}
