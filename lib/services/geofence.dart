import 'package:flutter/widgets.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notify.dart';

/// Runs in a background isolate when the OS reports a geofence transition.
/// It only posts a notification: the employee taps it to open the app and confirm with a selfie.
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notify.init(background: true);
  final prefs = await SharedPreferences.getInstance();
  final today = DateTime.now().toIso8601String().substring(0, 10);
  if (params.event == GeofenceEvent.enter) {
    if (prefs.getString('lastArrivalPrompt') == today) return; // once per day
    await prefs.setString('lastArrivalPrompt', today);
    final now = DateTime.now();
    await prefs.setString('arrivedAt', now.toUtc().toIso8601String());
    final t = '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour < 12 ? 'AM' : 'PM'}';
    await Notify.show(1, 'Arrived at office at $t', 'Tap to confirm with fingerprint, face or selfie. Your arrival time is saved.', payload: 'checkin');
  } else if (params.event == GeofenceEvent.exit) {
    await prefs.setString('lastExit', DateTime.now().toIso8601String());
    await Notify.show(2, 'Leaving the office?', 'If you are done for the day, tap to check out. Ignore this if you are on a break.', payload: 'checkout');
  }
}

class GeofenceService {
  static const _id = 'rarevo_office';

  /// Asks for "Allow all the time" location so the OS can detect office arrival in the background.
  static Future<bool> ensurePermissions() async {
    var s = await Permission.locationWhenInUse.request();
    if (!s.isGranted) return false;
    s = await Permission.locationAlways.request();
    return s.isGranted;
  }

  static Future<bool> register({required double lat, required double lng, required double radius}) async {
    try {
      if (!await Permission.locationAlways.isGranted) return false;
      await NativeGeofenceManager.instance.initialize();
      await NativeGeofenceManager.instance.removeGeofenceById(_id).catchError((_) {});
      final zone = Geofence(
        id: _id,
        location: Location(latitude: lat, longitude: lng),
        radiusMeters: radius < 100 ? 100 : radius, // OS geofences are unreliable below ~100 m; server still checks the exact radius
        triggers: {GeofenceEvent.enter, GeofenceEvent.exit},
        iosSettings: const IosGeofenceSettings(initialTrigger: true),
        androidSettings: const AndroidGeofenceSettings(
          initialTriggers: {GeofenceEvent.enter},
          expiration: Duration(days: 3650),
          loiteringDelay: Duration(minutes: 1),
          notificationResponsiveness: Duration(seconds: 30),
        ),
      );
      await NativeGeofenceManager.instance.createGeofence(zone, geofenceTriggered);
      return true;
    } catch (e) {
      debugPrint('Geofence registration failed: $e');
      return false;
    }
  }

  static Future<void> clear() async {
    try {
      await NativeGeofenceManager.instance.removeAllGeofences();
    } catch (_) {}
  }
}
