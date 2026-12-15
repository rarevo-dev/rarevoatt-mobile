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
import 'visits.dart';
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
    final sure = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
          shape: const RoundedRectangleBorder(borderRadius: r6),
          title: const Text('Log out?'),
          content: const Text('After logging out you need your admin\'s approval to log in again.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Log out'))],
        ));
    if (sure != true) return;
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
            _tile(Icons.event_available_outlined, 'Leave & balance', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LeaveScreen()))),
            const Divider(height: 1),
            _tile(Icons.business_center_outlined, 'Client visits', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitsScreen()))),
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
  Map? summary;
  final f = DateFormat('yyyy-MM-dd');

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Future.wait([Api.get('/leave/requests'), Api.get('/leave/types'), Api.get('/leave/summary')]);
      if (mounted) setState(() { reqs = r[0]; types = r[1]; summary = r[2]; });
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Map? _typeSummary(String? id) => (summary?['types'] as List?)?.cast<Map>().where((t) => t['id'] == id).firstOrNull;

  Future<void> request() async {
    String? type = types.isNotEmpty ? types.first['id'] : null;
    var dates = <DateTime>{};
    final reason = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final ts = _typeSummary(type);
        final sorted = dates.toList()..sort();
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Request leave', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'Leave type'), items: [for (final t in types) DropdownMenuItem(value: t['id'] as String, child: Text(t['name']))], onChanged: (v) => set(() => type = v)),
            if (ts != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Left this month: ${ts['remainingThisMonth']}  ·  left this year: ${ts['remainingYear']}', style: const TextStyle(color: C.primary, fontSize: 13))),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_calendar_outlined, size: 18),
              onPressed: () async {
                final r = await showDialog<Set<DateTime>>(context: ctx, builder: (_) => MultiDatePicker(initial: dates));
                if (r != null) set(() => dates = r);
              },
              label: Text(dates.isEmpty ? 'Select dates (one or more)' : '${dates.length} day${dates.length == 1 ? '' : 's'} selected'),
            ),
            if (sorted.isNotEmpty) Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 4, runSpacing: 4, children: [for (final d in sorted) Chip(label: Text(DateFormat('d MMM').format(d)), visualDensity: VisualDensity.compact, onDeleted: () => set(() => dates.remove(d)))]),
            ),
            const SizedBox(height: 10),
            TextField(controller: reason, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason')),
            const SizedBox(height: 14),
            FilledButton(onPressed: type == null || dates.isEmpty ? null : () => Navigator.pop(ctx, true), child: const Text('Continue')),
          ]),
        );
      }),
    );
    if (ok != true || type == null || dates.isEmpty) return;
    final list = (dates.toList()..sort()).map(f.format).toList();
    try {
      // How many days are paid and how many loss of pay, with this month's balance.
      final p = await Api.post('/leave/preview', {'leaveTypeId': type, 'dates': list});
      if (!mounted) return;
      final lop = (p['lop'] as num).toInt(), paid = (p['paid'] as num).toInt(), skipped = (p['skipped'] as num?)?.toInt() ?? 0;
      if (paid + lop == 0) return toast(context, 'These days are holidays or weekly offs', error: true);
      final go = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
            shape: const RoundedRectangleBorder(borderRadius: r6),
            title: Text(lop == 0 ? 'Send leave request?' : paid == 0 ? 'No leave left' : 'Some days are loss of pay'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$paid paid leave day${paid == 1 ? '' : 's'}'),
              if (lop > 0) Text('$lop loss of pay day${lop == 1 ? '' : 's'}: ${(p['lopDates'] as List).map((d) => DateFormat('d MMM').format(DateTime.parse(d))).join(', ')}', style: const TextStyle(color: C.danger)),
              if (skipped > 0) Text('$skipped holiday / weekly off day${skipped == 1 ? '' : 's'} not counted', style: const TextStyle(color: C.muted, fontSize: 13)),
              if (lop > 0) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Your leave for that month is used up. You can still send the request as loss of pay.', style: TextStyle(fontSize: 13))),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(lop > 0 ? 'Send with loss of pay' : 'Send request')),
            ],
          ));
      if (go != true) return;
      await Api.post('/leave/requests', {'leaveTypeId': type, 'dates': list, 'reason': reason.text, 'acceptLop': true});
      if (!mounted) return;
      toast(context, 'Leave requested');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> cancel(Map r) async {
    try {
      await Api.delete('/leave/requests/${r['id']}');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  List<String> _days(Map r) {
    final ds = (r['dates'] as List?) ?? const [];
    if (ds.isNotEmpty) return ds.cast<String>();
    final a = DateTime.parse(r['fromDate']), b = DateTime.parse(r['toDate']);
    return [for (var d = a; !d.isAfter(b); d = d.add(const Duration(days: 1))) d.toIso8601String()];
  }

  Widget _stat(String l, dynamic v, {Color? color}) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l, style: const TextStyle(color: C.muted, fontSize: 12)),
        Text('$v', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: color)),
      ]));

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final df = DateFormat('d MMM');
    return Scaffold(
      appBar: AppBar(title: const Text('Leave')),
      floatingActionButton: FloatingActionButton.extended(backgroundColor: C.primary, foregroundColor: Colors.white, shape: const RoundedRectangleBorder(borderRadius: r6), onPressed: request, icon: const Icon(Icons.add), label: const Text('Request leave')),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          if (s != null) Box(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Leave ${s['year']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const Divider(height: 20),
            Row(children: [_stat('Yearly', s['totalYearly']), _stat('Used', s['totalUsed']), _stat('Loss of pay', s['totalLop'], color: (s['totalLop'] as num) > 0 ? C.danger : null)]),
            const SizedBox(height: 10),
            for (final t in (s['types'] as List)) Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Expanded(child: Text(t['name'], style: const TextStyle(fontWeight: FontWeight.w500))),
                Text('${t['remainingThisMonth']} left this month  ·  ${t['remainingYear']} this year', style: const TextStyle(color: C.muted, fontSize: 13)),
              ]),
            ),
            const SizedBox(height: 8),
            Text('${s['holidays']} holidays this year. Leave builds up every month${(s['types'] as List).any((t) => t['carryForward'] == true) ? ' and unused days move to the next month' : ''}.${(s['absentDays'] as num) > 0 ? ' Absent days: ${s['absentDays']} (${s['absentLop']} loss of pay).' : ''}', style: const TextStyle(color: C.muted, fontSize: 12)),
          ])),
          const SectionTitle('Requests'),
          if (reqs.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No leave requests', style: TextStyle(color: C.muted)))),
          for (final r in reqs) Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Box(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(r['leaveType']['name'], style: const TextStyle(fontWeight: FontWeight.w600))),
                StatusBadge(r['status'] == 'PENDING' ? 'LATE' : r['status'] == 'APPROVED' ? 'PRESENT' : 'ABSENT', label: statusLabel(r['status'])),
              ]),
              const SizedBox(height: 4),
              Text(_days(r).map((d) => df.format(DateTime.parse(d))).join(', '), style: const TextStyle(color: C.muted)),
              if ((r['lopDays'] ?? 0) > 0) Text('${r['paidDays']} paid · ${r['lopDays']} loss of pay', style: const TextStyle(color: C.danger, fontSize: 13)),
              if (r['status'] == 'PENDING') Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => cancel(r), child: const Text('Cancel request'))),
            ])),
          ),
        ]),
      ),
    );
  }
}

