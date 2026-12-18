/// Web app: browsers can't detect arrival in the background, so the app watches location while it is open
/// (see zone_watch.dart). These stand-ins keep the same API as the phone version.
const uiPortName = 'rarevoatt_ui';

class UiPort {
  static void listen(void Function(String) onMessage) {}
  static void close() {}
}

class GeofenceService {
  static Future<bool> ensurePermissions() async => true;
  static Future<bool> register({required double lat, required double lng, required double radius}) async => false;
  static Future<void> askBattery() async {}
  static Future<void> clear() async {}
}
