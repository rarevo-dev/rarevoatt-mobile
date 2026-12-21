import '../services/day_state.dart';
import 'leave_days.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/api.dart';
import '../services/device.dart';
import '../services/geofence.dart';
import '../services/outbox.dart';
import '../services/consent.dart';
import '../services/platform.dart';
import '../services/updater.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import '../theme.dart';
import 'corrections.dart';
import 'login.dart';
import 'visits.dart';
import 'period_card.dart';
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

  /// Battery saving stops the arrival detection on many phones; only the phone's settings can switch it off.
  Future<void> background() async {
    final go = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
          shape: const RoundedRectangleBorder(borderRadius: r6),
          title: const Text('Work in the background'),
          content: const Text('So that arriving at and leaving the office is detected when the app is closed:\n\n1. Open the app settings\n2. Battery: choose "Unrestricted"\n3. Location: choose "Allow all the time"'),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Open settings'))],
        ));
    if (go == true) await openAppSettings();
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
            _tile(Icons.calendar_view_month_outlined, 'My hours (late, LOP, extra)', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PeriodScreen()))),
            const Divider(height: 1),
            _tile(Icons.event_available_outlined, 'Leave & balance', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LeaveScreen()))),
            const Divider(height: 1),
            _tile(Icons.business_center_outlined, 'Client visits', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitsScreen()))),
            const Divider(height: 1),
            _tile(Icons.edit_calendar_outlined, 'Time corrections', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrectionsScreen()))),
            const Divider(height: 1),
            _tile(Icons.lock_outline, 'Change password', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordScreen()))),
            const Divider(height: 1),
            _tile(Icons.system_update_outlined, 'Check for updates', () => Updater.check(context, asked: true)),
            if (!isWeb) ...[const Divider(height: 1), _tile(Icons.battery_saver_outlined, 'Work in the background (battery)', background)],
            const Divider(height: 1),
            _tile(Icons.privacy_tip_outlined, 'Privacy policy', openPrivacyPolicy),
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

/// What an employee can ask for: leave from the pool, extra leave beyond the balance, or work from home.
const _kinds = {'LEAVE': 'Leave', 'EXTRA': 'Extra leave', 'WFH': 'Work from home'};

class _LeaveScreenState extends State<LeaveScreen> {
  List reqs = [], types = [];
  Map? summary;
  bool showMonths = false, showHolidays = false;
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

  String _n(dynamic v) {
    // Leave days always with 2 decimals, e.g. 13.17 or -1.00.
    final d = (v as num?)?.toDouble() ?? 0;
    return d.toStringAsFixed(2);
  }

  /// One date of a saved request, as the form has it.
  static LeavePart _partOf(Map r) {
    TimeOfDay t(String v) => TimeOfDay(hour: int.parse(v.substring(0, 2)), minute: int.parse(v.substring(3, 5)));
    return r['half'] == 'HOURS' ? LeavePart('HOURS', t(r['leaveFrom']), t(r['leaveTo'])) : r['half'] == null ? LeavePart.full : LeavePart(r['half']);
  }

  /// Dates asked for together are one request.
  List<Map> _together(Map r) => r['groupId'] == null ? [r] : reqs.cast<Map>().where((x) => x['groupId'] == r['groupId'] && x['status'] == r['status']).toList();

