import 'wifi.dart';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:workmanager/workmanager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'day_state.dart';
import 'notify.dart';
import 'ota.dart';
import 'outbox.dart';
import 'zone.dart';

/// Name of the port the open app listens on, so a background arrival can pop up the check-in screen at once.
const uiPortName = 'rarevoatt_ui';

/// Runs in a background isolate when the OS reports a geofence transition. Everything here works offline:
/// office, shift and today's status come from phone storage, and server calls are queued when there is no internet.
///
/// Enter (not checked in yet): tell the server (admin sees "Reached office"), then pop up the check-in screen.
/// After check-in, enter / exit are sent to the server with a fresh GPS fix; it decides from the exact office area:
/// leaving during the shift = automatic break (or client visit), back = break ends, leaving after the shift = check-out,
/// back after check-out = extra hours.
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notify.init(background: true);
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final now = DateTime.now();
  final st = await DayState.load();
  double? lat = params.location?.latitude, lng = params.location?.longitude;

  if (params.event == GeofenceEvent.enter) {
    if (st.checkedIn) {
      await _zoneOnReturn(lat, lng);
      return;
    }
    await _arrived(prefs, st, now, lat, lng);
  } else if (params.event == GeofenceEvent.exit) {
    await prefs.setString('lastExit', now.toIso8601String());
    if (!st.checkedIn) {
      await _report('LEFT', now, lat, lng);
      return;
    }
    await _zone(now, lat, lng);
  }
}

/// Reached the office, not checked in yet: the server gets the arrival time and the check-in screen pops up.
Future<void> _arrived(SharedPreferences prefs, DayState st, DateTime now, double? lat, double? lng) async {
  final today = now.toIso8601String().substring(0, 10);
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
}

