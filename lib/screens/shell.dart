import 'location_gate.dart';
import 'package:flutter/material.dart';
import '../services/api.dart';
import '../services/day_state.dart';
import '../services/platform.dart';
import '../services/zone_watch.dart';
import '../services/web_push.dart';
import '../services/geofence.dart';
import '../services/tracking.dart';
import 'dart:async';
import '../services/notify.dart';
import '../services/ota.dart';
import '../services/outbox.dart';
import '../services/updater.dart';
import 'attendance.dart';
import 'calendar.dart';
import 'home.dart';
import 'greeting.dart';
import 'profile.dart';

/// Bottom-nav shell. A tapped arrival/check-out notification switches to Attendance.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;
  final attKey = GlobalKey<AttendanceScreenState>();
  final homeKey = GlobalKey<HomeScreenState>();
  Timer? _syncTimer;
  bool _visible = true;
  DateTime? _away; // when the app went to the background

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Notify.openPayload.addListener(_onPayload);
    // Arrival detected in the background while the app is on screen: show the check-in popup right away.
    UiPort.listen((m) {
      if (m == 'arrived' && _visible && mounted) {
        Notify.cancel(1);
        Notify.openPayload.value = 'arrived';
      }
      if (m == 'return' && _visible && mounted) {
        Notify.cancel(5);
        Notify.openPayload.value = 'return';
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onPayload();
      _setup();
    });
    // Offline attendance: send on open and keep retrying every 30 s while anything is waiting.
    Outbox.flush();
    _syncTimer = Timer.periodic(const Duration(seconds: 30), (_) { if (Outbox.pending.value > 0) Outbox.flush(); });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Notify.openPayload.removeListener(_onPayload);
    UiPort.close();
    ZoneWatch.stop();
    _syncTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _visible = s == AppLifecycleState.resumed;
    if (s == AppLifecycleState.paused) _away = DateTime.now();
    // Opened again after a while (not just back from the camera or fingerprint): the greeting may show again.
    if (s == AppLifecycleState.resumed && _away != null && DateTime.now().difference(_away!).inMinutes >= 30) { _away = null; Greeting.maybeShow(context); }
    if (s == AppLifecycleState.resumed) {
      Outbox.flush();
      if (isWeb) ZoneWatch.resume();
      homeKey.currentState?.load();
      attKey.currentState?.resumed();
      Tracking.sync();
    }
  }

  void _onPayload() {
    final p = Notify.openPayload.value;
    if (p == null) return;
    Notify.openPayload.value = null;
    setState(() => tab = 1);
    if (p == 'return' || p == 'verify_return') {
      WidgetsBinding.instance.addPostFrameCallback((_) => attKey.currentState?.confirmReturn());
      return;
    }
    // 'arrived' (reached the office), 'shift_start' (shift reminder), 'checkin' (older app), 'checkout'.
    WidgetsBinding.instance.addPostFrameCallback((_) => attKey.currentState?.prompt(p == 'checkout' ? 'CHECK_OUT' : 'CHECK_IN', reason: p));
  }

  /// Office geofence for background arrival / leaving. Needs "Allow all the time" (register() checks it);
  /// LocationGate calls this again as soon as the employee allows it.
  Future<void> _registerGeofence() async {
    try {
      final (t, _) = await Api.getCached('/me/attendance/today');
      final o = t['office'];
      if (o != null && o['latitude'] != null) {
        await GeofenceService.register(lat: (o['latitude'] as num).toDouble(), lng: (o['longitude'] as num).toDouble(), radius: (o['radiusM'] as num).toDouble());
      }
    } catch (_) {}
  }

  Future<void> _setup() async {
    await Notify.requestPermission();
    if (mounted) {
      final update = Updater.check(context);
      if (!isPlayStore) await update; // the Play Store downloads while the app goes on
    }
    if (mounted) await Greeting.maybeShow(context);
    if (isWeb) await WebPush.resubscribe();
    await _registerGeofence(); // the location permission itself is asked by LocationGate
    await GeofenceService.askBattery();
    // Saved on the phone for offline use: holidays and approved leave (no reminders on those days).
    await Api.getCached('/leave/holidays').catchError((_) => (null, true));
    await Api.getCached('/leave/requests?status=APPROVED').catchError((_) => (null, true));
    await Reminders.sync();
    // Web app: no background geofencing, so watch the location while the app is open (office is known by now).
    if (isWeb && mounted) ZoneWatch.start(() { if (mounted) Notify.openPayload.value = 'arrived'; });
  }

  @override
  Widget build(BuildContext context) => LocationGate(onGranted: _registerGeofence, child: Stack(children: [Scaffold(
        body: IndexedStack(index: tab, children: [
          HomeScreen(key: homeKey, goTo: (i) => setState(() => tab = i)),
          AttendanceScreen(key: attKey, onChanged: () => homeKey.currentState?.load()),
          const CalendarScreen(),
          const ProfileScreen(),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.fingerprint), label: 'Attendance'),
            NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Calendar'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
          ],
        ),
      ), const GreetingBubble()]));
}