  /// Ask for leave or work from home, or change a request ([old]).
  Future<void> request([String kind = 'LEAVE', Map? old]) async {
    if (old != null) kind = old['kind'] ?? 'LEAVE';
    final approved = old?['status'] == 'APPROVED';
    final sick = types.cast<Map>().where((t) => (t['name'] as String).toLowerCase().contains('sick')).firstOrNull;
    final first = types.cast<Map?>().firstOrNull?['id'] as String?;
    String? type = kind == 'EXTRA' ? (sick?['id'] ?? first) : first;
    if (old != null && types.any((t) => t['id'] == old['leaveTypeId'])) type = old['leaveTypeId'];
    var days = <DateTime, LeavePart>{if (old != null) for (final r in _together(old)) for (final d in _days(r)) DateTime.parse(d.substring(0, 10)): _partOf(r)};
    final shift = (await DayState.cached('/me/attendance/today'))?['shift'] as Map?;
    if (!mounted) return;
    final reason = TextEditingController(text: old?['reason']);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final s = summary;
        final needReason = kind != 'LEAVE';
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(old == null ? 'New request' : 'Change ${_kinds[kind]!.toLowerCase()} request', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            if (approved) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('This request is approved. After you change it, your admin has to approve it again.', style: TextStyle(color: C.danger, fontSize: 13))),
            if (old == null) Wrap(spacing: 6, children: [
              for (final k in _kinds.keys) ChoiceChip(label: Text(_kinds[k]!), selected: kind == k, onSelected: (_) => set(() { kind = k; if (k == 'EXTRA' && sick != null) type = sick['id']; }), selectedColor: C.light, shape: const RoundedRectangleBorder(borderRadius: r6)),
            ]),
            const SizedBox(height: 8),
            Text(
              kind == 'LEAVE' ? 'Paid from your leave balance. Days beyond what is left that month are loss of pay.'
                  : kind == 'EXTRA' ? 'More leave than your balance allows (for example when you are sick). Your admin decides if it is paid or loss of pay.'
                  : 'Work from home on these days. Your admin approves or rejects it.',
              style: const TextStyle(color: C.muted, fontSize: 13)),
            if (s != null && kind != 'WFH') Padding(padding: const EdgeInsets.only(top: 6), child: Text('Left this month: ${_n(s['closing'] ?? s['remainingThisMonth'])}  ·  left this year: ${_n(s['balance'] ?? s['remainingYear'])}', style: TextStyle(color: ((s['closing'] ?? 0) as num) < 0 ? C.danger : C.primary, fontSize: 13, fontWeight: FontWeight.w600))),
            if (s != null && kind == 'WFH' && s['wfh'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(s['wfh']['limit'] == null ? 'Work from home this month: ${s['wfh']['used']} day(s)' : 'Work from home this month: ${s['wfh']['used']} of ${s['wfh']['limit']} used${(s['wfh']['pending'] ?? 0) > 0 ? ', ${s['wfh']['pending']} waiting' : ''}', style: const TextStyle(color: C.wfh, fontSize: 13, fontWeight: FontWeight.w600))),
            const SizedBox(height: 12),
            if (kind != 'WFH' && types.isNotEmpty) ...[
              DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'Kind of leave'), items: [for (final t in types) DropdownMenuItem(value: t['id'] as String, child: Text(t['name']))], onChanged: (v) => set(() => type = v)),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_calendar_outlined, size: 18),
              onPressed: () async {
                final r = await showDialog<Set<DateTime>>(context: ctx, builder: (_) => MultiDatePicker(initial: days.keys.toSet()));
                if (r != null) set(() => days = {for (final d in r) d: days[d] ?? LeavePart.full}); // keeps what was chosen before
              },
              label: Text(days.isEmpty ? 'Select dates (one or more)' : '${days.length} date${days.length == 1 ? '' : 's'} selected · change'),
            ),
            const SizedBox(height: 10),
            if (kind == 'WFH')
              Wrap(spacing: 4, runSpacing: 4, children: [for (final d in days.keys.toList()..sort()) Chip(label: Text(DateFormat('d MMM').format(d)), visualDensity: VisualDensity.compact, onDeleted: () => set(() => days = {...days}..remove(d)))])
            else
              LeaveDays(days: days, shift: shift, onChanged: (v) => set(() => days = v)),
            const SizedBox(height: 10),
            TextField(controller: reason, maxLines: 3, onChanged: (_) => set(() {}), decoration: InputDecoration(labelText: needReason ? 'Reason (required)' : 'Reason', hintText: kind == 'EXTRA' ? 'e.g. Fever, doctor advised rest' : kind == 'WFH' ? 'Why you need to work from home' : null)),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: days.isEmpty || days.values.any((p) => !p.valid) || (needReason && reason.text.trim().length < 3) || (kind != 'WFH' && types.isNotEmpty && type == null) ? null : () => Navigator.pop(ctx, true),
              child: Text(kind == 'LEAVE' ? 'Continue' : old == null ? 'Send request' : 'Save changes')),
          ])),
        );
      }),
    );
    if (ok != true || days.isEmpty) return;
    final list = (days.keys.toList()..sort()).map(f.format).toList();
    final parts = {for (final e in days.entries) f.format(e.key): e.value.value};
    try {
      if (kind == 'LEAVE') {
        // How many days are paid and how many loss of pay, with this month's balance.
        final p = await Api.post('/leave/preview', {if (old != null) 'id': old['id'], 'kind': 'LEAVE', 'dates': list, 'parts': parts});
        if (!mounted) return;
        final lop = p['lop'] as num, paid = p['paid'] as num, skipped = (p['skipped'] as num?)?.toInt() ?? 0;
        if (paid + lop == 0) return toast(context, 'These days are holidays or weekly offs', error: true);
        final go = await showDialog<String>(context: context, builder: (c) => AlertDialog(
              shape: const RoundedRectangleBorder(borderRadius: r6),
              title: Text(lop == 0 ? (old == null ? 'Send leave request?' : 'Save the changes?') : paid == 0 ? 'No leave left' : 'Some days are loss of pay'),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$paid paid leave day${paid == 1 ? '' : 's'}'),
                if (lop > 0) Text('$lop loss of pay day${lop == 1 ? '' : 's'}: ${(p['lopDates'] as List).map((d) => DateFormat('d MMM').format(DateTime.parse(d))).join(', ')}', style: const TextStyle(color: C.danger)),
                if (skipped > 0) Text('$skipped holiday / weekly off day${skipped == 1 ? '' : 's'} not counted', style: const TextStyle(color: C.muted, fontSize: 13)),
                if (lop > 0) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Your leave for that month is used up. Send it as loss of pay, or ask for extra leave with a reason (for example sick leave) and your admin decides.', style: TextStyle(fontSize: 13))),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                if (lop > 0 && old == null) TextButton(onPressed: () => Navigator.pop(c, 'extra'), child: const Text('Ask for extra leave')),
                FilledButton(onPressed: () => Navigator.pop(c, 'send'), child: Text(lop > 0 ? 'Send with loss of pay' : old == null ? 'Send request' : 'Save changes')),
              ],
            ));
        if (go == 'extra') { await request('EXTRA'); return; }
        if (go != 'send') return;
      }
      final body = {'kind': kind, if (kind != 'WFH' && type != null) 'leaveTypeId': type, 'dates': list, if (kind != 'WFH') 'parts': parts, 'reason': reason.text.trim(), 'acceptLop': true};
      await (old == null ? Api.post('/leave/requests', body) : Api.put('/leave/requests/${old['id']}', body));
      if (!mounted) return;
      toast(context, old == null ? '${_kinds[kind]} requested' : 'Changes sent to your admin');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  /// Every credit and deduction this year, with the running balance.
  Future<void> showLedger() async {
    try {
      final d = await Api.get('/leave/ledger');
      if (!mounted) return;
      final df = DateFormat('d MMM');
      showModalBottomSheet(context: context, isScrollControlled: true, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))), builder: (c) => DraggableScrollableSheet(
        expand: false, initialChildSize: .75, maxChildSize: .95,
        builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
          Text('Leave ledger ${d['year']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          Text('Balance now: ${_n(d['balance'])}. Waiting and rejected requests never change it.', style: const TextStyle(color: C.muted, fontSize: 13)),
          const Divider(height: 20),
          for (final l in (d['lines'] as List)) Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              SizedBox(width: 56, child: Text(df.format(DateTime.parse(l['date'])), style: const TextStyle(color: C.muted, fontSize: 13))),
              Expanded(child: Text(l['label'], style: const TextStyle(fontSize: 13))),
              SizedBox(width: 52, child: Text('${(l['days'] as num) > 0 ? '+' : ''}${_n(l['days'])}', textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: (l['days'] as num) < 0 ? C.danger : (l['days'] as num) > 0 ? C.primary : C.muted))),
              SizedBox(width: 52, child: Text(_n(l['balance']), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            ]),
          ),
        ]),
      ));
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> cancel(Map r) async {
    if (r['status'] == 'PENDING') {
      if (!await confirmCancel(context, 'Cancel this request?', _together(r).length > 1 ? 'All dates asked for together are cancelled.' : 'Your admin will not see it any more.', 'Cancel request')) return;
    } else {
      final go = await showDialog<bool>(context: context, builder: (c) => AlertDialog(shape: const RoundedRectangleBorder(borderRadius: r6), title: const Text('Cancel this leave?'), content: const Text('The days go back to your leave balance.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Cancel leave'))]));
      if (go != true) return;
    }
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

  Widget _tile(IconData i, String l, dynamic v, Color c) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.withOpacity(.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withOpacity(.18))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Icon(i, size: 18, color: c),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v is num ? _n(v) : '$v', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19, color: c))),
          Text(l, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 11, height: 1.1)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final df = DateFormat('d MMM');
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final p = s?['policy'] as Map?;
    return Scaffold(
      appBar: AppBar(title: const Text('Leave'), actions: [TextButton.icon(onPressed: showLedger, icon: const Icon(Icons.receipt_long_outlined, size: 18), label: const Text('Ledger'))]),
      floatingActionButton: FloatingActionButton.extended(backgroundColor: C.primary, foregroundColor: Colors.white, shape: const RoundedRectangleBorder(borderRadius: r6), onPressed: request, icon: const Icon(Icons.add), label: const Text('New request')),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          if (s != null) Box(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Leave ${s['year']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const Divider(height: 20),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: .98,
              children: [
                _tile(Icons.event_available, ((s['monthLop'] as num?) ?? 0) > 0 ? 'Left this month (minus = LOP)' : 'Left this month', ((s['monthLop'] as num?) ?? 0) > 0 ? -(s['monthLop'] as num) : s['closing'] ?? s['remainingThisMonth'], ((s['monthLop'] as num?) ?? 0) > 0 ? C.danger : C.primary),
                _tile(Icons.savings_outlined, 'Left this year', s['balance'] ?? s['remainingYear'], ((s['balance'] ?? s['remainingYear']) as num) < 0 ? C.danger : C.primary),
                _tile(Icons.calendar_today_outlined, 'Yearly total', s['entitled'] ?? s['totalYearly'], C.dark),
                _tile(Icons.check_circle_outline, 'Paid leave used', s['used'] ?? s['totalUsed'], C.leave),
                _tile(Icons.add_task, 'Extra (paid)', s['extraPaid'] ?? 0, C.wfh),
                _tile(Icons.money_off, 'Loss of pay', s['totalLop'] ?? 0, (s['totalLop'] as num? ?? 0) > 0 ? C.danger : C.muted),
                _tile(Icons.celebration_outlined, 'Holidays', s['holidays'] ?? 0, C.holiday),
                _tile(Icons.home_work_outlined, 'WFH this month', s['wfh'] == null ? (s['wfhDays'] ?? 0) : s['wfh']['limit'] == null ? '${s['wfh']['used']}' : '${s['wfh']['used']}/${s['wfh']['limit']}', C.wfh),
                _tile(Icons.hourglass_empty, 'Waiting', s['pendingRequests'] ?? 0, C.warning),
              ],
            ),
            const SizedBox(height: 10),
            if (p != null) Text('${_n(p['yearly'])} days a year: ${_n(p['monthlyAccrual'])} added every month${p['monthlyLimit'] != null ? ', up to ${_n(p['monthlyLimit'])} usable in a month' : ''}${p['carryForward'] == true ? '. Unused days move to the next month' : '. Unused days lapse at month end'}.${(s['absentDays'] as num) > 0 ? ' Absent days: ${s['absentDays']} (${s['absentLop']} loss of pay).' : ''}', style: const TextStyle(color: C.muted, fontSize: 12)),
            if (s['months'] != null) TextButton(style: TextButton.styleFrom(padding: EdgeInsets.zero), onPressed: () => setState(() => showMonths = !showMonths), child: Text(showMonths ? 'Hide months' : 'Month by month')),
            if (showMonths && s['months'] != null) Table(
              columnWidths: const {0: FlexColumnWidth(1.2)},
              children: [
                TableRow(children: [for (final h in const ['Month', 'Added', 'Usable', 'Used', 'Left']) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(h, style: const TextStyle(color: C.muted, fontSize: 12)))]),
                for (final m in (s['months'] as List)) TableRow(
                  decoration: m['month'] == s['currentMonth'] ? const BoxDecoration(color: C.light) : null,
                  children: [for (final v in [months[(m['month'] as int) - 1], _n(m['accrued']), _n(m['usable']), _n(m['used']), _n(m['remaining'])]) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(v, style: const TextStyle(fontSize: 13)))]),
              ],
            ),
          ])),
          if (s != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Box(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              InkWell(onTap: () => setState(() => showHolidays = !showHolidays), child: Row(children: [
                const Icon(Icons.celebration_outlined, size: 18, color: C.holiday), const SizedBox(width: 8),
                Expanded(child: Text('${s['holidays']} holiday${s['holidays'] == 1 ? '' : 's'} in ${s['year']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Icon(showHolidays ? Icons.expand_less : Icons.expand_more, color: C.muted),
              ])),
              if (showHolidays) for (final h in ((s['holidayList'] as List?) ?? const [])) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [SizedBox(width: 70, child: Text(df.format(DateTime.parse(h['date'])), style: const TextStyle(color: C.muted))), Expanded(child: Text(h['name']))])),
            ])),
          ),
          const SectionTitle('Requests'),
          if (reqs.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No requests', style: TextStyle(color: C.muted)))),
          for (final r in reqs) Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Box(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text([_kinds[r['kind'] ?? 'LEAVE'] ?? 'Leave', if (r['kind'] != 'WFH' && r['leaveType'] != null) r['leaveType']['name']].join(' · '), style: const TextStyle(fontWeight: FontWeight.w600))),
                StatusBadge(r['status'] == 'PENDING' ? 'LATE' : r['status'] == 'APPROVED' ? 'PRESENT' : r['status'] == 'CANCELLED' ? 'OUT' : 'ABSENT', label: statusLabel(r['status'])),
              ]),
              const SizedBox(height: 4),
              Text(_days(r).map((d) => df.format(DateTime.parse(d))).join(', '), style: const TextStyle(color: C.muted)),
              if (r['kind'] != 'WFH') Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [const Icon(Icons.schedule, size: 15, color: C.primary), const SizedBox(width: 6), Expanded(child: Text(DayState.leaveText(r as Map), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)))])),
              if (r['reason'] != null && (r['reason'] as String).isNotEmpty) Text('"${r['reason']}"', style: const TextStyle(fontSize: 13)),
              if (r['kind'] == 'EXTRA' && r['status'] == 'APPROVED') Text(r['extraPaid'] == true ? 'Approved as paid leave' : 'Approved as loss of pay', style: TextStyle(color: r['extraPaid'] == true ? C.primary : C.danger, fontSize: 13)),
              if (r['kind'] != 'EXTRA' && (r['lopDays'] ?? 0) > 0) Text('${r['paidDays']} paid · ${r['lopDays']} loss of pay', style: const TextStyle(color: C.danger, fontSize: 13)),
              if (r['adminNote'] != null) Text('Admin: ${r['adminNote']}', style: const TextStyle(color: C.muted, fontSize: 13)),
              ChangedLine(r as Map),
              if (r['status'] == 'PENDING' || (r['status'] == 'APPROVED' && _days(r).isNotEmpty && DateTime.parse(_days(r).first).isAfter(DateTime.now()))) Wrap(alignment: WrapAlignment.end, children: [
                TextButton.icon(onPressed: () => request('LEAVE', r), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Edit')),
                TextButton(onPressed: () => cancel(r), child: const Text('Cancel request')),
              ]),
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
  bool range = false; // tap the first and the last day: every day between is chosen
  DateTime? from;

  void tap(DateTime day, bool on) {
    if (!range) return setState(() => on ? sel.remove(day) : sel.add(day));
    if (from == null) return setState(() { from = day; if (day.weekday != DateTime.sunday) sel.add(day); });
    final a = day.isBefore(from!) ? day : from!, z = day.isBefore(from!) ? from! : day;
    setState(() {
      for (var d = a; !d.isAfter(z); d = DateTime(d.year, d.month, d.day + 1)) { if (d.weekday != DateTime.sunday) sel.add(d); }
      from = null;
    });
  }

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
                onTap: past ? null : () => tap(day, on),
                child: Container(
                  margin: const EdgeInsets.all(2),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: on ? C.primary : null, borderRadius: r6, border: from == day ? Border.all(color: C.dark, width: 2) : null),
                  child: Text('$d', style: TextStyle(color: on ? Colors.white : past ? C.muted.withOpacity(.4) : C.text, fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
                ),
              );
            }),
          ],
        ),
        Row(children: [
          Expanded(child: Text(range ? (from == null ? 'Tap the first day' : 'Now tap the last day') : '${sel.length} day${sel.length == 1 ? '' : 's'} selected. Tap days to add or remove.', style: const TextStyle(color: C.muted, fontSize: 12))),
          FilterChip(label: const Text('Range', style: TextStyle(fontSize: 12)), selected: range, onSelected: (v) => setState(() { range = v; from = null; }), visualDensity: VisualDensity.compact),
        ]),
        if (range) const Text('Every day from the first to the last is chosen, without Sundays. Holidays and weekly offs are not counted as leave.', style: TextStyle(color: C.muted, fontSize: 11)),
      ])),
      actions: [
        TextButton(onPressed: () => setState(() => sel.clear()), child: const Text('Clear')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, sel), child: const Text('Done')),
      ],
    );
  }
}