/// Android, every 15 min in the background (WorkManager): sends what is still waiting on the phone; before check-in,
/// looks whether the phone is in the office in case Android did not report the arrival; while today's day is open (checked in, or checked out with
/// possible additional hours), sends a fresh GPS fix so the server knows the phone is still in the office. No report
/// from the office for 30 min = additional hours end at the last time the phone was seen there.
@pragma('vm:entry-point')
void heartbeatDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Notify.init(background: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final st = await DayState.load();
      final now = DateTime.now();
      await _checkLocationOn(prefs, st, now);
      if (st.checkedIn) {
        await _zone(now, null, null);
      } else {
        await Outbox.flush();
        if (st.mayArrive(now)) await Api.getCached('/me/attendance/today').catchError((_) => (null, true)); // an approved client visit may have checked them in
        if ((await DayState.load()).checkedIn) return true;
        final o = st.office;
        // Not asked yet today, or asked but not confirmed: ask again (4 times at most).
        final today = now.toIso8601String().substring(0, 10);
        final asked = prefs.getString('lastArrivalPrompt') == today, n = prefs.getString('promptDay') == today ? prefs.getInt('promptCount') ?? 0 : 0;
        if (hasZone(o) && st.mayArrive(now) && n < 4) {
          final f = await _freshFix();
          final here = f != null ? !f.isMocked && insideOffice(o!, f.latitude, f.longitude, f.accuracy) == true : await _onOfficeWifi(); // no GPS indoors: the office WiFi
          if (here) {
            await prefs.setString('promptDay', today);
            await prefs.setInt('promptCount', n + 1);
            if (!asked) {
              if (f == null) await reportWifi(); // the server checks the WiFi itself, so the arrival time counts
              await _arrived(prefs, st, now, f?.latitude, f?.longitude);
            } else {
              await Notify.popup(1, 'You are not checked in yet', 'Confirm with fingerprint, face or selfie. Your arrival time is saved.', payload: 'arrived');
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Heartbeat failed: $e');
    }
    return true;
  });
}

/// Working hours and the phone's location is off or not allowed all the time: tell the employee and the admin, once a day.
Future<void> _checkLocationOn(SharedPreferences prefs, DayState st, DateTime now) async {
  if (!(st.checkedIn && !st.checkedOut) && !st.mayArrive(now)) return;
  final today = now.toIso8601String().substring(0, 10);
  if (prefs.getString('locationWarned') == today) return;
  final issue = !await Geolocator.isLocationServiceEnabled() ? 'GPS_OFF' : !await Permission.locationAlways.isGranted ? 'PERMISSION' : null;
  if (issue == null) return;
  await prefs.setString('locationWarned', today);
  await Notify.show(6, issue == 'GPS_OFF' ? 'Turn on location' : 'Allow location all the time', 'RarevoAtt cannot record when you reach or leave the office. Open the app to fix it.');
  await Api.locationProblem(issue).catchError((_) => null);
}

/// Back at the office after check-in. The OS reports this up to ~100 m before the exact office area, so the first fix is
/// often still outside: look again every 20 s (up to 5 times) until inside, then report once. Never inside = report the
/// last fix; the 15 min background check follows.
Future<void> _zoneOnReturn(double? lat, double? lng) async {
  final o = (await DayState.load()).office;
  Position? at;
  for (var i = 0; i < 5; i++) {
    final f = await _freshFix();
    if (f != null) {
      at = f;
      lat = f.latitude;
      lng = f.longitude;
      if (!hasZone(o) || outsideBy(o!, f.latitude, f.longitude) <= 15) break;
    }
    if (i < 4) await Future.delayed(const Duration(seconds: 20));
  }
  await _zone(DateTime.now(), lat, lng, fix: false, from: at);
}

/// A fresh GPS fix from the foreground tracking (no second fix needed). Returns what the server did with it.
Future<String?> reportZoneFix(DateTime at, Position p) => _zone(at, p.latitude, p.longitude, fix: false, from: p, wait: false);

/// The server says whether the WiFi the phone is on belongs to the office.
Future<bool> _onOfficeWifi() async {
  final w = await OfficeWifi.read();
  return w.bssid != null && await OfficeWifi.atOffice(ssid: w.ssid, bssid: w.bssid);
}

/// On a WiFi: tells the server which one, without GPS. Only the office WiFi counts there; any other says nothing.
/// Returns what the server did with it. Null = no WiFi, no internet, or not counted.
Future<String?> reportWifi() async {
  final b = (await OfficeWifi.read()).bssid;
  if (b == null) return null;
  try {
    if (await Api.token() == null) return null;
    await Outbox.flush();
    if ((await Outbox.items()).isNotEmpty) return null; // older reports go first
    final at = DateTime.now(), r = await Api.zone(at: at, bssid: b);
    return await _tell(r, DayState.fmt(at.hour * 60 + at.minute));
  } catch (_) {
    return null;
  }
}

/// Shows the employee what the server did with a report: checked in again, extra hours, the confirm popup.
Future<String?> _tell(dynamic r, String t) async {
  final String? action = r is Map ? r['action'] : null;
  final confirm = r is Map && r['verifyReturn'] == true;
  await Api.getCached('/me/attendance/today').catchError((_) => (null, true));
  switch (action) {
    case 'break_start': await Notify.show(2, 'Left the office at $t', 'Coming back checks you in again automatically.'); break;
    case 'break_end': if (!confirm) await Notify.show(2, 'Checked in again at $t', 'Welcome back.'); break;
    case 'ask_check_in':
      await Notify.popup(1, 'You are back at the office', 'Check in again to continue your shift.', payload: 'arrived');
      IsolateNameServer.lookupPortByName(uiPortName)?.send('arrived');
      break;
    case 'limit': await Notify.show(8, 'No check-in left today', 'You have used all check-ins your company allows in a day. Ask your admin.'); break;
    case 'checked_out': await Notify.show(4, 'Checked out automatically at $t', 'You left the office after your shift. Have a good evening!'); break;
    case 'extra_start': if (!confirm) await Notify.show(4, 'Extra hours started at $t', 'You are back in the office after your shift.'); break;
    case 'extra_end': await Notify.show(4, 'Extra hours recorded', 'You left the office at $t.'); break;
  }
  if (confirm) {
    await Notify.popup(5, 'Check in: you are back at the office', 'Back at $t. Confirm with fingerprint, face or selfie. Your time is already counting.', payload: 'return');
    IsolateNameServer.lookupPortByName(uiPortName)?.send('return');
  }
  return action;
}

/// Sends the zone change to the server (or keeps it for later) and tells the employee what happened.
/// [from]: the fix the position came from. [wait]: stay and report again while the server is still confirming.
Future<String?> _zone(DateTime at, double? lat, double? lng, {bool fix = true, Position? from, bool wait = true}) async {
  String? action;
  if (fix) {
    // OS geofences are coarse: confirm with a fresh GPS fix. One bad fix (common indoors) must not look like leaving:
    // look a second time, and if it still can't tell, report nothing now (or the position the OS gave).
    final o = (await DayState.load()).office;
    bool unsure(Position p) => hasZone(o) && outsideBy(o!, p.latitude, p.longitude) > 30 && insideOffice(o, p.latitude, p.longitude, p.accuracy) == null;
    var f = await _freshFix();
    if (f != null && unsure(f)) f = await _freshFix();
    if (f != null && !unsure(f)) { lat = f.latitude; lng = f.longitude; from = f; }
  }
  if (lat == null || lng == null) return reportWifi(); // no fix indoors: the office WiFi still shows they are here
  final st = await DayState.load();
  final o = st.office;
  final t = DayState.fmt(at.hour * 60 + at.minute);
  final out = hasZone(o) ? outsideBy(o!, lat, lng) : null;
  try {
    if (await Api.token() == null) return null;
    await Outbox.flush();
    if ((await Outbox.items()).isNotEmpty) throw OfflineException();
    var r = await Api.zone(lat: lat, lng: lng, at: at, bssid: (await OfficeWifi.read()).bssid, accuracy: from?.accuracy, mocked: from?.isMocked ?? false);
    // Just outside (or just back): the server waits a few minutes before it counts. Keep looking meanwhile; if Android
    // stops this, the server decides by itself.
    for (var i = 0; wait && i < 5 && r is Map && '${r['action']}'.startsWith('confirming'); i++) {
      await Future.delayed(const Duration(seconds: 50));
      final f = await _freshFix();
      if (f == null) continue;
      r = await Api.zone(lat: f.latitude, lng: f.longitude, bssid: (await OfficeWifi.read()).bssid, accuracy: f.accuracy, mocked: f.isMocked);
    }
    action = await _tell(r, t);
  } on OfflineException {
    // Only clear changes are kept for later (GPS drift near the edge is ignored).
    if (out == null || out <= 15 || out > 30) {
      await Outbox.addZone(at: at, lat: lat, lng: lng, accuracy: from?.accuracy, mocked: from?.isMocked ?? false);
      if (out != null && out > 30 && !st.checkedOut) await Notify.show(2, 'Left the office at $t', 'No internet. Saved on your phone and sent later.');
    }
  } catch (e) {
    debugPrint('Zone report failed: $e');
  }
  await Reminders.sync();
  return action;
}

Future<Position?> _freshFix() async {
  try {
    return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 25)));
  } catch (_) {
    // No fresh fix in time (common in the background): use the last known position only if it is a few minutes old.
    // An old one (e.g. from when they were still in the office) would wrongly say "in the office" after they left.
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && DateTime.now().difference(last.timestamp).inMinutes <= 5) return last;
    } catch (_) {}
    return null;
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
  static const _id = 'rarevo_office', _beat = 'rarevo_heartbeat';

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
      if (Platform.isAndroid) {
        await Workmanager().initialize(heartbeatDispatcher);
        await Workmanager().registerPeriodicTask(_beat, _beat, frequency: const Duration(minutes: 15));
      }
      return true;
    } catch (e) {
      debugPrint('Geofence registration failed: $e');
      return false;
    }
  }

  /// Android's battery saver stops background detection on many phones. Asks once every 3 days until it is allowed.
  static Future<void> askBattery() async {
    try {
      if (!Platform.isAndroid || isPlayStore || await Permission.ignoreBatteryOptimizations.isGranted) return;
      final prefs = await SharedPreferences.getInstance();
      final last = DateTime.tryParse(prefs.getString('batteryAsked') ?? '');
      if (last != null && DateTime.now().difference(last).inDays < 3) return;
      await prefs.setString('batteryAsked', DateTime.now().toIso8601String());
      await Permission.ignoreBatteryOptimizations.request();
    } catch (e) {
      debugPrint('Battery permission failed: $e');
    }
  }

  static Future<void> clear() async {
    try {
      await NativeGeofenceManager.instance.removeAllGeofences();
    } catch (_) {}
    try {
      if (Platform.isAndroid) await Workmanager().cancelByUniqueName(_beat);
    } catch (_) {}
  }
}
