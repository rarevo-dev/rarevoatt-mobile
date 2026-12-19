import 'package:flutter/material.dart';
import '../services/api.dart';
import '../services/consent.dart';
import '../services/device.dart';
import '../services/platform.dart';
import '../services/web_bridge.dart';
import '../theme.dart';
import 'shell.dart';
import 'widgets.dart';

class LoginScreen extends StatefulWidget {
  /// Shown above the form, e.g. why this device was logged out.
  final String? message;
  const LoginScreen({super.key, this.message});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final id = TextEditingController(), pw = TextEditingController();
  bool busy = false, hide = true;
  String? error;

  Future<void> login() async {
    await askLocationConsent(context); // before Android asks; "Not now" still logs in, without the location
    if (!mounted) return;
    setState(() { busy = true; error = null; });
    try {
      // Device details and location are recorded with every login (admins see them).
      final device = await Device.withLocation();
      final r = await Api.post('/auth/employee/login', {'employeeCode': id.text.trim(), 'password': pw.text, ...device});
      await Api.setToken(r['token']);
      Api.loggedOut.value = null;
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => r['mustChangePassword'] == true ? const ChangePasswordScreen(forced: true) : const Shell()), (_) => false);
    } on ApiException catch (e) {
      if ((e.code == 'DEVICE_LOCKED' || e.code == 'APPROVAL_REQUIRED') && mounted) {
        setState(() => error = null);
        await Navigator.push(context, MaterialPageRoute(builder: (_) => DeviceLockedScreen(employeeCode: id.text.trim(), password: pw.text, info: e.body, message: e.message)));
      } else {
        setState(() => error = e.message);
      }
    } on OfflineException {
      setState(() => error = 'No internet. Connect to log in.');
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> forgot() async {
    if (id.text.trim().isEmpty) return toast(context, 'Enter your Employee ID first', error: true);
    try {
      final r = await Api.post('/auth/employee/forgot-password', {'employeeCode': id.text.trim()});
      if (mounted) toast(context, r['message']);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Image.asset('assets/logo_full.png', height: 150)),
                  const SizedBox(height: 20),
                  const Center(child: Text('Welcome to RarevoAtt', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
                  const SizedBox(height: 4),
                  const Center(child: Text('Sign in with the Employee ID from your admin.', style: TextStyle(color: C.muted))),
                  if (isWeb && WebBridge.isIOS && !WebBridge.isStandalone) ...[const SizedBox(height: 16), const _InstallTip()],
                  if (widget.message != null) Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFFCF3E4), borderRadius: r6), child: Text(widget.message!, style: const TextStyle(color: Color(0xFF7A5010), fontSize: 13))),
                  ),
                  const SizedBox(height: 28),
                  TextField(controller: id, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Employee ID', hintText: 'RVA0001', prefixIcon: Icon(Icons.badge_outlined, size: 20))),
                  const SizedBox(height: 12),
                  TextField(controller: pw, obscureText: hide, onSubmitted: (_) => login(), decoration: InputDecoration(labelText: 'Password', prefixIcon: const Icon(Icons.lock_outline, size: 20), suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20), onPressed: () => setState(() => hide = !hide)))),
                  Align(alignment: Alignment.centerRight, child: TextButton(onPressed: forgot, child: const Text('Forgot password?'))),
                  if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: const TextStyle(color: C.danger))),
                  FilledButton(onPressed: busy ? null : login, child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Login')),
                  const SizedBox(height: 12),
                  const Text('Your ID works on one device at a time (app or web app). After you log out, your admin must approve your next login. Your device and location are recorded when you log in or out.', textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 12)),
                  const Center(child: TextButton(onPressed: openPrivacyPolicy, child: Text('Privacy policy', style: TextStyle(fontSize: 12)))),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// iPhone Safari: how to add the web app to the home screen (needed for notifications and full screen).
class _InstallTip extends StatelessWidget {
  const _InstallTip();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.light, borderRadius: r6),
        child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.add_to_home_screen, color: C.primary, size: 22),
          SizedBox(width: 10),
          Expanded(child: Text('Install the app: tap the Share button in Safari, then "Add to Home Screen". Open RarevoAtt from your home screen to get notifications.', style: TextStyle(fontSize: 13))),
        ]),
      );
}

