import 'dart:isolate';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'day_state.dart';
import 'notify.dart';
import 'outbox.dart';

/// Name of the port the open app listens on, so a background arrival can pop up the check-in screen at once.
const uiPortName = 'rarevoatt_ui';

/// Runs in a background isolate when the OS reports a geofence transition. Everything here works offline:
/// office, shift and today's status come from phone storage, and server calls are queued when there is no internet.
///
/// Enter (not checked in yet): tell the server (admin sees "Reached office"), then pop up the check-in screen.
/// Exit after the shift has ended while checked in: check out automatically.
/// Exit earlier while checked in: ask whether they are leaving (could be a break).
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notify.init(background: true);
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final now = DateTime.now();
  final today = now.toIso8601String().substring(0, 10);
  final st = await DayState.load();
  double? lat = params.location?.latitude, lng = params.location?.longitude;

  if (params.event == GeofenceEvent.enter) {
    if (st.checkedIn) return; // back from a break or already done: nothing to ask
    final firstToday = prefs.getString('lastArrivalPrompt') != today;
    await prefs.setString('lastArrivalPrompt', today);
    if (firstToday || prefs.getString('lastExit')?.startsWith(today) == true) {
      await prefs.setString('arrivedAt', now.toUtc().toIso8601String());
    }
    await _report('ARRIVED', now, lat, lng);
    final office = st.office?['name'] ?? 'the office';
    // Full-screen notification opens the check-in screen. If the app is already on screen it shows the popup
    // directly (and removes the notification).
    await Notify.popup(1, 'You reached $office at ${DayState.fmt(now.hour * 60 + now.minute)}', 'Check in now with fingerprint, face or selfie. Your arrival time is saved.', payload: 'arrived');
    IsolateNameServer.lookupPortByName(uiPortName)?.send('arrived');
  } else if (params.event == GeofenceEvent.exit) {
    await prefs.setString('lastExit', now.toIso8601String());
    if (!st.checkedIn) {
      await _report('LEFT', now, lat, lng);
      return;
    }
    if (st.checkedOut) return;
    if (st.afterShiftEnd(now)) {
      // Confirm with a fresh GPS fix so GPS drift while still inside doesn't check anyone out.
      final fix = await _freshFix();
      if (fix != null) { lat = fix.latitude; lng = fix.longitude; }
      final o = st.office;
      if (o != null && lat != null && lng != null && o['latitude'] != null) {
        final d = Geolocator.distanceBetween(lat, lng, (o['latitude'] as num).toDouble(), (o['longitude'] as num).toDouble());
        if (d <= (o['radiusM'] as num).toDouble()) return; // still inside
      }
      if (lat == null || lng == null) {
        await Notify.show(2, 'Leaving the office?', 'Your shift has ended. Tap to check out.', payload: 'checkout');
        return;
      }
      await _autoCheckOut(now, lat, lng);
    } else {
      await Notify.show(2, 'Leaving the office?', 'If you are done for the day, tap to check out. Ignore this if you are on a break.', payload: 'checkout');
    }
  }
}

Future<Position?> _freshFix() async {
  try {
    return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 25)));
  } catch (_) {
    try { return await Geolocator.getLastKnownPosition(); } catch (_) { return null; }
  }
}

Future<void> _autoCheckOut(DateTime at, double lat, double lng) async {
  final t = DayState.fmt(at.hour * 60 + at.minute);
  try {
    if (await Api.token() == null) return;
    await Outbox.flush();
    if ((await Outbox.items()).isNotEmpty) throw OfflineException();
    await Api.punch(type: 'CHECK_OUT', lat: lat, lng: lng, source: 'geofence');
    await Api.getCached('/me/attendance/today').catchError((_) => (null, true));
    await Notify.show(4, 'Checked out automatically at $t', 'You left the office after your shift. Have a good evening!');
  } on OfflineException {
    await Outbox.addPunch(type: 'CHECK_OUT', lat: lat, lng: lng, source: 'geofence', at: at);
    await Notify.show(4, 'Checked out automatically at $t', 'Saved on your phone. It will be sent when you have internet.');
  } on ApiException catch (e) {
    await Notify.show(2, 'Please check out', '${e.message}. Tap to check out.', payload: 'checkout');
  } catch (e) {
    debugPrint('Auto check-out failed: $e');
  }
  await Reminders.sync();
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

/// Lets the open app receive "arrived" from the background isolate.
class UiPort {
  static ReceivePort? _port;
  static void listen(void Function(String) onMessage) {
    IsolateNameServer.removePortNameMapping(uiPortName);
    _port?.close();
    _port = ReceivePort();
    IsolateNameServer.registerPortWithName(_port!.sendPort, uiPortName);
    _port!.listen((m) => onMessage('$m'));
  }

  static void close() {
    IsolateNameServer.removePortNameMapping(uiPortName);
    _port?.close();
    _port = null;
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
