import 'package:flutter/material.dart';
import '../services/api.dart';
import '../services/geofence.dart';
import 'dart:async';
import '../services/notify.dart';
import '../services/outbox.dart';
import '../services/updater.dart';
import 'attendance.dart';
import 'calendar.dart';
import 'home.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Notify.openPayload.addListener(_onPayload);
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
    _syncTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      Outbox.flush();
      homeKey.currentState?.load();
      attKey.currentState?.load();
    }
  }

  void _onPayload() {
    final p = Notify.openPayload.value;
    if (p == null) return;
    Notify.openPayload.value = null;
    setState(() => tab = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) => attKey.currentState?.prompt(p == 'checkout' ? 'CHECK_OUT' : 'CHECK_IN'));
  }

  Future<void> _setup() async {
    await Notify.requestPermission();
    if (mounted) await Updater.check(context);
    try {
      final (t, _) = await Api.getCached('/me/attendance/today');
      final o = t['office'];
      if (o != null && o['latitude'] != null && await GeofenceService.ensurePermissions()) {
        await GeofenceService.register(lat: (o['latitude'] as num).toDouble(), lng: (o['longitude'] as num).toDouble(), radius: (o['radiusM'] as num).toDouble());
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Scaffold(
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
      );
}
