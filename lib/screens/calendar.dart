import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../theme.dart';
import 'home.dart' show fmtT;
import 'widgets.dart';
import 'greeting.dart' show eventIcon;

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime sel = DateTime.now();
  Map? data;
  Map? report; // the month in numbers, from the server's monthly report

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final ym = DateFormat('yyyy-MM').format(month);
    Future<void> get(String path, void Function(Map?) use) async {
      try {
        final d = await Api.get(path, {'month': ym});
        if (mounted && ym == DateFormat('yyyy-MM').format(month)) setState(() => use(d as Map?)); // not an older month's late answer
      } catch (_) {}
    }
    await Future.wait([get('/me/attendance/calendar', (d) => data = d), get('/me/attendance/month', (d) => report = d)]);
  }

  String _k(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  Map? _rec(String k) => (data?['records'] as List?)?.cast<Map>().where((r) => (r['date'] as String).startsWith(k)).firstOrNull;
  Map? _day(String k) => (report?['days'] as List?)?.cast<Map>().where((d) => d['date'] == k && d['state'] == 'DONE' && ((d['checkIn'] != null) || (d['worked'] as num) > 0)).firstOrNull;
  Map? _hol(String k) => (data?['holidays'] as List?)?.cast<Map>().where((r) => (r['date'] as String).startsWith(k)).firstOrNull;
  Map? _leave(String k) => (data?['leaves'] as List?)?.cast<Map>().where((l) => (l['fromDate'] as String).substring(0, 10).compareTo(k) <= 0 && (l['toDate'] as String).substring(0, 10).compareTo(k) >= 0).firstOrNull;
  List<Map> _events(String k) => ((data?['events'] as List?) ?? const []).cast<Map>().where((e) => (e['date'] as String).startsWith(k)).toList();
  String? _status(String k) => _rec(k)?['status'] ?? (_hol(k) != null ? 'HOLIDAY' : _leave(k) != null ? (_leave(k)!['kind'] == 'WFH' ? 'WFH' : 'LEAVE') : null);

  void shift(int n) {
    setState(() { month = DateTime(month.year, month.month + n); data = null; report = null; });
    load();
  }

  @override
  Widget build(BuildContext context) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final offset = DateTime(month.year, month.month, 1).weekday % 7;
    final sk = _k(sel), r = _rec(sk), st = _status(sk);
    return Scaffold(
      appBar: AppBar(title: const Text('Calendar')),
      body: RefreshIndicator(
        color: C.primary,
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Box(child: Column(children: [
            Row(children: [
              IconButton(onPressed: () => shift(-1), icon: const Icon(Icons.chevron_left)),
              Expanded(child: Text(DateFormat('MMMM yyyy').format(month), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
              IconButton(onPressed: () => shift(1), icon: const Icon(Icons.chevron_right)),
            ]),
            const SizedBox(height: 6),
            Row(children: [for (final d in ['S', 'M', 'T', 'W', 'T', 'F', 'S']) Expanded(child: Center(child: Text(d, style: const TextStyle(color: C.muted, fontSize: 12, fontWeight: FontWeight.w600))))]),
            const SizedBox(height: 6),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: GridView.builder(
                key: ValueKey(month),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: offset + days,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisSpacing: 4, crossAxisSpacing: 4),
                itemBuilder: (_, i) {
                  if (i < offset) return const SizedBox();
                  final d = DateTime(month.year, month.month, i - offset + 1);
                  final s = _status(_k(d));
                  final isSel = _k(d) == sk;
                  return InkWell(
                    borderRadius: r6,
                    onTap: () => setState(() => sel = d),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      decoration: BoxDecoration(
                        color: s == null ? (d.weekday == DateTime.sunday ? C.danger.withOpacity(.05) : Colors.white) : statusColor(s).withOpacity(.12),
                        border: Border.all(color: isSel ? C.primary : C.border, width: isSel ? 1.5 : 1),
                        borderRadius: r6,
                      ),
                      alignment: Alignment.center,
                      child: Stack(fit: StackFit.expand, children: [
                        Center(child: Text('${d.day}', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: s != null ? statusColor(s) : d.weekday == DateTime.sunday ? C.danger : C.text))),
                        if (_events(_k(d)).isNotEmpty) Positioned(bottom: 3, left: 0, right: 0, child: Center(child: Container(width: 5, height: 5, decoration: const BoxDecoration(color: C.warning, shape: BoxShape.circle)))),
                      ]),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final s in ['PRESENT', 'ABSENT', 'LATE', 'HALF_DAY', 'LEAVE', 'WFH', 'HOLIDAY']) StatusBadge(s),
              const StatusBadge('ABSENT', label: 'Sunday'),
              Row(mainAxisSize: MainAxisSize.min, children: [Container(width: 7, height: 7, decoration: const BoxDecoration(color: C.warning, shape: BoxShape.circle)), const SizedBox(width: 5), const Text('Event', style: TextStyle(fontSize: 12, color: C.muted))]),
            ]),
          ])),
          if (report?['totals'] != null) ...[
            SectionTitle('${DateFormat('MMMM').format(month)} in numbers'),
            Box(child: MonthTotals(report!['totals'] as Map)),
          ],
          SectionTitle(DateFormat('EEEE, d MMMM').format(sel)),
          for (final e in _events(sk)) Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Box(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(eventIcon(e['kind']), style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e['title'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                if ((e['note'] ?? '').toString().isNotEmpty) Text(e['note'], style: const TextStyle(color: C.muted, fontSize: 13)),
              ])),
            ])),
          ),
          if (_hol(sk) != null && st != 'HOLIDAY') Padding(padding: const EdgeInsets.only(bottom: 8), child: Box(child: Row(children: [const Text('🎊', style: TextStyle(fontSize: 22)), const SizedBox(width: 10), Expanded(child: Text('Holiday: ${_hol(sk)!['name']}', style: const TextStyle(fontWeight: FontWeight.w600)))]))),
          Box(child: st == null
              ? Text(sel.weekday == DateTime.sunday ? 'Sunday: weekly off' : 'No attendance recorded', style: const TextStyle(color: C.muted))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  StatusBadge(st),
                  const SizedBox(height: 8),
                  KV('Check-in', fmtT(r?['checkIn'])),
                  KV('Check-out', fmtT(r?['checkOut'])),
                  KV('Total working hours', minH(r?['workMinutes'])),
                  KV('Break', fmtMin(r?['breakMinutes'])),
                  if (_day(sk) case final d?) ...[
                    KV('Required hours', hSigned(d['scheduled'])),
                    KV('Late at arrival', hSigned(d['late'])),
                    KV('Remaining hours', hSigned(d['remaining'])),
                    KV('Extra hours', '${hSigned(d['extra'])}${(d['extraPending'] as num) > 0 ? ' (${hSigned(d['extraPending'])} waiting)' : ''}'),
                    KV('Balance', hSigned(d['balance'], plus: true)),
                    if ((d['lop'] as num) > 0) KV('Loss of pay', hSigned(d['lop'])),
                  ] else KV('Late by', minH(r?['lateMinutes'])),
                  KV('Verification', r?['verifyStatus'] == null ? '–' : statusLabel(r!['verifyStatus'])),
                  if (_hol(sk) != null) KV('Holiday', _hol(sk)!['name']),
                  if (((r?['parts'] as List?) ?? const []).isNotEmpty) DayParts(r!['parts'] as List),
                  if (_leave(sk) != null) KV(_leave(sk)!['half'] != null ? 'Half-day leave (${_leave(sk)!['half'] == 'FIRST' ? 'morning' : 'afternoon'})' : _leave(sk)!['kind'] == 'WFH' ? 'Work from home' : _leave(sk)!['kind'] == 'EXTRA' ? 'Extra leave' : 'Leave', _leave(sk)!['kind'] == 'WFH' ? 'Approved' : (_leave(sk)!['leaveType']?['name'] ?? 'Leave')),
                ])),
        ]),
      ),
    );
  }
}
