import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/api.dart';
import '../theme.dart';
import 'home.dart' show fmtT;
import 'widgets.dart';

/// Check-in / check-out: verify GPS against the office, take a live selfie, submit.
class AttendanceScreen extends StatefulWidget {
  final VoidCallback onChanged;
  const AttendanceScreen({super.key, required this.onChanged});
  @override
  State<AttendanceScreen> createState() => AttendanceScreenState();
}

class AttendanceScreenState extends State<AttendanceScreen> {
  Map? data;
  Position? pos;
  double? distance;
  String step = '';
  bool busy = false;
  bool _autoPrompted = false;
  DateTime? arrivedAt;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final d = await Api.get('/me/attendance/today');
      final p = await SharedPreferences.getInstance();
      final a = DateTime.tryParse(p.getString('arrivedAt') ?? '');
      if (mounted) setState(() { data = d; arrivedAt = (a != null && DateTime.now().difference(a).inHours < 3) ? a : null; });
      await locate(silent: true);
      // Auto prompt: at the office and not checked in yet -> ask to confirm once per app open.
      final radius = (office?['radiusM'] as num?)?.toDouble();
      if (!_autoPrompted && nextType == 'CHECK_IN' && distance != null && radius != null && distance! <= radius && mounted) {
        _autoPrompted = true;
        punch();
      }
    } catch (_) {}
  }

  Map? get rec => data?['record'];
  Map? get office => data?['office'];
  String get nextType => rec?['checkIn'] == null ? 'CHECK_IN' : (rec?['checkOut'] == null ? 'CHECK_OUT' : 'DONE');

  Future<bool> locate({bool silent = false}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (!silent && mounted) toast(context, 'Turn on location (GPS) to mark attendance', error: true);
      return false;
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied && !silent) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
      if (!silent && mounted) toast(context, 'Location permission is required', error: true);
      return false;
    }
    final position = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 20)));
    if (!mounted) return true;
    setState(() {
      pos = position;
      final o = office;
      distance = o?['latitude'] == null ? null : Geolocator.distanceBetween(position.latitude, position.longitude, (o!['latitude'] as num).toDouble(), (o['longitude'] as num).toDouble());
    });
    return true;
  }

  /// Opened from an arrival / check-out notification.
  Future<void> prompt(String type) async {
    await load();
    if (nextType == type && mounted) punch();
  }

  Future<void> punch() async {
    final type = nextType;
    if (type == 'DONE' || busy) return;
    setState(() { busy = true; step = 'Checking your location…'; });
    try {
      if (!await locate()) return;
      final radius = (office?['radiusM'] as num?)?.toDouble() ?? 0;
      if (distance != null && distance! > radius) {
        toast(context, 'You are ${distance!.round()} m from ${office?['name']}. Move within $radius m.', error: true);
        return;
      }
      File? photo;
      String? method;
      final vm = (data?['shift']?['verifyMethod'] ?? 'EITHER') as String;
      final needVerify = type == 'CHECK_IN' || data?['shift']?['checkoutSelfie'] == true;
      if (needVerify) {
        final auth = LocalAuthentication();
        final canBio = await auth.isDeviceSupported() && await auth.canCheckBiometrics.catchError((_) => false);
        String? choice = vm == 'SELFIE' ? 'selfie' : vm == 'BIOMETRIC' ? 'biometric' : null;
        if (choice == null) {
          choice = canBio ? await _chooseMethod(type) : 'selfie';
          if (choice == null) return;
        }
        if (choice == 'biometric') {
          if (!canBio) { toast(context, 'This phone has no fingerprint or face unlock set up. Use a selfie instead.', error: true); if (vm == 'BIOMETRIC') return; choice = 'selfie'; }
          else {
            setState(() => step = 'Confirm with fingerprint or face…');
            final ok = await auth.authenticate(localizedReason: type == 'CHECK_IN' ? 'Confirm your check-in' : 'Confirm your check-out', options: const AuthenticationOptions(stickyAuth: true)).catchError((_) => false);
            if (!ok) { toast(context, 'Not confirmed', error: true); return; }
            method = 'biometric';
          }
        }
        if (choice == 'selfie') {
          if (!(await Permission.camera.request()).isGranted) { toast(context, 'Camera permission is needed for the attendance selfie', error: true); return; }
          setState(() => step = 'Take a selfie…');
          final x = await ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, imageQuality: 60, maxWidth: 900);
          if (x == null) { toast(context, 'Selfie cancelled'); return; }
          photo = File(x.path);
          method = 'selfie';
        }
      } else {
        final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
              shape: const RoundedRectangleBorder(borderRadius: r6),
              title: const Text('Check out now?'),
              content: const Text('Confirm you are done for the day.'),
              actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Check out'))],
            ));
        if (ok != true) return;
      }
      setState(() => step = 'Submitting…');
      await Api.punch(type: type, lat: pos!.latitude, lng: pos!.longitude, photo: photo, method: method, arrivedAt: type == 'CHECK_IN' ? arrivedAt?.toUtc().toIso8601String() : null);
      if (type == 'CHECK_IN') (await SharedPreferences.getInstance()).remove('arrivedAt');
      toast(context, type == 'CHECK_IN' ? 'Checked in successfully' : 'Checked out successfully');
      await load();
      widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() { busy = false; step = ''; });
    }
  }

  Future<String?> _chooseMethod(String type) => showModalBottomSheet<String>(
        context: context,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
        builder: (ctx) => SafeArea(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(type == 'CHECK_IN' ? 'Confirm check-in' : 'Confirm check-out', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const Text('Choose how to verify it is you', style: TextStyle(color: C.muted)),
            const SizedBox(height: 14),
            FilledButton.icon(onPressed: () => Navigator.pop(ctx, 'biometric'), icon: const Icon(Icons.fingerprint), label: const Text('Fingerprint / Face unlock')),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: () => Navigator.pop(ctx, 'selfie'), icon: const Icon(Icons.camera_front_outlined), label: const Text('Take a selfie')),
          ]),
        )),
      );

  Future<void> breakToggle(bool start) async {
    if (!await locate()) return;
    try {
      await Api.punch(type: start ? 'BREAK_START' : 'BREAK_END', lat: pos!.latitude, lng: pos!.longitude);
      toast(context, start ? 'Break started' : 'Break ended');
      load();
    } catch (e) {
      toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = nextType;
    final radius = (office?['radiusM'] as num?)?.toDouble();
    final inside = distance != null && radius != null && distance! <= radius;
    final events = (rec?['events'] as List?) ?? [];
    final onBreak = events.isNotEmpty && events.last['type'] == 'BREAK_START';
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance')),
      body: RefreshIndicator(
        color: C.primary,
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Box(child: Column(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Container(
                key: ValueKey(type),
                width: 84, height: 84,
                decoration: BoxDecoration(color: type == 'DONE' ? C.light : (inside ? C.light : const Color(0xFFFCF3E4)), borderRadius: r6),
                child: Icon(type == 'DONE' ? Icons.check_circle_outline : Icons.fingerprint, size: 44, color: type == 'DONE' || inside ? C.primary : C.warning),
              ),
            ),
            const SizedBox(height: 12),
            Text(type == 'DONE' ? 'You are done for today' : type == 'CHECK_IN' ? 'Ready to check in' : 'You are checked in', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              office == null ? 'No office assigned. Contact your admin.'
                  : distance == null ? 'Getting your location…'
                  : inside ? 'You are at ${office!['name']} (${distance!.round()} m)'
                  : 'You are ${distance!.round()} m from ${office!['name']}',
              textAlign: TextAlign.center,
              style: TextStyle(color: inside ? C.primary : C.muted),
            ),
            const SizedBox(height: 16),
            if (type != 'DONE')
              FilledButton.icon(
                onPressed: busy || office == null ? null : punch,
                icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Icon(type == 'CHECK_IN' ? Icons.login : Icons.logout, size: 20),
                label: Text(busy ? step : type == 'CHECK_IN' ? 'Check in' : 'Check out'),
              ),
            if (type == 'CHECK_OUT') ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: busy ? null : () => breakToggle(!onBreak), icon: Icon(onBreak ? Icons.play_arrow : Icons.coffee_outlined, size: 20), label: Text(onBreak ? 'End break' : 'Start break')),
            ],
            if (arrivedAt != null && type == 'CHECK_IN') Padding(padding: const EdgeInsets.only(top: 8), child: Text('Arrival recorded at ${fmtT(arrivedAt!.toIso8601String())}. This time will be used.', textAlign: TextAlign.center, style: const TextStyle(color: C.primary, fontSize: 13))),
            TextButton.icon(onPressed: () => locate(), icon: const Icon(Icons.my_location, size: 16), label: const Text('Refresh location')),
          ])),
          const SectionTitle('Today'),
          Box(child: Column(children: [
            KV('Status', rec == null ? 'Not checked in' : statusLabel(rec!['checkOut'] == null && rec!['checkIn'] != null ? 'WORKING' : rec!['status'])),
            KV('Check-in', fmtT(rec?['checkIn'])),
            KV('Check-out', fmtT(rec?['checkOut'])),
            KV('Late by', (rec?['lateMinutes'] ?? 0) > 0 ? '${rec!['lateMinutes']} min' : '–'),
            KV('Shift', data?['shift'] == null ? '–' : '${data!['shift']['startTime']} – ${data!['shift']['endTime']}'),
          ])),
          if (events.isNotEmpty) ...[
            const SectionTitle('Activity'),
            Box(padding: EdgeInsets.zero, child: Column(children: [
              for (final e in events.reversed)
                ListTile(dense: true, leading: const Icon(Icons.circle, size: 8, color: C.primary), title: Text((e['type'] as String).replaceAll('_', ' ').toLowerCase()), trailing: Text(fmtT(e['at']))),
            ])),
          ],
          const SizedBox(height: 10),
          const Text('Arrival is detected automatically when you reach the office. Your arrival time is saved and you confirm with fingerprint, face or a selfie.', style: TextStyle(color: C.muted, fontSize: 12), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}
