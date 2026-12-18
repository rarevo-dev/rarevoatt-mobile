import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../theme.dart';
import 'widgets.dart';

/// Hours worked: day / week / month / year with totals, office time, average per day and a bar per day (month).
class HoursScreen extends StatefulWidget {
  const HoursScreen({super.key});
  @override
  State<HoursScreen> createState() => _HoursScreenState();
}

class _HoursScreenState extends State<HoursScreen> {
  String period = 'week';
  DateTime ref = DateTime.now();
  Map? d;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/me/attendance/hours', {'period': period, 'date': DateFormat('yyyy-MM-dd').format(ref)});
      if (mounted) setState(() => d = r);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  void move(int n) {
    setState(() {
      ref = switch (period) {
        'day' => ref.add(Duration(days: n)),
        'week' => ref.add(Duration(days: 7 * n)),
        'month' => DateTime(ref.year, ref.month + n, 1),
        _ => DateTime(ref.year + n, 1, 1),
      };
      d = null;
    });
    load();
  }

  String get title {
    final x = d;
    if (x == null) return '…';
    final f = DateTime.parse(x['from']), t = DateTime.parse(x['to']);
    return switch (period) {
      'day' => DateFormat('EEE, d MMM yyyy').format(f),
      'week' => '${DateFormat('d MMM').format(f)} – ${DateFormat('d MMM').format(t)}',
      'month' => DateFormat('MMMM yyyy').format(f),
      _ => '${f.year}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final x = d;
    final buckets = ((x?['buckets'] as List?) ?? const []).cast<Map>();
    final top = buckets.fold<num>(1, (a, b) => (b['work'] as num) > a ? b['work'] as num : a);
    return Scaffold(
      appBar: AppBar(title: const Text('Hours worked')),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'day', label: Text('Day')), ButtonSegment(value: 'week', label: Text('Week')), ButtonSegment(value: 'month', label: Text('Month')), ButtonSegment(value: 'year', label: Text('Year'))],
            selected: {period},
            showSelectedIcon: false,
            onSelectionChanged: (s) { setState(() { period = s.first; ref = DateTime.now(); d = null; }); load(); },
          ),
          const SizedBox(height: 8),
          Row(children: [
            IconButton(onPressed: () => move(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(child: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
            IconButton(onPressed: () => move(1), icon: const Icon(Icons.chevron_right)),
          ]),
          if (x != null) ...[
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.1,
              children: [
                _tile('Total worked', minH(x['totalWork']), C.primary),
                _tile('Total office time', minH(x['totalOffice']), C.dark),
                _tile('Average per day', minH(x['avgWork']), C.leave),
                _tile('Days worked', '${x['days']}', C.wfh),
                _tile('Late days', '${x['lateDays']}', (x['lateDays'] as num) > 0 ? C.warning : C.muted),
                _tile('Total late', minH(x['lateMinutes']), C.muted),
                _tile('Late made up', minH(x['lateMadeUp']), C.primary),
                _tile('Late remaining', minH(x['lateRemaining']), ((x['lateRemaining'] as num?) ?? 0) > 0 ? C.warning : C.muted),
                _tile('Over full day', minH(x['overtime']), C.holiday),
              ],
            ),
            if (period != 'day' && buckets.isNotEmpty) ...[
              const SectionTitle('By day'),
              Box(child: SizedBox(
                height: 150,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final b in buckets) Expanded(child: Tooltip(
                    message: '${b['label']}: ${minH(b['work'])}',
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (period != 'month' && (b['work'] as num) > 0) Text('${((b['work'] as num) / 60).toStringAsFixed(1)}h', style: const TextStyle(fontSize: 9, color: C.muted)),
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        height: 110 * ((b['work'] as num) / top).toDouble(),
                        decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(3)),
                      ),
                      const SizedBox(height: 4),
                      Text('${b['label']}', style: TextStyle(fontSize: period == 'month' ? 8 : 10, color: C.muted)),
                    ]),
                  )),
                ]),
              )),
              const SectionTitle('Details'),
              Box(padding: EdgeInsets.zero, child: Column(children: [
                for (final b in buckets.where((b) => (b['office'] as num) > 0)) ListTile(
                  dense: true,
                  title: Text(period == 'year' ? '${b['label']} (${b['days']} days)' : DateFormat('EEE, d MMM').format(DateTime.parse(b['key'])), style: const TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: Text('In office ${minH(b['office'])}'),
                  trailing: Text(minH(b['work']), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ])),
            ],
          ] else const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        ]),
      ),
    );
  }

  Widget _tile(String l, String v, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: c.withOpacity(.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withOpacity(.18))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(l, style: const TextStyle(color: C.muted, fontSize: 11)),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: c))),
        ]),
      );
}
