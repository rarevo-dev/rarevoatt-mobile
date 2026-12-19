import 'wifi.dart';
import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'api.dart';
import 'day_state.dart';
import 'outbox.dart';
import 'zone.dart';

/// Web app: while the app is open, watches the location and does what the phone's background geofence does.
/// Before check-in: reaching the office -> tell the server and show the check-in popup.
/// After check-in: leaving / coming back is sent to the server, which starts or ends an automatic break,
/// checks out after the shift, or counts extra hours. A report is also sent every 5 minutes so the server
/// knows the app is open (it alerts the admin when reports stop).
class ZoneWatch {
  static StreamSubscription<Position>? _sub;
  static Timer? _beat;
  static bool? _inside;
  static DateTime? _lastArrival, _lastReport;
  static void Function()? _onArrived;

  /// Latest position seen while the app is open, so check-in doesn't wait for a new GPS fix.
  static Position? last;
  static DateTime? lastAt;
  static Position? get fresh => last != null && lastAt != null && DateTime.now().difference(lastAt!).inSeconds < 30 ? last : null;

  static void start(void Function() onArrived) {
    _sub?.cancel();
    _beat?.cancel();
    _inside = null;
    _onArrived = onArrived;
    _now();
    _sub = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10))
        .listen(_onPosition, onError: (_) {});
    // The stream is quiet when the phone does not move: read the position every 5 minutes anyway.
    _beat = Timer.periodic(const Duration(minutes: 5), (_) => _now());
  }

  /// Called when the app comes back to the screen: check right away (the phone may have left while it was closed).
  static void resume() {
    if (_sub != null) _now(force: true);
  }

  static void _now({bool force = false}) {
    if (force) _lastReport = null;
    Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)))
        .then(_onPosition, onError: (_) {});
  }

  static void stop() {
    _sub?.cancel();
    _beat?.cancel();
    _sub = null;
    _beat = null;
    _inside = null;
  }

  static Future<void> _onPosition(Position p) async {
    last = p;
    lastAt = DateTime.now();
    final st = await DayState.load();
    final o = st.office;
    if (!hasZone(o)) return;
    final out = outsideBy(o!, p.latitude, p.longitude);
    // GPS drifts at the edge: inside within 15 m, left beyond 30 m, in between keep the last state.
    final inside = out <= 15 ? true : out > 30 ? false : _inside;
    final was = _inside;
    _inside = inside;

    if (!st.checkedIn) {
      if (inside == true && was != true) {
        if (_lastArrival != null && DateTime.now().difference(_lastArrival!).inMinutes < 10) return;
        _lastArrival = DateTime.now();
        try {
          await Api.presence('ARRIVED', lat: p.latitude, lng: p.longitude);
        } on OfflineException {
          await Outbox.addPresence('ARRIVED', at: DateTime.now(), lat: p.latitude, lng: p.longitude);
        } catch (_) {}
        _onArrived?.call();
      } else if (inside == false && was == true) {
        Api.presence('LEFT', lat: p.latitude, lng: p.longitude).catchError((_) => null);
      }
      return;
    }

    // Checked in (or checked out, for extra hours): report on every change, otherwise every 5 minutes.
    final changed = inside != null && was != null && inside != was;
    final due = _lastReport == null || DateTime.now().difference(_lastReport!).inMinutes >= 5;
    if (!changed && !due) return;
    _lastReport = DateTime.now();
    final now = DateTime.now();
    try {
      await Outbox.flush();
      final r = await Api.zone(lat: p.latitude, lng: p.longitude, bssid: (await OfficeWifi.read()).bssid, accuracy: p.accuracy, mocked: p.isMocked);
      final action = r is Map ? r['action'] : null;
      if (action == 'ask_check_in') _onArrived?.call(); // back after checking out: show the check-in popup
      if ('$action'.startsWith('confirming')) {
        // Not decided yet: look again in a minute.
        _inside = was;
        _lastReport = null;
        Timer(const Duration(minutes: 1), () { if (_sub != null) _now(); });
        return;
      }
      if (action != null && action != 'none' && action != 'presence') {
        await Api.getCached('/me/attendance/today').catchError((_) => (null, true));
        Outbox.synced.value++; // screens reload
      }
    } on OfflineException {
      if (changed) await Outbox.addZone(at: now, lat: p.latitude, lng: p.longitude, accuracy: p.accuracy, mocked: p.isMocked);
    } catch (_) {}
  }
}
