import 'dart:io';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/api.dart';
import '../theme.dart';
import 'shell.dart';
import 'widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final id = TextEditingController(), pw = TextEditingController();
  bool busy = false, hide = true;
  String? error;

  Future<void> login() async {
    setState(() { busy = true; error = null; });
    try {
      final info = await PackageInfo.fromPlatform();
      final r = await Api.post('/auth/employee/login', {
        'employeeCode': id.text.trim(), 'password': pw.text,
        'deviceId': await Api.deviceId(), 'platform': Platform.isIOS ? 'IOS' : 'ANDROID', 'appVersion': '${info.version}+${info.buildNumber}',
      });
      await Api.setToken(r['token']);
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => r['mustChangePassword'] == true ? const ChangePasswordScreen(forced: true) : const Shell()), (_) => false);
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
                  Container(width: 52, height: 52, decoration: const BoxDecoration(color: C.primary, borderRadius: r6), alignment: Alignment.center, child: const Text('RA', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18))),
                  const SizedBox(height: 20),
                  const Text('Welcome to RarevoAtt', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text('Sign in with the Employee ID from your admin.', style: TextStyle(color: C.muted)),
                  const SizedBox(height: 28),
                  TextField(controller: id, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Employee ID', hintText: 'RVA0001', prefixIcon: Icon(Icons.badge_outlined, size: 20))),
                  const SizedBox(height: 12),
                  TextField(controller: pw, obscureText: hide, onSubmitted: (_) => login(), decoration: InputDecoration(labelText: 'Password', prefixIcon: const Icon(Icons.lock_outline, size: 20), suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20), onPressed: () => setState(() => hide = !hide)))),
                  Align(alignment: Alignment.centerRight, child: TextButton(onPressed: forgot, child: const Text('Forgot password?'))),
                  if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: const TextStyle(color: C.danger))),
                  FilledButton(onPressed: busy ? null : login, child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Login')),
                ]),
              ),
            ),
          ),
        ),
      );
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
