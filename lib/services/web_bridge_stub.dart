/// Android/iOS: the browser-only features below are not used.
class WebBridge {
  static bool get isIOS => false;
  static bool get isStandalone => true;
  static String get userAgent => '';
  static Future<Map<String, dynamic>> startRegistration(Map<String, dynamic> options) => throw UnsupportedError('web only');
  static Future<Map<String, dynamic>> startAuthentication(Map<String, dynamic> options) => throw UnsupportedError('web only');
  static Future<bool> webAuthnAvailable() async => false;
  static String get notificationPermission => 'granted';
  static Future<String?> pushSubscribe(String vapidKey) async => null;
  static String? launchPayload() => null;
  static Future<void> showNotification(String title, String body, String? payload) async {}
}
