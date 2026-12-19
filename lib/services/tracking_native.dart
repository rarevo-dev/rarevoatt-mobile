import 'dart:async';
import 'dart:io' show Platform;
import 'package:geolocator/geolocator.dart';
import 'day_state.dart';
import 'geofence_native.dart' show reportWifi, reportZoneFix;
import 'wifi.dart';
import 'zone.dart';

/// Android, while today's day is open (checked in, or additional hours running): a foreground location service
/// (notification "RarevoAtt - attendance active") checks the location every 2 minutes (admin setting). Leaving or coming back is confirmed
/// with a second fix and sent at once; otherwise the server gets a report every 5 minutes, by the WiFi alone when there is no GPS fix indoors. The WiFi is checked every minute: when the office WiFi changes or drops, a GPS fix is taken and sent at once. The server decides from the
/// exact office area: leaving = checked out (or the break / extra-hours rules), still inside = keep working.
/// Stops after check-out. The web app (iPhone) cannot run this in the background.
class Tracking {
  static StreamSubscription<Position>? _sub;
  static Timer? _wifiTimer;
  static String? _lastBssid;
  static bool _wifiKnown = false;
  static bool? _inside; // last known: in the office area or not
  static DateTime? _sentAt;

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

  /// Minutes between two looks, from the office's detection settings.
  static Future<int> _every() async {
    final t = await DayState.cached('/me/attendance/today');
    return ((t?['detection']?['retryMinutes'] as num?)?.round() ?? 2).clamp(1, 15);
  }

  static Future<void> _start() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return;
      _sub = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          intervalDuration: Duration(minutes: await _every()),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'RarevoAtt - attendance active',
            notificationText: 'Detects when you leave or come back to the office while you are checked in.',
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).listen((p) => _send(p), onError: (_) {});
      _wifiKnown = false;
      _inside = null;
      _sentAt = null;
      _wifiTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkWifi());
    } catch (_) {
      await stop();
    }
  }

  static Future<void> _send(Position p) async {
    // Only a fresh fix (a cached old one could wrongly say "in the office").
    if (DateTime.now().difference(p.timestamp).inMinutes > 5) return;
    final o = (await DayState.load()).office, was = _inside;
    if (hasZone(o)) {
      var now = insideOffice(o!, p.latitude, p.longitude, p.accuracy);
      final changed = now != null && _inside != null && now != _inside;
      if (changed && now == false) {
        // One wrong fix must not check anyone out: look again before saying they left.
        final again = await _fix();
        if (again == null) return;
        now = insideOffice(o, again.latitude, again.longitude, again.accuracy);
        if (now != false) return;
        p = again;
      }
      final due = _sentAt == null || DateTime.now().difference(_sentAt!).inSeconds >= 290;
      if (!changed && !due) return;
      if (now == null && outsideBy(o, p.latitude, p.longitude) > 30) return; // too inaccurate to tell
      _inside = now ?? _inside;
    }
    _sentAt = DateTime.now();
    final action = await reportZoneFix(_sentAt!, p);
    if (action != null && action.startsWith('confirming')) _inside = was; // not decided yet: the next look reports again
    if (!await _dayOpen()) await stop(); // checked out by the server (left the office)
  }

  /// WiFi changed or dropped: take a GPS fix now and send it.
  static Future<void> _checkWifi() async {
    final b = (await OfficeWifi.read()).bssid;
    final changed = _wifiKnown && b != _lastBssid;
    _lastBssid = b;
    _wifiKnown = true;
    // On a WiFi: say so right away when it is a new one, and whenever nothing was sent for 5 minutes (no GPS indoors).
    final quiet = _sentAt == null || DateTime.now().difference(_sentAt!).inSeconds >= 290;
    if (b != null && (changed || quiet)) {
      final action = await reportWifi();
      if (action != null) {
        _sentAt = DateTime.now();
        if (action == 'break_end' || action == 'extra_start') _inside = true;
      }
    }
    if (!changed) return;
    final p = await _fix();
    if (p != null) await _send(p);
  }

  static Future<Position?> _fix() async {
    try {
      return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 30)));
    } catch (_) {
      return null;
    }
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _wifiTimer?.cancel();
    _wifiTimer = null;
  }
}
