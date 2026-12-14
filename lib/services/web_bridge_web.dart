import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

@JS('SimpleWebAuthnBrowser.startRegistration')
external JSPromise<JSAny?> _startRegistration(JSAny options);
@JS('SimpleWebAuthnBrowser.startAuthentication')
external JSPromise<JSAny?> _startAuthentication(JSAny options);
@JS('SimpleWebAuthnBrowser.platformAuthenticatorIsAvailable')
external JSPromise<JSBoolean> _platformAuthenticatorIsAvailable();
@JS('rvaPushSubscribe')
external JSPromise<JSString?> _pushSubscribe(JSString vapidKey);
@JS('rvaShowNotification')
external JSPromise<JSAny?> _show(JSString title, JSString body, JSString payload);
@JS('JSON.stringify')
external JSString _jsonStringify(JSAny? o);
@JS('rvaIsStandalone')
external JSBoolean _isStandalone();
@JS('rvaNotificationPermission')
external JSString _notificationPermission();

/// Browser features for the web app: Face ID / Touch ID passkeys (WebAuthn), push, install state.
/// The JavaScript side lives in web/index.html of the rarevoatt-pwa repo.
class WebBridge {
  static String get userAgent => web.window.navigator.userAgent;
  static bool get isIOS => RegExp(r'iPhone|iPad|iPod').hasMatch(userAgent) || (userAgent.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1);

  /// Opened from the home screen icon (installed PWA) rather than a browser tab.
  static bool get isStandalone {
    try { return _isStandalone().toDart; } catch (_) { return web.window.matchMedia('(display-mode: standalone)').matches; }
  }

  static Future<Map<String, dynamic>> startRegistration(Map<String, dynamic> options) async {
    final r = await _startRegistration({'optionsJSON': options}.jsify()!).toDart;
    return Map<String, dynamic>.from(jsonDecode(_stringify(r)));
  }

  static Future<Map<String, dynamic>> startAuthentication(Map<String, dynamic> options) async {
    final r = await _startAuthentication({'optionsJSON': options}.jsify()!).toDart;
    return Map<String, dynamic>.from(jsonDecode(_stringify(r)));
  }

  static Future<bool> webAuthnAvailable() async {
    try {
      return (await _platformAuthenticatorIsAvailable().toDart).toDart;
    } catch (_) {
      return false;
    }
  }

  /// "granted", "denied", "default" or "unsupported".
  static String get notificationPermission {
    try { return _notificationPermission().toDart; } catch (_) { return 'unsupported'; }
  }

  /// Asks for notification permission (must follow a tap) and returns the push subscription as JSON.
  static Future<String?> pushSubscribe(String vapidKey) async => (await _pushSubscribe(vapidKey.toJS).toDart)?.toDart;

  /// A notification tap opens /app/?n=<type>; returns that type once.
  static String? launchPayload() {
    final n = Uri.base.queryParameters['n'];
    if (n != null) web.window.history.replaceState(null, '', Uri.base.replace(queryParameters: {}).toString().replaceAll('?', ''));
    return n;
  }

  static String _stringify(JSAny? o) => _jsonStringify(o).toDart;

  /// Shows a notification through the service worker.
  static Future<void> showNotification(String title, String body, String? payload) async {
    try { await _show(title.toJS, body.toJS, (payload ?? '').toJS).toDart; } catch (_) {}
  }
}
