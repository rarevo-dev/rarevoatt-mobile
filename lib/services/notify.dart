import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'ota.dart';
import 'web_bridge.dart';

/// Local notifications. Tapping an arrival / shift / check-out notification opens the Attendance tab.
///
/// Arrival and shift-start notifications are "full-screen": like an incoming call they pop up over the
/// lock screen and open the check-in screen, so the employee doesn't have to find and tap them.
class Notify {
  static final plugin = FlutterLocalNotificationsPlugin();
  static final ValueNotifier<String?> openPayload = ValueNotifier(null);

  static const _channel = AndroidNotificationDetails('attendance', 'Attendance',
      channelDescription: 'Office arrival and check-out prompts', importance: Importance.max, priority: Priority.high, color: Color(0xFF16845B));

  /// Pops up over the lock screen and opens the app (Android full-screen intent).
  static const _popup = AndroidNotificationDetails('attendance_popup', 'Check-in popups',
      channelDescription: 'Pops up the check-in screen when you reach the office or your shift starts',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      fullScreenIntent: true,
      autoCancel: true,
      color: Color(0xFF16845B));

  static const _reminder = AndroidNotificationDetails('attendance_reminders', 'Shift reminders',
      channelDescription: 'Check-in and check-out reminders at your shift times', importance: Importance.max, priority: Priority.high, color: Color(0xFF16845B));

  static bool _tzReady = false;

  static Future<void> init({bool background = false}) async {
    if (kIsWeb) {
      openPayload.value = WebBridge.launchPayload(); // the service worker opens /app/?n=<type> on a tap
      return;
    }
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
    if (kIsWeb) return; // the web app asks from a button (browsers require a tap)
    final android = plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    // Android 14+: allow popping up over the lock screen (asked once; the user can change it in settings).
    if (!isPlayStore) await android?.requestFullScreenIntentPermission().catchError((_) => false);
    await plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true, badge: true);
  }

  static Future<void> show(int id, String title, String body, {String? payload}) async {
    if (kIsWeb) return WebBridge.showNotification(title, body, payload);
    await plugin.show(id, title, body, const NotificationDetails(android: _channel, iOS: DarwinNotificationDetails(presentSound: true)), payload: payload);
  }

  /// Full-screen popup (arrival at the office).
  static Future<void> popup(int id, String title, String body, {String? payload}) async => kIsWeb ? show(id, title, body, payload: payload) : plugin.show(id, title, body,
      const NotificationDetails(android: _popup, iOS: DarwinNotificationDetails(presentSound: true, interruptionLevel: InterruptionLevel.timeSensitive)),
      payload: payload);

  static void _ensureTz(String zone) {
    if (!_tzReady) {
      tzdata.initializeTimeZones();
      _tzReady = true;
    }
    try {
      tz.setLocalLocation(tz.getLocation(zone));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    }
  }

  /// Schedules a notification at a wall-clock time in the office time zone. Works with no internet.
  static Future<void> scheduleAt(int id, DateTime local, String zone, String title, String body, {String? payload, bool fullScreen = false}) async {
    if (kIsWeb) return; // the server sends shift reminders to the web app as push notifications
    _ensureTz(zone);
    final at = tz.TZDateTime(tz.local, local.year, local.month, local.day, local.hour, local.minute);
    if (at.isBefore(tz.TZDateTime.now(tz.local))) return;
    await plugin.zonedSchedule(id, title, body, at,
        NotificationDetails(android: fullScreen ? _popup : _reminder, iOS: const DarwinNotificationDetails(presentSound: true)),
        payload: payload,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
  }

  static Future<void> cancel(int id) async { if (!kIsWeb) await plugin.cancel(id); }
}
