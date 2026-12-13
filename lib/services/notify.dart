import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Local notifications. Tapping an arrival / check-out notification opens the Attendance tab.
class Notify {
  static final plugin = FlutterLocalNotificationsPlugin();
  static final ValueNotifier<String?> openPayload = ValueNotifier(null);

  static const _channel = AndroidNotificationDetails('attendance', 'Attendance',
      channelDescription: 'Office arrival and check-out prompts', importance: Importance.max, priority: Priority.high, color: Color(0xFF16845B));

  static Future<void> init({bool background = false}) async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
    );
    await plugin.initialize(settings, onDidReceiveNotificationResponse: (r) => openPayload.value = r.payload);
    if (!background) {
      final launch = await plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) openPayload.value = launch!.notificationResponse?.payload;
    }
  }

  static Future<void> requestPermission() async {
    await plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    await plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true, badge: true);
  }

  static Future<void> show(int id, String title, String body, {String? payload}) =>
      plugin.show(id, title, body, const NotificationDetails(android: _channel, iOS: DarwinNotificationDetails(presentSound: true)), payload: payload);
}
