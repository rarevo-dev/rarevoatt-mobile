import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/api.dart';
import '../services/day_state.dart';
import '../services/notify.dart';
import '../services/outbox.dart';
import '../services/platform.dart';
import '../services/verify.dart';
import '../services/zone_watch.dart';
import '../services/zone.dart';
import '../services/wifi.dart';
import '../services/tracking.dart';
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
  bool onWifi = false; // on the office WiFi: counts as inside, GPS not needed
  ({String? ssid, String? bssid}) wifi = (ssid: null, bssid: null);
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
      final stale = cached && d['record'] != null && !(d['record']['date'] as String).startsWith(DayState.workKey(DateTime.now(), d['shift']));
      if (mounted) setState(() { data = stale ? {...d, 'record': null, 'presence': null, 'sessions': null, 'returnToConfirm': null} : d; offline = cached; pendingToday = pend; arrivedAt = (a != null && DateTime.now().difference(a).inHours < 3) ? a : null; });
      await locate(silent: true);
      await checkWifi(); // after GPS, so the server can remember this WiFi if the phone is inside the office area
      Tracking.sync(); // Android: location while checked in (stops after check-out)
      if (data?['returnToConfirm'] != null && data!['returnToConfirm'] != _askedReturn) {
        confirmReturn();
        return;
      }
      // Auto prompt when the app opens and the employee is not checked in yet:
      // at the office (GPS or office WiFi), opened by the "joined office WiFi" shortcut, or special access in shift time.
      final atOffice = onWifi || (distance != null && distance! <= 0);
      if (!_autoPrompted && !wfh && nextType == 'CHECK_IN' && (!_again || _awhileOut) && (atOffice || _fromShortcut || (anywhere && _shiftNear)) && mounted) {
        _autoPrompted = true;
        _fromShortcut = false;
        prompt('CHECK_IN', reason: !atOffice && anywhere ? 'shift_start' : 'arrived');
      }
    } catch (_) {}
  }

  static String? _askedReturn; // asked by itself once for each return; the button stays

  /// Came back to the office and checked in again by itself: confirm with fingerprint / face / selfie.
  /// The time counts already; not confirming only shows up at the admin.
  Future<void> confirmReturn() async {
    if (busy || _prompting) return;
    if (data?['returnToConfirm'] == null) {
      final (d, _) = await Api.getCached('/me/attendance/today').catchError((_) => (data, true));
      if (!mounted) return;
      setState(() => data = d);
    }
    final since = data?['returnToConfirm'] as String?;
    if (since == null) return;
    _askedReturn = since;
    setState(() { busy = true; step = 'Confirm you are back…'; });
    try {
      final who = await _identify('RETURN');
      if (who == null) return;
      await Api.verifyReturn(photo: who.photo, webauthn: who.webauthn);
      if (!mounted) return;
      toast(context, 'Confirmed. Welcome back!');
      await Api.getCached('/me/attendance/today').then((v) { if (mounted) setState(() => data = v.$1); }).catchError((_) {});
      widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() { busy = false; step = ''; });
    }
  }

  Map? get rec => data?['record'];
  /// Approved work from home today: check in / out from anywhere, no office area.
  bool get wfh => data?['wfhToday'] == true || rec?['wfh'] == true;
  /// Special access from the admin: check in from anywhere (no office area / WiFi), still with fingerprint / face / selfie.
  bool get anywhere => data?['anywhere'] == true;
  /// Additional hours running (after check-out).
  bool get inExtra {
    final ev = ((rec?['events'] as List?) ?? []).where((x) => x['type'] == 'EXTRA_IN' || x['type'] == 'EXTRA_OUT').toList();
    return ev.isNotEmpty && ev.last['type'] == 'EXTRA_IN';
  }
  /// Web app opened by the iPhone Shortcuts automation "when joining office WiFi" (…/app/?checkin=wifi).
  static bool _fromShortcut = isWeb && Uri.base.queryParameters['checkin'] != null;

  /// App came back to the screen: scan again and offer check-in again if needed.
  void resumed() {
    _autoPrompted = false;
    load();
  }
  Map? get day => data?['day'];
  Map? get office => data?['office'];
  bool get _checkedIn => rec?['checkIn'] != null || pendingToday.contains('CHECK_IN');
  bool get _checkedOut => rec?['checkOut'] != null || pendingToday.contains('CHECK_OUT');
  /// The shift has ended (by the phone's clock, so it is right while the app stays open).
  bool get _shiftOver => DayState(null, data?['shift'], false, false).afterShiftEnd(DateTime.now());
  int? get _maxCheckIns => (data?['checkInsMax'] as num?)?.round();
  bool get _limitReached => _maxCheckIns != null && ((data?['checkInsUsed'] as num?) ?? 0) >= _maxCheckIns!;

  /// Checked out before the shift ended: the next step is to check in again. Additional hours only start after the shift.
  bool get _again => _checkedIn && _checkedOut && !inExtra && !_shiftOver && data?['shift'] != null;
  String get nextType => !_checkedIn ? 'CHECK_IN' : !_checkedOut ? 'CHECK_OUT' : _again ? (_limitReached ? 'LIMIT' : 'CHECK_IN') : 'DONE';

  /// Not right after pressing Check out at the desk.
  bool get _awhileOut {
    final t = DateTime.tryParse(rec?['checkOut'] ?? '');
    return t != null && DateTime.now().difference(t).inMinutes >= 5;
  }

  /// Live status for the admin dashboard (reached office / verifying). Best effort: never blocks the employee.
  void _presence(String stage, {String? method}) {
    Api.presence(stage, lat: pos?.latitude, lng: pos?.longitude, method: method).catchError((_) => null);
  }

  /// Sends the punch, or saves it on the phone if there is no internet. Returns true if saved offline.
  Future<bool> _send(String type, {Uint8List? photo, String? method, String? webauthn}) async {
    try {
      await Outbox.flush(); // older offline items must reach the server first
      if ((await Outbox.items()).isNotEmpty) throw OfflineException();
      await Api.punch(type: type, lat: pos?.latitude, lng: pos?.longitude, ssid: wifi.ssid, bssid: wifi.bssid, photo: photo, method: method, webauthn: webauthn, accuracy: pos?.accuracy, mocked: pos?.isMocked ?? false);
      return false;
    } on OfflineException {
      await Outbox.addPunch(type: type, lat: pos?.latitude, lng: pos?.longitude, ssid: wifi.ssid, bssid: wifi.bssid, photo: photo, method: method, webauthn: webauthn, accuracy: pos?.accuracy, mocked: pos?.isMocked ?? false);
      return true;
    }
  }

  /// Office WiFi check. Either WiFi or GPS is enough to check in.
  Future<void> checkWifi() async {
    final w = await OfficeWifi.read();
    final at = await OfficeWifi.atOffice(ssid: w.ssid, bssid: w.bssid, lat: pos?.latitude, lng: pos?.longitude);
    if (mounted) setState(() { wifi = w; onWifi = at; });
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
    final again = _again;
    final title = again ? 'You are back at $office' : reason == 'shift_start' ? 'Your shift has started' : 'You are at $office';
    final body = !again && data?['onLeave'] == true ? 'You are on leave today. If you check in and work, the day counts as present and your leave is given back. Check in now?' : again ? 'You checked out at ${fmtT(rec?['checkOut'])}. Check in again to continue your shift?' : reason == 'shift_start'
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
          FilledButton.icon(onPressed: () => Navigator.pop(c, true), icon: const Icon(Icons.login, size: 18), label: Text(again ? 'Check in again' : 'Check in')),
        ],
      ),
    );
    if (ok == true && mounted) await punch();
  }

  Map? get office0 => office;

  /// When the fingerprint / face / selfie confirmed the check-in (the check-in time itself is the office arrival).
  String? get _verified {
    final ev = ((rec?['events'] as List?) ?? []).where((x) => x['type'] == 'CHECK_IN').firstOrNull;
    if (ev == null) return null;
    if (ev['method'] == 'auto') return 'Not verified';
    final at = DateTime.tryParse(ev['at'] ?? ''), got = DateTime.tryParse(ev['receivedAt'] ?? '');
    if (ev['offline'] == true || at == null || got == null || got.difference(at).inMinutes.abs() < 1) return null;
    return fmtT(ev['receivedAt']);
  }

  /// Left the office and not back yet: if they do not come back, this becomes the check-out time.
  String? get _leftAt {
    final ev = ((rec?['events'] as List?) ?? []).where((x) => x['type'] == 'BREAK_START' || x['type'] == 'BREAK_END').toList();
    return ev.isNotEmpty && ev.last['type'] == 'BREAK_START' && ev.last['source'] == 'geofence' ? ev.last['at'] : null;
  }

  /// From 30 min before the shift start until the shift end.
  bool get _shiftNear {
    final s = data?['shift'];
    if (s == null) return true;
    int m(String t) => int.parse(t.split(':')[0]) * 60 + int.parse(t.split(':')[1]);
    final n = DateTime.now(), now = n.hour * 60 + n.minute;
    return now >= m(s['startTime']) - 30 && now < m(s['endTime']);
  }

  /// "Start additional hours" after check-out (at the office or with special access; fingerprint / face / selfie),
  /// or "End additional hours". They also end by themselves at the time the admin set, unless still in the office.
  Future<void> extraToggle() async {
    if (busy) return;
    final start = !inExtra;
    if (start) {
      setState(() { busy = true; step = 'Checking your location…'; });
      final wifiCheck = checkWifi();
      final located = await locate(silent: true);
      await wifiCheck;
      if (mounted) setState(() { busy = false; step = ''; });
      if (!onWifi && !anywhere) {
        if (!located && !await locate()) return;
        if (distance != null && distance! > 0) {
          if (mounted) toast(context, 'Additional hours start at the office. You are ${distance!.round()} m outside ${office?['name']}.', error: true);
          return;
        }
      }
    }
    await punch(start ? 'EXTRA_IN' : 'EXTRA_OUT');
  }

  Future<void> punch([String? forced]) async {
    final type = forced ?? nextType;
    if (type == 'DONE' || type == 'LIMIT' || busy) return;
    final again = type == 'CHECK_IN' && _again;
    final extra = type == 'EXTRA_IN' || type == 'EXTRA_OUT';
    setState(() { busy = true; step = 'Checking your location…'; });
    var verifying = false, submitted = false;
    try {
      // Office WiFi or GPS: either one is enough. On office WiFi a missing or poor GPS fix does not block.
      final wifiCheck = checkWifi();
      final located = extra ? pos != null : await locate(silent: true);
      await wifiCheck;
      if (!extra && !onWifi && !wfh && !anywhere) {
        if (!located && !await locate()) return; // shows why GPS failed
        if (distance != null && distance! > 0) {
          if (mounted) toast(context, 'You are ${distance!.round()} m outside ${office?['name']}. Move inside the office or connect to the office WiFi to continue.', error: true);
          return;
        }
      } else if (!located && wfh) {
        if (!await locate()) return;
      }
      Uint8List? photo;
      String? webauthn;
      String? method;
      final needVerify = type == 'CHECK_IN' || type == 'EXTRA_IN' || (type == 'CHECK_OUT' && data?['shift']?['checkoutSelfie'] == true);
      if (needVerify) {
        verifying = type == 'CHECK_IN';
        final who = await _identify(type);
        if (who == null) return;
        photo = who.photo;
        webauthn = who.webauthn;
        method = who.method;
      } else if (type == 'CHECK_OUT') {
        // Today's numbers up to this minute: is there still time to make up?
        final now = await Api.getCached('/me/attendance/today').catchError((_) => (data, true));
        if (!mounted) return;
        final d = now.$1?['day'] as Map?, worked = (d?['workMinutes'] as num?)?.round() ?? 0, left = ((d?['targetMinutes'] as num?)?.round() ?? 0) - worked;
        final ok = await showDialog<bool>(context: context, builder: (c) => CheckOutDialog(worked: worked, left: left, late: (rec?['lateMinutes'] as num?)?.round() ?? 0, atOffice: onWifi || (distance != null && distance! <= 0), canCover: data?['rules']?['lateCoverEvening'] != false));
        if (ok != true) return;
      }
      setState(() => step = 'Submitting…');
      submitted = true;
      final saved = await _send(type, photo: photo, method: method, webauthn: webauthn);
      if (type == 'CHECK_IN') (await SharedPreferences.getInstance()).remove('arrivedAt');
      if (!mounted) return;
      const labels = {'CHECK_IN': 'Check-in', 'CHECK_OUT': 'Check-out', 'EXTRA_IN': 'Additional hours start', 'EXTRA_OUT': 'Additional hours end'};
      toast(context, saved
          ? 'No internet. ${labels[type]} saved on your phone with its time and will be sent automatically.'
          : again ? 'Checked in again' : type == 'CHECK_IN' ? 'Checked in successfully' : type == 'EXTRA_IN' ? 'Additional hours started' : type == 'EXTRA_OUT' ? 'Additional hours ended' : 'Checked out successfully');
      await load();
      await Reminders.sync();
      widget.onChanged();
      final late = (rec?['lateMinutes'] as num?)?.round() ?? 0;
      if (type == 'CHECK_IN' && !again && !saved && late > 0 && data?['rules']?['lateCoverEvening'] != false) {
        await Notify.show(7, 'You are ${hText(late)} late', 'Stay ${hText(late)} longer after your shift (until 12 am) and today counts as a full day.');
      }
    } catch (e) {
      submitted = false;
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (verifying && !submitted) _presence('CANCELLED');
      if (mounted) setState(() { busy = false; step = ''; });
    }
  }

  /// Fingerprint / face or selfie, as the shift asks. Null = not confirmed (the reason was shown).
  Future<({Uint8List? photo, String method, String? webauthn})?> _identify(String type) async {
    final vm = (data?['shift']?['verifyMethod'] ?? 'EITHER') as String;
    void status(String? m) { if (type == 'CHECK_IN') _presence('VERIFYING', method: m); } // live for the admin
    final canBio = await Verify.biometricAvailable();
    if (!mounted) return null;
    String? choice = vm == 'SELFIE' ? 'selfie' : vm == 'BIOMETRIC' ? 'biometric' : null;
    status(choice);
    if (choice == null) {
      choice = canBio ? await _chooseMethod(type) : 'selfie';
      if (choice == null || !mounted) return null;
      status(choice);
    }
    if (choice == 'biometric' && !canBio) {
      toast(context, 'This phone has no fingerprint or face unlock set up. Use a selfie instead.', error: true);
      if (vm == 'BIOMETRIC') return null;
      choice = 'selfie';
      status(choice);
    }
    if (choice == 'biometric') {
      setState(() => step = 'Confirm with fingerprint or face…');
      String? proof;
      try {
        proof = await Verify.biometric(switch (type) { 'CHECK_IN' => 'Confirm your check-in', 'EXTRA_IN' => 'Confirm additional hours', 'RETURN' => 'Confirm you are back', _ => 'Confirm your check-out' });
      } on OfflineException {
        // Web app passkeys are checked by the server; with no internet use a selfie instead.
        if (!mounted) return null;
        if (vm == 'BIOMETRIC') { toast(context, 'No internet. Face ID needs internet; try again when online.', error: true); return null; }
        toast(context, 'No internet for Face ID. Take a selfie instead.');
        choice = 'selfie';
      } catch (_) {}
      if (!mounted) return null;
      if (choice == 'biometric') {
        if (proof == null) { toast(context, 'Not confirmed', error: true); return null; }
        return (photo: null, method: 'biometric', webauthn: proof.isEmpty ? null : proof);
      }
    }
    if (!isWeb && !(await Permission.camera.request()).isGranted) { if (mounted) toast(context, 'Camera permission is needed for the attendance selfie', error: true); return null; }
    if (!mounted) return null;
    setState(() => step = 'Take a selfie…');
    final x = await ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, imageQuality: 60, maxWidth: 900);
    if (x == null) { if (mounted) toast(context, 'Selfie cancelled'); return null; }
    return (photo: await x.readAsBytes(), method: 'selfie', webauthn: null);
  }

  Future<String?> _chooseMethod(String type) => showModalBottomSheet<String>(
        context: context,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
        builder: (ctx) => SafeArea(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(type == 'CHECK_IN' ? 'Confirm check-in' : type == 'RETURN' ? 'Confirm you are back' : type == 'EXTRA_IN' ? 'Confirm additional hours' : 'Confirm check-out', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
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
    final inside = wfh || anywhere || onWifi || (distance != null && distance! <= 0);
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
          if (data?['returnToConfirm'] != null) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Box(child: Row(children: [
              const Icon(Icons.fingerprint, color: C.warning),
              const SizedBox(width: 10),
              Expanded(child: Text('You came back at ${fmtT(data!['returnToConfirm'])}. Please confirm it is you. Your time is already counting.', style: const TextStyle(fontSize: 13))),
              TextButton(onPressed: busy ? null : confirmReturn, child: const Text('Confirm')),
            ])),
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
            Text(type == 'DONE' ? 'You are done for today' : type == 'LIMIT' ? 'No check-in left today' : _again ? 'You are checked out' : type == 'CHECK_IN' ? 'Ready to check in' : 'You are checked in', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              office == null ? 'No office assigned. Contact your admin.'
                  : wfh ? 'Work from home today: check in and out from home'
                  : anywhere ? 'Special access: check in from anywhere'
                  : onWifi ? 'Connected to ${office!['name']} WiFi'
                  : distance == null ? 'Getting your location…'
                  : inside ? 'You are inside ${office!['name']}'
                  : 'You are ${distance!.round()} m outside ${office!['name']}',
              textAlign: TextAlign.center,
              style: TextStyle(color: inside ? C.primary : C.muted),
            ),
            const SizedBox(height: 16),
            if (type == 'LIMIT') Text('Your company allows $_maxCheckIns check-in${_maxCheckIns == 1 ? '' : 's'} a day. Ask your admin if you need to continue.', textAlign: TextAlign.center, style: const TextStyle(color: C.warning)),
            if (type != 'DONE' && type != 'LIMIT')
              FilledButton.icon(
                onPressed: busy || office == null ? null : punch,
                icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Icon(type == 'CHECK_IN' ? Icons.login : Icons.logout, size: 20),
                label: Text(busy ? step : _again ? 'Check in again' : type == 'CHECK_IN' ? 'Check in' : 'Check out'),
              ),
            if (_again && _maxCheckIns != null && type != 'LIMIT') Padding(padding: const EdgeInsets.only(top: 6), child: Text('${_maxCheckIns! - ((data?['checkInsUsed'] as num?)?.round() ?? 0)} of $_maxCheckIns check-ins left today', style: const TextStyle(color: C.muted, fontSize: 12))),
            if (type == 'DONE' && (_shiftOver || inExtra)) // additional hours: only after the shift
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: inExtra
                    ? FilledButton.icon(onPressed: busy ? null : extraToggle, icon: const Icon(Icons.stop_circle_outlined, size: 20), label: Text(busy ? step : 'End additional hours'))
                    : OutlinedButton.icon(onPressed: busy ? null : extraToggle, icon: const Icon(Icons.add, size: 20), label: Text(busy ? step : 'Start additional hours')),
              ),
            if (type == 'CHECK_OUT') ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: busy ? null : () => breakToggle(!onBreak), icon: Icon(onBreak ? Icons.play_arrow : Icons.coffee_outlined, size: 20), label: Text(onBreak ? 'End break' : 'Start break')),
            ],
            if (type != 'DONE') ...[
              const SizedBox(height: 6),
              TextButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitsScreen())), icon: const Icon(Icons.business_center_outlined, size: 18), label: const Text('Client visit')),
            ],
            if (data?['onLeave'] == true && type == 'CHECK_IN' && !_again) const Padding(padding: EdgeInsets.only(top: 8), child: Text('You are on leave today. Working today gives the leave back.', textAlign: TextAlign.center, style: TextStyle(color: C.leave, fontSize: 13))),
            if (arrivedAt != null && type == 'CHECK_IN' && !_again) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Arrival recorded at ${fmtT(arrivedAt!.toIso8601String())}. This time will be used.', textAlign: TextAlign.center, style: const TextStyle(color: C.primary, fontSize: 13))),
            TextButton.icon(onPressed: () => locate(), icon: const Icon(Icons.my_location, size: 16), label: const Text('Refresh location')),
          ])),
          const SectionTitle('Today'),
          Box(child: Column(children: [
            if (WorkRing.of(data) case final ring?) Padding(padding: const EdgeInsets.only(bottom: 12), child: ring),
            KV('Status', pendingToday.isNotEmpty ? '${_checkedOut ? 'Checked out' : 'Checked in'} (waiting to sync)' : rec == null ? 'Not checked in' : statusLabel(rec!['checkOut'] == null && rec!['checkIn'] != null ? 'WORKING' : rec!['status'])),
            KV('Check-in (reached office)', fmtT(rec?['checkIn'])),
            if (_verified != null) KV('Verified', _verified!),
            if (_verified == 'Not verified' && rec?['checkOut'] == null) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: busy ? null : () => punch('CHECK_IN'), icon: const Icon(Icons.fingerprint, size: 18), label: const Text('Verify now'))),
            KV('Check-out', rec?['checkOut'] != null ? fmtT(rec?['checkOut']) : _leftAt != null ? 'Left ${fmtT(_leftAt)} (not back yet)' : '–'),
            KV('Late by', minH(rec?['lateMinutes'])),
            if (day != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: DayStrip(day!)),
            if (day == null && (rec?['breakMinutes'] ?? 0) > 0) KV('Break', minH(rec!['breakMinutes'])),
            if (wfh) KV('Today', 'Work from home'),
            if ((rec?['visitMinutes'] ?? 0) > 0) KV('Client visit', minH(rec!['visitMinutes'])),
            if ((rec?['extraMinutes'] ?? 0) > 0) KV('Extra hours', minH(rec!['extraMinutes'])),
            if (data?['overtime']?['status'] != null) KV('Beyond full day', '${minH(data!['overtime']['minutes'])} (${switch (data!['overtime']['status']) { 'PENDING' => 'waiting for approval', 'APPROVED' => 'approved', _ => 'not approved' }})'),
            KV('Shift', data?['shift'] == null ? '–' : '${data!['shift']['startTime']} – ${data!['shift']['endTime']}'),
          ])),
          if (((data?['sessions'] as List?) ?? const []).isNotEmpty) ...[
            const SectionTitle('Sessions today'),
            Box(padding: EdgeInsets.zero, child: Column(children: [for (final x in (data!['sessions'] as List)) SessionTile(x)])),
          ],
          if (((day?['exits'] as List?) ?? const []).isNotEmpty) ...[
            const SectionTitle('Out of the office'),
            Box(padding: EdgeInsets.zero, child: Column(children: [
              for (final x in (day!['exits'] as List))
                ListTile(
                  dense: true,
                  leading: Icon(x['visit'] == true ? Icons.business_center_outlined : Icons.directions_walk, size: 18, color: (x['visitMinutes'] ?? 0) > 0 ? const Color(0xFF2F7FC1) : x['back'] == null ? C.warning : C.muted),
                  title: Text('${fmtT(x['out'])} – ${x['back'] == null ? 'still out' : fmtT(x['back'])}'),
                  subtitle: Text((x['visitMinutes'] ?? 0) > 0 ? 'Client visit (approved) · ${x['visitMinutes']} min counted as work' : x['visit'] == true ? 'Client visit (waiting for approval)' : 'Break',
                      style: TextStyle(color: (x['visitMinutes'] ?? 0) > 0 ? const Color(0xFF2F7FC1) : null)),
                  trailing: Text(minH(x['minutes']), style: const TextStyle(fontWeight: FontWeight.w600)),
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
          Text('Leaving the office checks you out, coming back during your shift checks you in again and asks for your fingerprint, face or a selfie. Approved client visits count as work. Steps out shorter than ${data?['rules']?['exitGraceMinutes'] ?? 15} min are ignored. Your allowed break is ${data?['rules']?['breakMinutes'] ?? 60} min a day${data?['rules']?['breakPaid'] == false ? ' (not counted as work)' : ''}. Your shift completes by itself at its end time; time you stay longer is counted until you leave.', style: const TextStyle(color: C.muted, fontSize: 12), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          const Text('Arrival is detected automatically when you reach the office. Your arrival time is saved and you confirm with fingerprint, face or a selfie.', style: TextStyle(color: C.muted, fontSize: 12), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}

/// Check out? At the office with hours still missing it first offers to stay and make them up today.
class CheckOutDialog extends StatelessWidget {
  final int worked, left, late;
  final bool atOffice, canCover;
  const CheckOutDialog({super.key, required this.worked, required this.left, required this.late, required this.atOffice, required this.canCover});
  @override
  Widget build(BuildContext context) {
    final offer = left > 0 && atOffice && canCover;
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: r6),
      icon: offer ? const Icon(Icons.more_time, color: C.warning, size: 36) : null,
      title: Text(offer ? 'Stay ${hText(left)} more?' : 'Check out now?', textAlign: offer ? TextAlign.center : null),
      content: Text(offer
          ? 'You have worked ${hText(worked)} today${late > 0 ? ' and came ${hText(late)} late' : ''}. If you stay ${hText(left)} more (until 12 am), it covers the missing time and today counts as a full day.'
          : left > 0 ? 'You have worked ${hText(worked)}. ${hText(left)} of today is still missing.' : 'You have completed your hours for today.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(offer ? 'Check out anyway' : 'Check out')),
        offer ? FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')) : TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
      ],
    );
  }
}

/// One separate working session of the day: normal, client visit or additional time.
class SessionTile extends StatelessWidget {
  final Map s;
  const SessionTile(this.s, {super.key});
  @override
  Widget build(BuildContext context) {
    final (label, icon, color) = switch (s['type']) {
      'VISIT' => ('Client visit', Icons.business_center_outlined, const Color(0xFF2F7FC1)),
      'ADDITIONAL' => ('Additional time', Icons.more_time, C.warning),
      _ => ('Working', Icons.work_outline, C.primary),
    };
    final open = s['status'] == 'OPEN';
    final notes = [label, if (s['verify'] == 'UNVERIFIED') 'not confirmed' else if (s['automatic'] == true && s['type'] != 'VISIT') 'checked in automatically', if (open) 'now'];
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 18, color: color),
      title: Text('${fmtT(s['in'])} – ${open ? 'now' : fmtT(s['out'])}'),
      subtitle: Text(notes.where((x) => x != 'now').join(' · ')),
      trailing: Text(hText((s['minutes'] as num).round()), style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }
}

String _eventLabel(Map e) {
  final auto = e['source'] == 'geofence';
  switch (e['type']) {
    case 'CHECK_IN': return 'Checked in';
    case 'CHECK_OUT': return auto ? 'Checked out (left office)' : 'Checked out';
    case 'BREAK_START': return e['method'] == 'visit' ? 'Left for client visit' : auto ? 'Left office (checked out)' : 'Break started';
    case 'BREAK_END': return auto ? 'Back in office (checked in again)' : 'Break ended';
    case 'EXTRA_IN': return 'Extra hours started';
    case 'EXTRA_OUT': return switch (e['method']) { 'outside' => 'Extra hours stopped outside the office (counted until you left)', 'not_stopped' => 'Extra hours not stopped: not counted', 'lost' => 'Extra hours ended (left the office)', 'end_time' => 'Extra hours stopped at the end time', 'no_location' => 'Extra hours ended: no location from the office for 30 min (counted until last seen)', 'admin' => 'Extra hours stopped by admin', 'admin_not_counted' => 'Extra hours stopped by admin: not counted', _ => 'Extra hours ended' };
  }
  return (e['type'] as String).replaceAll('_', ' ').toLowerCase();
}
