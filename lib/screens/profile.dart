import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/api.dart';
import '../services/device.dart';
import '../services/geofence.dart';
import '../services/outbox.dart';
import '../services/updater.dart';
import '../theme.dart';
import 'login.dart';
import 'widgets.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Map? me;
  String version = '';

  @override
  void initState() {
    super.initState();
    Api.getCached('/auth/me').then((r) => mounted ? setState(() => me = r.$1) : null).catchError((_) {});
    PackageInfo.fromPlatform().then((i) => setState(() => version = '${i.version} (${i.buildNumber})'));
  }

  Future<void> logout() async {
    await Outbox.flush();
    final waiting = (await Outbox.items()).length;
    if (waiting > 0 && mounted) {
      final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
            shape: const RoundedRectangleBorder(borderRadius: r6),
            title: const Text('Attendance not sent yet'),
            content: Text('$waiting attendance ${waiting == 1 ? 'entry is' : 'entries are'} saved on this phone and not sent yet because there is no internet. Logging out deletes ${waiting == 1 ? 'it' : 'them'}.'),
            actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay logged in')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Log out anyway'))],
          ));
      if (ok != true) return;
    }
    await Outbox.clear();
    await Api.clearCache();
    // The logout and where it happened are recorded for the admin; this device can then be replaced by another.
    try { await Api.post('/auth/logout', await Device.withLocation()); } catch (_) {}
    await GeofenceService.clear();
    await Api.setToken(null);
    if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Box(child: Row(children: [
            Container(width: 52, height: 52, decoration: const BoxDecoration(color: C.light, borderRadius: r6), alignment: Alignment.center,
                child: Text((me?['name'] ?? '?').toString().split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join().toUpperCase(), style: const TextStyle(color: C.dark, fontWeight: FontWeight.w700, fontSize: 18))),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(me?['name'] ?? '…', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
              Text('${me?['employeeCode'] ?? ''}  ·  ${me?['designation'] ?? 'Employee'}', style: const TextStyle(color: C.muted)),
            ])),
          ])),
          const SizedBox(height: 12),
          Box(child: Column(children: [
            KV('Department', me?['department']?['name'] ?? '–'),
            KV('Office', me?['office']?['name'] ?? '–'),
            KV('Shift', me?['shift'] == null ? '–' : '${me!['shift']['startTime']} – ${me!['shift']['endTime']}'),
            KV('Email', me?['email'] ?? '–'),
            KV('Phone', me?['phone'] ?? '–'),
          ])),
          const SizedBox(height: 12),
          Box(padding: EdgeInsets.zero, child: Column(children: [
            _tile(Icons.event_available_outlined, 'Leave requests', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LeaveScreen()))),
            const Divider(height: 1),
            _tile(Icons.lock_outline, 'Change password', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordScreen()))),
            const Divider(height: 1),
            _tile(Icons.system_update_outlined, 'Check for updates', () => Updater.check(context)),
            const Divider(height: 1),
            _tile(Icons.logout, 'Log out', logout, color: C.danger),
          ])),
          const SizedBox(height: 16),
          Center(child: Text('RarevoAtt v$version', style: const TextStyle(color: C.muted, fontSize: 12))),
        ]),
      );

  Widget _tile(IconData i, String t, VoidCallback onTap, {Color? color}) => ListTile(leading: Icon(i, color: color ?? C.text, size: 21), title: Text(t, style: TextStyle(color: color, fontWeight: FontWeight.w500)), trailing: const Icon(Icons.chevron_right, size: 20, color: C.muted), onTap: onTap);
}

class LeaveScreen extends StatefulWidget {
  const LeaveScreen({super.key});
  @override
  State<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends State<LeaveScreen> {
  List reqs = [], types = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await Future.wait([Api.get('/leave/requests'), Api.get('/leave/types')]);
    if (mounted) setState(() { reqs = r[0]; types = r[1]; });
  }

  Future<void> request() async {
    String? type = types.isNotEmpty ? types.first['id'] : null;
    DateTimeRange? range;
    final reason = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Request leave', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'Leave type'), items: [for (final t in types) DropdownMenuItem(value: t['id'] as String, child: Text(t['name']))], onChanged: (v) => set(() => type = v)),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () async {
                  final r = await showDateRangePicker(context: ctx, firstDate: DateTime.now().subtract(const Duration(days: 30)), lastDate: DateTime.now().add(const Duration(days: 365)));
                  if (r != null) set(() => range = r);
                },
                child: Text(range == null ? 'Select dates' : '${DateFormat('d MMM').format(range!.start)} – ${DateFormat('d MMM').format(range!.end)}'),
              ),
              const SizedBox(height: 10),
              TextField(controller: reason, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason')),
              const SizedBox(height: 14),
              FilledButton(onPressed: type == null || range == null ? null : () => Navigator.pop(ctx, true), child: const Text('Submit request')),
            ]),
          )),
    );
    if (ok != true) return;
    try {
      final f = DateFormat('yyyy-MM-dd');
      await Api.post('/leave/requests', {'leaveTypeId': type, 'fromDate': f.format(range!.start), 'toDate': f.format(range!.end), 'reason': reason.text});
      toast(context, 'Leave requested');
      load();
    } catch (e) {
      toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Leave')),
        floatingActionButton: FloatingActionButton.extended(backgroundColor: C.primary, foregroundColor: Colors.white, shape: const RoundedRectangleBorder(borderRadius: r6), onPressed: request, icon: const Icon(Icons.add), label: const Text('Request leave')),
        body: RefreshIndicator(
          onRefresh: load,
          child: reqs.isEmpty
              ? ListView(children: const [Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No leave requests', style: TextStyle(color: C.muted))))])
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: reqs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final r = reqs[i];
                    final f = DateFormat('d MMM');
                    return Box(child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r['leaveType']['name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('${f.format(DateTime.parse(r['fromDate']))} – ${f.format(DateTime.parse(r['toDate']))}', style: const TextStyle(color: C.muted)),
                      ])),
                      StatusBadge(r['status'] == 'PENDING' ? 'LATE' : r['status'] == 'APPROVED' ? 'PRESENT' : 'ABSENT', label: statusLabel(r['status'])),
                    ]));
                  },
                ),
        ),
      );
}
