import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/platform.dart';
import '../theme.dart';

/// Android app: attendance needs location "Allow all the time" (office arrival, breaks and check-out are detected
/// in the background). Until it is given, this full screen stays in front, and it comes back whenever the
/// permission or GPS is turned off. Once given, Android does not ask again.
/// The web app cannot get "all the time" location (browsers only allow it while the app is open), so it is not blocked.
class LocationGate extends StatefulWidget {
  final Widget child;
  /// Called when the permission is given (e.g. to register the background geofence).
  final Future<void> Function()? onGranted;
  const LocationGate({super.key, required this.child, this.onGranted});
  @override
  State<LocationGate> createState() => _LocationGateState();
}

class _LocationGateState extends State<LocationGate> with WidgetsBindingObserver {
  bool? ok; // null = checking
  bool gpsOff = false;
  bool asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (isWeb) { ok = true; } else { _check(ask: true); }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from Android settings (or the app reopened): check again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (!isWeb && s == AppLifecycleState.resumed && !asking) _check();
  }

  Future<void> _check({bool ask = false}) async {
    final service = await Geolocator.isLocationServiceEnabled();
    final always = await Permission.locationAlways.isGranted;
    if (!mounted) return;
    final was = ok;
    setState(() { gpsOff = !service; ok = service && always; });
    if (ok == true && was == false) widget.onGranted?.call();
    if (ask && !always) await allow();
  }

  /// Android asks in two steps: "while using the app" first, then "all the time"
  /// (on Android 11+ that second step opens the app's location settings page).
  Future<void> allow() async {
    if (asking) return;
    asking = true;
    try {
      if (gpsOff) { await Geolocator.openLocationSettings(); return; }
      var s = await Permission.locationWhenInUse.request();
      if (s.isPermanentlyDenied) { await openAppSettings(); return; }
      if (!s.isGranted) return;
      s = await Permission.locationAlways.request();
      if (!s.isGranted) await openAppSettings(); // "Allow all the time" can only be picked there
    } finally {
      asking = false;
      await _check();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ok != false) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Icon(Icons.location_on, size: 64, color: C.primary),
            const SizedBox(height: 16),
            Text(gpsOff ? 'Turn on location (GPS)' : 'Allow location all the time',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Text(
              gpsOff
                  ? 'RarevoAtt needs your phone location turned on to record attendance at the office.'
                  : 'RarevoAtt records your check-in, breaks and check-out when you arrive at or leave the office, even when the app is closed. '
                    'For this, location must be set to "Allow all the time". You only need to do this once.',
              textAlign: TextAlign.center, style: const TextStyle(color: C.muted),
            ),
            if (!gpsOff) ...[
              const SizedBox(height: 16),
              const Text('On the next screen: Permissions → Location → Allow all the time',
                  textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w500)),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: asking ? null : allow,
              icon: const Icon(Icons.settings),
              label: Text(gpsOff ? 'Turn on location' : 'Allow all the time'),
            ),
          ]),
        ),
      ),
    );
  }
}