/// Shown when this ID is already logged in on another device: log out there, or ask the admin (with a note).
class DeviceLockedScreen extends StatefulWidget {
  final String employeeCode, password, message;
  final Map info;
  const DeviceLockedScreen({super.key, required this.employeeCode, required this.password, required this.info, required this.message});
  @override
  State<DeviceLockedScreen> createState() => _DeviceLockedScreenState();
}

class _DeviceLockedScreenState extends State<DeviceLockedScreen> {
  final note = TextEditingController();
  bool busy = false;
  late bool sent = widget.info['requestPending'] == true;

  Future<void> send() async {
    setState(() => busy = true);
    try {
      final device = await Device.withLocation();
      final r = await Api.post('/auth/employee/device-request', {'employeeCode': widget.employeeCode, 'password': widget.password, 'note': note.text.trim(), ...device});
      if (!mounted) return;
      setState(() => sent = true);
      toast(context, r['message'] ?? 'Request sent');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final other = widget.info['activeDevice'] as Map?;
    final approval = widget.info['code'] == 'APPROVAL_REQUIRED';
    final rejected = widget.info['lastRejected'] as Map?;
    return Scaffold(
      appBar: AppBar(title: Text(approval ? 'Admin approval needed' : 'Logged in on another device')),
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: ListView(padding: const EdgeInsets.all(20), children: [
        const Icon(Icons.phonelink_lock, size: 56, color: C.warning),
        const SizedBox(height: 12),
        Text(widget.message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
        if (other != null) Padding(padding: const EdgeInsets.only(top: 14), child: Box(child: Row(children: [
          Icon(other['platform'] == 'WEB' ? Icons.language : Icons.smartphone, color: C.primary),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Logged in on', style: TextStyle(color: C.muted, fontSize: 12)),
            Text('${other['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
          ])),
        ]))),
        if (!approval) ...[
          const SectionTitle('Option 1: log out on that device'),
          const Text('Open RarevoAtt on your other device, go to Profile and tap Log out. Your admin then approves the login here.', style: TextStyle(color: C.muted)),
        ],
        SectionTitle(approval ? 'Ask your admin' : 'Option 2: ask your admin'),
        if (rejected != null && !sent) Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Your last request was rejected${rejected['note'] != null ? ': ${rejected['note']}' : '.'}', style: const TextStyle(color: C.danger)),
        ),
        if (sent) Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.light, borderRadius: r6),
          child: Text(approval ? 'Request sent. When your admin approves it, come back and log in here.' : 'Request sent. Your admin will log out your other device. Then come back and log in here.', style: const TextStyle(color: C.primary)),
        ),
        const SizedBox(height: 10),
        TextField(controller: note, maxLines: 3, maxLength: 500, decoration: const InputDecoration(labelText: 'Note for your admin', hintText: 'e.g. My old phone is broken, I am using this phone now')),
        FilledButton.icon(onPressed: busy ? null : send, icon: const Icon(Icons.send, size: 18), label: Text(sent ? 'Send again with this note' : 'Send request to admin')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Back to login')),
      ])))),
    );
  }
}

class ChangePasswordScreen extends StatefulWidget {
  final bool forced;
  const ChangePasswordScreen({super.key, this.forced = false});
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final cur = TextEditingController(), nw = TextEditingController(), conf = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> save() async {
    if (nw.text.length < 8) return setState(() => error = 'New password must be at least 8 characters');
    if (nw.text != conf.text) return setState(() => error = 'Passwords do not match');
    setState(() { busy = true; error = null; });
    try {
      final r = await Api.post('/auth/employee/change-password', {'currentPassword': cur.text, 'newPassword': nw.text});
      await Api.setToken(r['token']);
      if (!mounted) return;
      toast(context, 'Password changed');
      if (widget.forced) {
        Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const Shell()), (_) => false);
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Change password'), automaticallyImplyLeading: !widget.forced),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
            if (widget.forced) const Padding(padding: EdgeInsets.only(bottom: 16), child: Text('For your security, set a new password before you continue.', style: TextStyle(color: C.muted))),
            TextField(controller: cur, obscureText: true, decoration: InputDecoration(labelText: widget.forced ? 'Temporary password' : 'Current password')),
            const SizedBox(height: 12),
            TextField(controller: nw, obscureText: true, decoration: const InputDecoration(labelText: 'New password (8+ characters)')),
            const SizedBox(height: 12),
            TextField(controller: conf, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password')),
            const SizedBox(height: 12),
            if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: const TextStyle(color: C.danger))),
            FilledButton(onPressed: busy ? null : save, child: const Text('Save password')),
          ]),
        ),
      );
}
