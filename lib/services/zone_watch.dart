import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'api.dart';
import 'day_state.dart';
import 'notify.dart';
import 'outbox.dart';

/// Web app: while the app is open, watches the location and does what the phone's background geofence does:
/// reaching the office -> tell the server and show the check-in popup; leaving after the shift -> check out.
class ZoneWatch {
  static StreamSubscription<Position>? _sub;
  static bool? _inside;
  static DateTime? _lastArrival;

  /// Latest position seen while the app is open, so check-in doesn't wait for a new GPS fix.
  static Position? last;
  static DateTime? lastAt;
  static Position? get fresh => last != null && lastAt != null && DateTime.now().difference(lastAt!).inSeconds < 30 ? last : null;

  static void start(void Function() onArrived) {
    _sub?.cancel();
    _inside = null;
    // Check the current position right away, then follow movement.
    Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)))
        .then((p) => _onPosition(p, onArrived), onError: (_) {});
    _sub = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 15))
        .listen((p) => _onPosition(p, onArrived), onError: (_) {});
  }

  static void stop() {
    _sub?.cancel();
    _sub = null;
    _inside = null;
  }

  static Future<void> _onPosition(Position p, void Function() onArrived) async {
    last = p;
    lastAt = DateTime.now();
    final st = await DayState.load();
    final o = st.office;
    if (o == null || o['latitude'] == null) return;
    final d = Geolocator.distanceBetween(p.latitude, p.longitude, (o['latitude'] as num).toDouble(), (o['longitude'] as num).toDouble());
    final r = (o['radiusM'] as num).toDouble();
    final inside = d <= r;
    final was = _inside;
    _inside = inside;
    if (inside && was != true && !st.checkedIn) {
      // Once per 10 minutes at most (GPS can bounce at the edge).
      if (_lastArrival != null && DateTime.now().difference(_lastArrival!).inMinutes < 10) return;
      _lastArrival = DateTime.now();
      try {
        await Api.presence('ARRIVED', lat: p.latitude, lng: p.longitude);
      } on OfflineException {
        await Outbox.addPresence('ARRIVED', at: DateTime.now(), lat: p.latitude, lng: p.longitude);
      } catch (_) {}
      onArrived();
    } else if (!inside && was == true && d > r + 30) {
      if (!st.checkedIn) {
        Api.presence('LEFT', lat: p.latitude, lng: p.longitude).catchError((_) => null);
      } else if (!st.checkedOut && st.afterShiftEnd(DateTime.now())) {
        final now = DateTime.now();
        try {
          await Api.punch(type: 'CHECK_OUT', lat: p.latitude, lng: p.longitude, source: 'geofence');
          await Api.getCached('/me/attendance/today').catchError((_) => (null, true));
        } on OfflineException {
          await Outbox.addPunch(type: 'CHECK_OUT', lat: p.latitude, lng: p.longitude, source: 'geofence', at: now);
        } catch (_) {
          return;
        }
        await Notify.show(4, 'Checked out automatically at ${DayState.fmt(now.hour * 60 + now.minute)}', 'You left the office after your shift.');
        Outbox.synced.value++;
      }
    }
  }
}
