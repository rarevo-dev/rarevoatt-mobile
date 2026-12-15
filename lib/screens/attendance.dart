import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/api.dart';
import '../services/day_state.dart';
import '../services/outbox.dart';
import '../services/platform.dart';
import '../services/verify.dart';
import '../services/zone_watch.dart';
import '../services/zone.dart';
import 'visits.dart';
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
  double? distance; // metres outside the office area (0 = inside)
  String step = '';
  bool busy = false;
  bool _autoPrompted = false;
  bool _prompting = false; // one check-in popup at a time
  DateTime? arrivedAt;
  bool offline = false; // showing saved data, server not reachable
  List<String> pendingToday = []; // punches saved offline today, not yet sent

  @override
  void initState() {
    super.initState();
    Outbox.synced.addListener(load);
    load();
  }

  @override
  void dispose() {
    Outbox.synced.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    try {
      final (d, cached) = await Api.getCached('/me/attendance/today');
      final pend = await Outbox.pendingPunchesToday();
      final p = await SharedPreferences.getInstance();
      final a = DateTime.tryParse(p.getString('arrivedAt') ?? '');
      // Saved data from an earlier day says nothing about today.
      final stale = cached && d['record'] != null && !(d['record']['date'] as String).startsWith(DateTime.now().toIso8601String().substring(0, 10));
      if (mounted) setState(() { data = stale ? {...d, 'record': null, 'presence': null} : d; offline = cached; pendingToday = pend; arrivedAt = (a != null && DateTime.now().difference(a).inHours < 3) ? a : null; });
      await locate(silent: true);
      // Auto prompt: at the office and not checked in yet -> ask to confirm once per app open.
      if (!_autoPrompted && !wfh && nextType == 'CHECK_IN' && distance != null && distance! <= 0 && mounted) {
        _autoPrompted = true;
        prompt('CHECK_IN', reason: 'arrived');
      }
    } catch (_) {}
  }

  Map? get rec => data?['record'];
  /// Approved work from home today: check in / out from anywhere, no office area.
  bool get wfh => data?['wfhToday'] == true || rec?['wfh'] == true;
  Map? get day => data?['day'];
  Map? get office => data?['office'];
  bool get _checkedIn => rec?['checkIn'] != null || pendingToday.contains('CHECK_IN');
  bool get _checkedOut => rec?['checkOut'] != null || pendingToday.contains('CHECK_OUT');
  String get nextType => !_checkedIn ? 'CHECK_IN' : (!_checkedOut ? 'CHECK_OUT' : 'DONE');

  /// Live status for the admin dashboard (reached office / verifying). Best effort: never blocks the employee.
  void _presence(String stage, {String? method}) {
    Api.presence(stage, lat: pos?.latitude, lng: pos?.longitude, method: method).catchError((_) => null);
  }

  /// Sends the punch, or saves it on the phone if there is no internet. Returns true if saved offline.
  Future<bool> _send(String type, {Uint8List? photo, String? method, String? webauthn}) async {
    try {
      await Outbox.flush(); // older offline items must reach the server first
      if ((await Outbox.items()).isNotEmpty) throw OfflineException();
      await Api.punch(type: type, lat: pos!.latitude, lng: pos!.longitude, photo: photo, method: method, webauthn: webauthn);
      return false;
    } on OfflineException {
      await Outbox.addPunch(type: type, lat: pos!.latitude, lng: pos!.longitude, photo: photo, method: method, webauthn: webauthn);
      return true;
    }
  }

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
    final position = (isWeb ? ZoneWatch.fresh : null) ??
        await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 20)));
    if (!mounted) return true;
    setState(() {
      pos = position;
      final o = office;
      distance = hasZone(o) ? outsideBy(o!, position.latitude, position.longitude) : null;
    });
    return true;
  }

  /// Opened from an arrival / shift / check-out notification, or the app noticed the employee is at the office.
  /// Check-in first asks "Check in now?", then the fingerprint/face/selfie popup follows.
  Future<void> prompt(String type, {String? reason}) async {
    if (_prompting) return;
    _prompting = true;
    _autoPrompted = true; // this popup replaces the automatic one
    try {
      await _prompt(type, reason);
    } finally {
      _prompting = false;
    }
  }

  Future<void> _prompt(String type, String? reason) async {
    await load();
    if (nextType != type || !mounted || busy) return;
    if (type == 'CHECK_OUT') return punch(); // asks "Check out now?" itself
    final office = office0?['name'] ?? 'the office';
    final arr = arrivedAt;
    final shiftStart = data?['shift']?['startTime'] as String?;
    final title = reason == 'shift_start' ? 'Your shift has started' : 'You are at $office';
    final body = reason == 'shift_start'
        ? 'Shift time ${shiftStart ?? ''}. Check in now?'
        : arr != null ? 'You arrived at ${fmtT(arr.toIso8601String())}. That time will be your check-in time. Check in now?' : 'Check in now?';
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: r6),
        icon: Icon(reason == 'shift_start' ? Icons.schedule : Icons.location_on, color: C.primary, size: 36),
        title: Text(title, textAlign: TextAlign.center),
        content: Text(body, textAlign: TextAlign.center),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Later')),
          FilledButton.icon(onPressed: () => Navigator.pop(c, true), icon: const Icon(Icons.login, size: 18), label: const Text('Check in')),
        ],
      ),
    );
    if (ok == true && mounted) await punch();
  }

  Map? get office0 => office;

  Future<void> punch() async {
    final type = nextType;
    if (type == 'DONE' || busy) return;
    setState(() { busy = true; step = 'Checking your location…'; });
    var verifying = false, submitted = false;
    try {
      if (!await locate()) return;
      if (!wfh && distance != null && distance! > 0) {
        toast(context, 'You are ${distance!.round()} m outside ${office?['name']}. Move inside the office to continue.', error: true);
        return;
      }
      Uint8List? photo;
      String? webauthn;
      String? method;
      final vm = (data?['shift']?['verifyMethod'] ?? 'EITHER') as String;
      final needVerify = type == 'CHECK_IN' || data?['shift']?['checkoutSelfie'] == true;
      if (needVerify) {
        final canBio = await Verify.biometricAvailable();
        String? choice = vm == 'SELFIE' ? 'selfie' : vm == 'BIOMETRIC' ? 'biometric' : null;
        if (type == 'CHECK_IN') { verifying = true; _presence('VERIFYING', method: choice); }
        if (choice == null) {
          choice = canBio ? await _chooseMethod(type) : 'selfie';
          if (choice == null) return;
          if (type == 'CHECK_IN') _presence('VERIFYING', method: choice);
        }
        if (choice == 'biometric') {
          if (!canBio) { toast(context, 'This phone has no fingerprint or face unlock set up. Use a selfie instead.', error: true); if (vm == 'BIOMETRIC') return; choice = 'selfie'; if (type == 'CHECK_IN') _presence('VERIFYING', method: choice); }
          else {
            setState(() => step = 'Confirm with fingerprint or face…');
            String? proof;
            try {
              proof = await Verify.biometric(type == 'CHECK_IN' ? 'Confirm your check-in' : 'Confirm your check-out');
            } on OfflineException {
              // Web app passkeys are checked by the server; with no internet use a selfie instead.
              if (vm == 'BIOMETRIC') { toast(context, 'No internet. Face ID check-in needs internet; try again when online.', error: true); return; }
              toast(context, 'No internet for Face ID. Take a selfie instead.');
              choice = 'selfie';
            } catch (_) {
              proof = null;
            }
            if (choice == 'biometric') {
              if (proof == null) { toast(context, 'Not confirmed', error: true); return; }
              method = 'biometric';
              if (proof.isNotEmpty) webauthn = proof;
            }
          }
        }
        if (choice == 'selfie') {
          if (!isWeb && !(await Permission.camera.request()).isGranted) { toast(context, 'Camera permission is needed for the attendance selfie', error: true); return; }
          setState(() => step = 'Take a selfie…');
          final x = await ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, imageQuality: 60, maxWidth: 900);
          if (x == null) { toast(context, 'Selfie cancelled'); return; }
          photo = await x.readAsBytes();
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
      submitted = true;
      final saved = await _send(type, photo: photo, method: method, webauthn: webauthn);
      if (type == 'CHECK_IN') (await SharedPreferences.getInstance()).remove('arrivedAt');
      if (!mounted) return;
      toast(context, saved
          ? 'No internet. ${type == 'CHECK_IN' ? 'Check-in' : 'Check-out'} saved on your phone with its time and will be sent automatically.'
          : type == 'CHECK_IN' ? 'Checked in successfully' : 'Checked out successfully');
      await load();
      await Reminders.sync();
      widget.onChanged();
    } catch (e) {
      submitted = false;
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (verifying && !submitted) _presence('CANCELLED');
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
      final saved = await _send(start ? 'BREAK_START' : 'BREAK_END');
      if (!mounted) return;
      toast(context, '${start ? 'Break started' : 'Break ended'}${saved ? ' (saved offline, will sync)' : ''}');
      load();
    } catch (e) {
      toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = nextType;
    final inside = wfh || (distance != null && distance! <= 0);
    final events = (rec?['events'] as List?) ?? [];
    final onBreak = events.isNotEmpty && events.last['type'] == 'BREAK_START';
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance')),
      body: RefreshIndicator(
        color: C.primary,
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          ValueListenableBuilder<int>(
            valueListenable: Outbox.pending,
            builder: (_, n, __) => n == 0 && !offline ? const SizedBox.shrink() : Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFCF3E4), borderRadius: r6, border: Border.all(color: const Color(0xFFF0D9AE))),
                child: Row(children: [
                  Icon(n > 0 ? Icons.cloud_upload_outlined : Icons.wifi_off, size: 20, color: const Color(0xFF9A6516)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(
                    n > 0 ? '$n attendance ${n == 1 ? 'entry' : 'entries'} saved on this phone. ${offline ? 'Will be sent automatically when internet is back.' : 'Sending…'}'
                        : 'No internet. Showing your last saved data. You can still check in or out.',
                    style: const TextStyle(color: Color(0xFF7A5010), fontSize: 13),
                  )),
                  if (n > 0) TextButton(onPressed: () async { await Outbox.flush(); await load(); }, child: const Text('Retry')),
                ]),
              ),
            ),
          ),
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
                  : wfh ? 'Work from home today: check in and out from home'
                  : distance == null ? 'Getting your location…'
                  : inside ? 'You are inside ${office!['name']}'
                  : 'You are ${distance!.round()} m outside ${office!['name']}',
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
            if (type != 'DONE') ...[
              const SizedBox(height: 6),
              TextButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitsScreen())), icon: const Icon(Icons.business_center_outlined, size: 18), label: const Text('Client visit')),
            ],
            if (arrivedAt != null && type == 'CHECK_IN') Padding(padding: const EdgeInsets.only(top: 8), child: Text('Arrival recorded at ${fmtT(arrivedAt!.toIso8601String())}. This time will be used.', textAlign: TextAlign.center, style: const TextStyle(color: C.primary, fontSize: 13))),
            TextButton.icon(onPressed: () => locate(), icon: const Icon(Icons.my_location, size: 16), label: const Text('Refresh location')),
          ])),
          const SectionTitle('Today'),
          Box(child: Column(children: [
            KV('Status', pendingToday.isNotEmpty ? '${_checkedOut ? 'Checked out' : 'Checked in'} (waiting to sync)' : rec == null ? 'Not checked in' : statusLabel(rec!['checkOut'] == null && rec!['checkIn'] != null ? 'WORKING' : rec!['status'])),
            KV('Check-in', fmtT(rec?['checkIn'])),
            KV('Check-out', fmtT(rec?['checkOut'])),
            KV('Late by', (rec?['lateMinutes'] ?? 0) > 0 ? '${rec!['lateMinutes']} min' : '–'),
            if (day != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: DayStrip(day!)),
            if (day == null && (rec?['breakMinutes'] ?? 0) > 0) KV('Break', '${rec!['breakMinutes']} min'),
            if (wfh) KV('Today', 'Work from home'),
            if ((rec?['visitMinutes'] ?? 0) > 0) KV('Client visit', '${rec!['visitMinutes']} min'),
            if ((rec?['extraMinutes'] ?? 0) > 0) KV('Extra hours', '${rec!['extraMinutes']} min'),
            KV('Shift', data?['shift'] == null ? '–' : '${data!['shift']['startTime']} – ${data!['shift']['endTime']}'),
          ])),
          if (((day?['exits'] as List?) ?? const []).isNotEmpty) ...[
            const SectionTitle('Out of the office'),
            Box(padding: EdgeInsets.zero, child: Column(children: [
              for (final x in (day!['exits'] as List))
                ListTile(
                  dense: true,
                  leading: Icon(x['visit'] == true ? Icons.business_center_outlined : Icons.directions_walk, size: 18, color: x['back'] == null ? C.warning : C.muted),
                  title: Text('${fmtT(x['out'])} – ${x['back'] == null ? 'still out' : fmtT(x['back'])}'),
                  subtitle: Text(x['visit'] == true ? 'Client visit' : 'Break'),
                  trailing: Text('${x['minutes']} min', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
            ])),
          ],
          if (events.isNotEmpty) ...[
            const SectionTitle('Activity'),
            Box(padding: EdgeInsets.zero, child: Column(children: [
              for (final e in events.reversed)
                ListTile(dense: true, leading: const Icon(Icons.circle, size: 8, color: C.primary), title: Text(_eventLabel(e)), trailing: Text(fmtT(e['at']))),
            ])),
          ],
          const SizedBox(height: 10),
          Text('Leaving the office during your shift starts a break automatically (or client visit time if you asked for one). Your allowed break is ${data?['rules']?['breakMinutes'] ?? 60} min a day${data?['rules']?['breakPaid'] == false ? ' (not counted as work)' : ''}; steps out shorter than ${data?['rules']?['exitGraceMinutes'] ?? 15} min are ignored. Leaving after your shift checks you out. Coming back after check-out counts as extra hours.', style: const TextStyle(color: C.muted, fontSize: 12), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          const Text('Arrival is detected automatically when you reach the office. Your arrival time is saved and you confirm with fingerprint, face or a selfie.', style: TextStyle(color: C.muted, fontSize: 12), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}

String _eventLabel(Map e) {
  final auto = e['source'] == 'geofence';
  switch (e['type']) {
    case 'CHECK_IN': return 'Checked in';
    case 'CHECK_OUT': return auto ? 'Checked out (left office)' : 'Checked out';
    case 'BREAK_START': return e['method'] == 'visit' ? 'Left for client visit' : auto ? 'Left office (break)' : 'Break started';
    case 'BREAK_END': return auto ? 'Back in office' : 'Break ended';
    case 'EXTRA_IN': return 'Extra hours started';
    case 'EXTRA_OUT': return 'Extra hours ended';
  }
  return (e['type'] as String).replaceAll('_', ' ').toLowerCase();
}
