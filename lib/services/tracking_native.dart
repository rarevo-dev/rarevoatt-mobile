import 'dart:async';
import 'dart:io' show Platform;
import 'package:geolocator/geolocator.dart';
import 'day_state.dart';
import 'geofence_native.dart' show reportZoneFix;
import 'wifi.dart';

/// Android, while today's day is open (checked in, or additional hours running): a foreground location service
/// (notification "RarevoAtt - attendance active") sends the location every 10 minutes, and the WiFi is checked every
/// minute: when the office WiFi changes or drops, a GPS fix is taken and sent at once. The server decides from the
/// exact office area: leaving = checked out (or the break / extra-hours rules), still inside = keep working.
/// Stops after check-out. The web app (iPhone) cannot run this in the background.
class Tracking {
  static StreamSubscription<Position>? _sub;
  static Timer? _wifiTimer;
  static String? _lastBssid;
  static bool _wifiKnown = false;

  static bool get running => _sub != null;

  /// Starts or stops tracking to match today's state (call after loading today, after a punch, on resume).
  static Future<void> sync() async {
    if (!Platform.isAndroid) return;
    final active = await _dayOpen();
    if (active && !running) await _start();
    if (!active && running) await stop();
  }

  static Future<bool> _dayOpen() async {
    final st = await DayState.load();
    if (!st.checkedIn) return false;
    if (!st.checkedOut) return true;
    // Checked out: still tracking while additional hours run.
    final t = await DayState.cached('/me/attendance/today');
    final evs = ((t?['record']?['events'] as List?) ?? const []).cast<Map>();
    final lastX = evs.lastWhere((e) => e['type'] == 'EXTRA_IN' || e['type'] == 'EXTRA_OUT', orElse: () => const {});
    return lastX['type'] == 'EXTRA_IN';
  }

  static Future<void> _start() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return;
      _sub = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          intervalDuration: const Duration(minutes: 10),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'RarevoAtt - attendance active',
            notificationText: 'Checking your office location every 10 minutes while you are checked in.',
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).listen((p) => _send(p), onError: (_) {});
      _wifiKnown = false;
      _wifiTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkWifi());
    } catch (_) {
      await stop();
    }
  }

  static Future<void> _send(Position p) async {
    // Only a fresh fix (a cached old one could wrongly say "in the office").
    if (DateTime.now().difference(p.timestamp).inMinutes > 5) return;
    await reportZoneFix(DateTime.now(), p.latitude, p.longitude);
    if (!await _dayOpen()) await stop(); // checked out by the server (left the office)
  }

  /// WiFi changed or dropped: take a GPS fix now and send it.
  static Future<void> _checkWifi() async {
    final b = (await OfficeWifi.read()).bssid;
    final changed = _wifiKnown && b != _lastBssid;
    _lastBssid = b;
    _wifiKnown = true;
    if (!changed) return;
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 30)));
      await _send(p);
    } catch (_) {}
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _wifiTimer?.cancel();
    _wifiTimer = null;
  }
}
