import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../theme.dart';
import 'home.dart' show fmtT;
import 'widgets.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime sel = DateTime.now();
  Map? data;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final d = await Api.get('/me/attendance/calendar', {'month': DateFormat('yyyy-MM').format(month)});
      if (mounted) setState(() => data = d);
    } catch (_) {}
  }

  String _k(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  Map? _rec(String k) => (data?['records'] as List?)?.cast<Map>().where((r) => (r['date'] as String).startsWith(k)).firstOrNull;
  Map? _hol(String k) => (data?['holidays'] as List?)?.cast<Map>().where((r) => (r['date'] as String).startsWith(k)).firstOrNull;
  Map? _leave(String k) => (data?['leaves'] as List?)?.cast<Map>().where((l) => (l['fromDate'] as String).substring(0, 10).compareTo(k) <= 0 && (l['toDate'] as String).substring(0, 10).compareTo(k) >= 0).firstOrNull;
  String? _status(String k) => _rec(k)?['status'] ?? (_hol(k) != null ? 'HOLIDAY' : _leave(k) != null ? (_leave(k)!['kind'] == 'WFH' ? 'WFH' : 'LEAVE') : null);

  void shift(int n) {
    setState(() { month = DateTime(month.year, month.month + n); data = null; });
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
                        color: s == null ? Colors.white : statusColor(s).withOpacity(.12),
                        border: Border.all(color: isSel ? C.primary : C.border, width: isSel ? 1.5 : 1),
                        borderRadius: r6,
                      ),
                      alignment: Alignment.center,
                      child: Text('${d.day}', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: s == null ? C.text : statusColor(s))),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final s in ['PRESENT', 'ABSENT', 'LATE', 'HALF_DAY', 'LEAVE', 'WFH', 'HOLIDAY']) StatusBadge(s)]),
          ])),
          SectionTitle(DateFormat('EEEE, d MMMM').format(sel)),
          Box(child: st == null
              ? const Text('No attendance recorded', style: TextStyle(color: C.muted))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  StatusBadge(st),
                  const SizedBox(height: 8),
                  KV('Check-in', fmtT(r?['checkIn'])),
                  KV('Check-out', fmtT(r?['checkOut'])),
                  KV('Total working hours', fmtMin(r?['workMinutes'])),
                  KV('Break', fmtMin(r?['breakMinutes'])),
                  KV('Late by', (r?['lateMinutes'] ?? 0) > 0 ? '${r!['lateMinutes']} min' : '–'),
                  KV('Verification', r?['verifyStatus'] == null ? '–' : statusLabel(r!['verifyStatus'])),
                  if (_hol(sk) != null) KV('Holiday', _hol(sk)!['name']),
                  if (_leave(sk) != null) KV(_leave(sk)!['kind'] == 'WFH' ? 'Work from home' : _leave(sk)!['kind'] == 'EXTRA' ? 'Extra leave' : 'Leave', _leave(sk)!['kind'] == 'WFH' ? 'Approved' : (_leave(sk)!['leaveType']?['name'] ?? 'Leave')),
                ])),
        ]),
      ),
    );
  }
}
