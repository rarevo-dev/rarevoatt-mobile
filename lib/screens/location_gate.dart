import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/consent.dart';
import '../services/platform.dart';
import '../theme.dart';

/// Android app: attendance needs location "Allow all the time" (office arrival, breaks and check-out are detected
/// in the background). Until it is given, this full screen stays in front, and it comes back whenever the
/// permission or GPS is turned off. Once given, Android does not ask again.
/// Web app: browsers only allow location while the app is open, so it needs "Allow" for this site; until then it is blocked too.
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
  bool approx = false; // only the approximate location is allowed: the office area can't be checked
  bool asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    isWeb ? _checkWeb() : _check(ask: true);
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

  bool webBlocked = false; // the browser said "never" for this site: only the browser settings can change it

  Future<void> _checkWeb({bool ask = false}) async {
    var p = await Geolocator.checkPermission();
    if (ask && p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (!mounted) return;
    final was = ok;
    setState(() { webBlocked = p == LocationPermission.deniedForever; ok = p == LocationPermission.always || p == LocationPermission.whileInUse; });
    if (ok == true && was == false) widget.onGranted?.call();
  }

  Future<void> _check({bool ask = false}) async {
    final service = await Geolocator.isLocationServiceEnabled();
    final always = await Permission.locationAlways.isGranted;
    final rough = always && await Geolocator.getLocationAccuracy().then((a) => a == LocationAccuracyStatus.reduced, onError: (_) => false);
    if (!mounted) return;
    final was = ok;
    setState(() { gpsOff = !service; approx = rough; ok = service && always && !rough; });
    if (ok == true && was == false) widget.onGranted?.call();
    if (ask && !always) await allow();
  }

  /// Android asks in two steps: "while using the app" first, then "all the time"
  /// (on Android 11+ that second step opens the app's location settings page).
  Future<void> allow() async {
    if (asking) return;
    asking = true;
    if (isWeb) {
      try { await _checkWeb(ask: true); } finally { asking = false; if (mounted) setState(() {}); }
      return;
    }
    try {
      if (!mounted || !await askLocationConsent(context)) return;
      if (gpsOff) { await Geolocator.openLocationSettings(); return; }
      if (approx) { await openAppSettings(); return; }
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
            Text(isWeb ? 'Allow location for RarevoAtt' : gpsOff ? 'Turn on location (GPS)' : approx ? 'Turn on precise location' : 'Allow location all the time',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Text(
              isWeb
                  ? (webBlocked
                      ? 'Location is blocked for this site. Open your browser settings (Safari: Settings → Apps → Safari → Location; Chrome: the lock icon next to the address), set Location to Allow, then reload.'
                      : 'RarevoAtt needs your location to record check-in, breaks and check-out at the office. Tap Allow, then choose Allow on the browser question.')
                  : gpsOff
                  ? 'RarevoAtt needs your phone location turned on to record attendance at the office.'
                  : approx
                  ? 'Only your approximate location is allowed now. RarevoAtt needs the precise location to know when you are inside the office area.'
                  : 'RarevoAtt collects location data to record your check-in, breaks and check-out when you arrive at or leave the office, even when the app is closed or not in use. '
                    'For this, location must be set to "Allow all the time". You only need to do this once.',
              textAlign: TextAlign.center, style: const TextStyle(color: C.muted),
            ),
            if (!gpsOff && !isWeb) ...[
              const SizedBox(height: 16),
              Text('On the next screen: Permissions → Location → ${approx ? 'Use precise location' : 'Allow all the time'}',
                  textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w500)),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: asking ? null : (isWeb && webBlocked ? _checkWeb : allow),
              icon: Icon(isWeb ? Icons.location_on : Icons.settings),
              label: Text(isWeb ? (webBlocked ? 'I allowed it, check again' : 'Allow location') : gpsOff ? 'Turn on location' : approx ? 'Open settings' : 'Allow all the time'),
            ),
          ]),
        ),
      ),
    );
  }
}
