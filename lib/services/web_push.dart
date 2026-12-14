import 'dart:convert';
import 'api.dart';
import 'platform.dart';
import 'web_bridge.dart';

/// Web app push notifications (shift reminders, check-in results, admin messages), sent by the server.
class WebPush {
  /// Browsers only allow asking after a tap: call from a button.
  static Future<bool> enable() async {
    if (!isWeb) return true;
    final key = (await Api.get('/web/push-key'))['key'] as String?;
    if (key == null) return false;
    final sub = await WebBridge.pushSubscribe(key);
    if (sub == null) return false;
    await Api.post('/me/push', {'subscription': jsonDecode(sub)});
    return true;
  }

  /// Already allowed: refresh the subscription on this device (it can change).
  static Future<void> resubscribe() async {
    if (isWeb && WebBridge.notificationPermission == 'granted') await enable().catchError((_) => false);
  }

  static bool get needsPermission => isWeb && WebBridge.notificationPermission == 'default';
}