/// Pick any days in any months (not only a range). Returns the chosen days.
class MultiDatePicker extends StatefulWidget {
  final Set<DateTime> initial;
  const MultiDatePicker({super.key, required this.initial});
  @override
  State<MultiDatePicker> createState() => _MultiDatePickerState();
}

class _MultiDatePickerState extends State<MultiDatePicker> {
  late Set<DateTime> sel = {...widget.initial};
  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  final first = DateTime.now().subtract(const Duration(days: 30));

  @override
  Widget build(BuildContext context) {
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final lead = DateTime(month.year, month.month, 1).weekday % 7; // Sunday first
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: r6),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      title: Row(children: [
        IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => month = DateTime(month.year, month.month - 1))),
        Expanded(child: Text(DateFormat('MMMM yyyy').format(month), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16))),
        IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => month = DateTime(month.year, month.month + 1))),
      ]),
      content: SizedBox(width: 320, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [for (final d in ['S', 'M', 'T', 'W', 'T', 'F', 'S']) Expanded(child: Center(child: Text(d, style: const TextStyle(color: C.muted, fontSize: 12))))]),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < lead; i++) const SizedBox.shrink(),
            for (var d = 1; d <= days; d++) Builder(builder: (_) {
              final day = DateTime(month.year, month.month, d);
              final on = sel.contains(day), past = day.isBefore(DateUtils.dateOnly(first));
              return InkWell(
                borderRadius: r6,
                onTap: past ? null : () => setState(() => on ? sel.remove(day) : sel.add(day)),
                child: Container(
                  margin: const EdgeInsets.all(2),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: on ? C.primary : null, borderRadius: r6),
                  child: Text('$d', style: TextStyle(color: on ? Colors.white : past ? C.muted.withOpacity(.4) : C.text, fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
                ),
              );
            }),
          ],
        ),
        Text('${sel.length} day${sel.length == 1 ? '' : 's'} selected. Tap days to add or remove.', style: const TextStyle(color: C.muted, fontSize: 12)),
      ])),
      actions: [
        TextButton(onPressed: () => setState(() => sel.clear()), child: const Text('Clear')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, sel), child: const Text('Done')),
      ],
    );
  }
}
