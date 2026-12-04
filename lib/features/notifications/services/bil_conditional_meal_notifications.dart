part of 'bil_notification_service.dart';

extension BilConditionalMealNotifications on BilNotificationService {
  Future<tz.Location> conditionalMealPhoneZone() async {
    await initialize();
    final settings = await FlutterTimezone.getLocalTimezone();
    return tz.getLocation(settings.identifier);
  }

  Future<void> cancelConditionalMeal(int id) => _plugin.cancel(id: id);

  Future<void> scheduleConditionalMeal({
    required int id,
    required tz.TZDateTime at,
    required String languageCode,
  }) async {
    final copy = _backgroundCopy(
      _privateDailyReminderCopy,
      languageCode,
      BilBackgroundCopyKind.dailyReminder,
    );
    await _plugin.zonedSchedule(
      id: id,
      title: copy.$1,
      body: copy.$2,
      scheduledDate: at,
      notificationDetails: NotificationDetails(
        android: BilAndroidNotificationPresentation.rich(
          channelId: 'bil_daily_health',
          channelName: 'Daily reminders',
          channelDescription:
              'Private daily reminders you choose in Body Intelligence Log.',
          title: copy.$1,
          body: copy.$2,
          groupKey: BilAndroidNotificationPresentation.dailyGroupKey,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: BilNotificationPayload.forDaily(DailyReminderKind.meals),
    );
  }
}
