import 'package:flutter/widgets.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'notify.dart';
import 'outbox.dart';

/// Runs in a background isolate when the OS reports a geofence transition.
/// Tells the server right away (so the admin's live dashboard shows "Reached office · waiting for verification"),
/// saving it for later if there is no internet, then posts a notification the employee taps to confirm.
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notify.init(background: true);
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final now = DateTime.now();
  final today = now.toIso8601String().substring(0, 10);
  final lat = params.location?.latitude, lng = params.location?.longitude;
  if (params.event == GeofenceEvent.enter) {
    final firstToday = prefs.getString('lastArrivalPrompt') != today;
    await prefs.setString('lastArrivalPrompt', today);
    if (firstToday || prefs.getString('lastExit')?.startsWith(today) == true) {
      await prefs.setString('arrivedAt', now.toUtc().toIso8601String());
    }
    await _report('ARRIVED', now, lat, lng);
    if (!firstToday) return; // notify once per day
    final t = '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour < 12 ? 'AM' : 'PM'}';
    await Notify.show(1, 'Arrived at office at $t', 'Tap to confirm with fingerprint, face or selfie. Your arrival time is saved.', payload: 'checkin');
  } else if (params.event == GeofenceEvent.exit) {
    await prefs.setString('lastExit', now.toIso8601String());
    await _report('LEFT', now, lat, lng);
    await Notify.show(2, 'Leaving the office?', 'If you are done for the day, tap to check out. Ignore this if you are on a break.', payload: 'checkout');
  }
}

/// Sends a presence change, or keeps it in the outbox when the server can't be reached.
Future<void> _report(String stage, DateTime at, double? lat, double? lng) async {
  try {
    if (await Api.token() == null) return;
    await Outbox.flush(); // anything older goes first
    if ((await Outbox.items()).isNotEmpty) throw OfflineException();
    await Api.presence(stage, at: at, lat: lat, lng: lng);
  } on OfflineException {
    await Outbox.addPresence(stage, at: at, lat: lat, lng: lng);
  } catch (e) {
    debugPrint('Presence $stage not sent: $e');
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
