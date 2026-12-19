import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../theme.dart';
import 'day_card.dart';
import 'widgets.dart';

/// Late, loss-of-pay and extra hours by week, month or year, as a calendar. Tap a day (or a month of the year) for its details.
class PeriodCard extends StatefulWidget {
  const PeriodCard({super.key});
  @override
  State<PeriodCard> createState() => PeriodCardState();
}

class PeriodCardState extends State<PeriodCard> {
  String period = 'month';
  DateTime ref = DateUtils.dateOnly(DateTime.now());
  Map? data;
  String? picked; // the day that is open
  bool failed = false, open = false;
  static final _key = DateFormat('yyyy-MM-dd');

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final p = period, r = ref;
    bool same() => mounted && p == period && r == ref;
    try {
      final d = await Api.get('/me/attendance/period', {'period': p, 'date': _key.format(r)});
      if (same()) setState(() { data = d as Map?; failed = d == null; });
    } catch (_) {
      if (same()) setState(() => failed = data == null);
    }
  }

  void show(String p, DateTime r) {
    setState(() { period = p; ref = r; data = null; picked = null; failed = false; });
    load();
  }

  void move(int n) => show(period, switch (period) {
        'week' => DateTime(ref.year, ref.month, ref.day + 7 * n),
        'month' => DateTime(ref.year, ref.month + n),
        _ => DateTime(ref.year + n),
      });

  DateTime get _monday => DateTime(ref.year, ref.month, ref.day - (ref.weekday - 1));
  DateTime get _next => switch (period) { 'week' => DateTime(_monday.year, _monday.month, _monday.day + 7), 'month' => DateTime(ref.year, ref.month + 1), _ => DateTime(ref.year + 1) };
  String get title {
    final f = DateFormat('d MMM'), m = _monday;
    return switch (period) { 'week' => '${f.format(m)} – ${f.format(DateTime(m.year, m.month, m.day + 6))}', 'month' => DateFormat('MMMM yyyy').format(ref), _ => '${ref.year}' };
  }

  static num _v(Map d, String k) => (d[k] as num?) ?? 0;

  @override
  Widget build(BuildContext context) {
    final t = data?['totals'] as Map?, days = ((data?['days'] as List?) ?? const []).cast<Map>();
    final worked = days.where((d) => d['state'] == 'INCOMPLETE' || d['state'] == 'DONE' && (d['checkIn'] != null || _v(d, 'lop') > 0)).toList().reversed;
    final day = days.where((d) => d['date'] == picked).firstOrNull;
    return Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final (k, l) in const [('week', 'Week'), ('month', 'Month'), ('year', 'Year')])
          Expanded(child: Padding(
            padding: EdgeInsets.only(left: k == 'week' ? 0 : 6),
            child: InkWell(
              borderRadius: r6,
              onTap: () => show(k, DateUtils.dateOnly(DateTime.now())),
              child: Container(
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: period == k ? C.primary : null, borderRadius: r6, border: Border.all(color: period == k ? C.primary : C.border)),
                child: Text(l, style: TextStyle(fontWeight: FontWeight.w600, color: period == k ? Colors.white : C.text)),
              ),
            ),
          )),
      ]),
      Row(children: [
        IconButton(tooltip: 'Previous $period', visualDensity: VisualDensity.compact, onPressed: () => move(-1), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600))),
        IconButton(tooltip: 'Next $period', visualDensity: VisualDensity.compact, onPressed: _next.isAfter(DateTime.now()) ? null : () => move(1), icon: const Icon(Icons.chevron_right)),
      ]),
      if (t == null)
        Padding(padding: const EdgeInsets.all(20), child: Center(child: failed ? TextButton(onPressed: load, child: const Text('Could not load. Try again')) : const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
      else ...[
        Row(children: [
          _big('Late', _v(t, 'late'), C.warning),
          const SizedBox(width: 8),
          _big('LOP', _v(t, 'lop'), C.danger),
          const SizedBox(width: 8),
          _big('Extra', _v(t, 'extra'), C.primary),
        ]),
        const SizedBox(height: 12),
        if (period == 'year') ...[
          HoursBars(
            bars: [for (final m in ((data!['months'] as List?) ?? const []).cast<Map>()) (label: DateFormat('MMM').format(DateTime.parse('${m['month']}-01')), shift: _v(m['totals'] as Map, 'inShift'), after: _v(m['totals'] as Map, 'afterShift'), key: '${m['month']}-01')],
            onTap: (k) => show('month', DateTime.parse(k)),
          ),
          _year(),
        ] else ...[
          _grid(days),
          const SizedBox(height: 6),
          const Wrap(spacing: 12, children: [_Key('Late', C.warning), _Key('LOP', C.danger), _Key('Extra', C.primary), Text('Tap a day to see it', style: TextStyle(color: C.muted, fontSize: 11))]),
          if (day != null) DayCard(day, onChanged: load),
          const SizedBox(height: 16),
          HoursBars(
            bars: [for (final d in days) (label: period == 'week' ? DateFormat('E').format(DateTime.parse(d['date'])) : '${DateTime.parse(d['date']).day}', shift: _v(d, 'inShift'), after: _v(d, 'afterShift'), key: d['date'] as String)],
            need: days.fold<num>(0, (a, d) => max(a, _v(d, 'scheduled'))),
            picked: picked,
            onTap: (k) => setState(() => picked = k),
          ),
        ],
        const Divider(height: 22),
        MonthTotals(t, joined: data!['joined'] as String?),
        if (period != 'year' && worked.isNotEmpty) TextButton(onPressed: () => setState(() => open = !open), child: Text(open ? 'Hide days' : 'See every day')),
        if (period != 'year' && open) ...[
          for (final d in worked) DayCard(d, small: true, onChanged: load),
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Each day counts on its own: extra time covers missing time of the same day only.', style: TextStyle(color: C.muted, fontSize: 12))),
        ],
      ],
    ]));
  }

  Widget _big(String l, num m, Color c) => Expanded(child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: (m > 0 ? c : C.muted).withOpacity(.08), borderRadius: r6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(color: C.muted, fontSize: 12)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(hText(m.round()), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: m > 0 ? c : C.muted))),
        ]),
      ));

  /// Monday to Sunday; a column of days for every weekday.
  Widget _grid(List<Map> days) {
    if (days.isEmpty) return const SizedBox.shrink();
    final lead = DateTime.parse(days.first['date']).weekday - 1, cells = <Map?>[...List.filled(lead, null), ...days];
    while (cells.length % 7 != 0) { cells.add(null); }
    return Column(children: [
      Row(children: [for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Expanded(child: Center(child: Text(w, style: const TextStyle(color: C.muted, fontSize: 12))))]),
      const SizedBox(height: 4),
      for (var i = 0; i < cells.length; i += 7) Row(children: [for (final d in cells.sublist(i, i + 7)) Expanded(child: d == null ? const SizedBox(height: 52) : _cell(d))]),
    ]);
  }

  Widget _cell(Map d) {
    final marks = [for (final (k, c) in const [('late', C.warning), ('lop', C.danger), ('extra', C.primary)]) if (_v(d, k) > 0) (_v(d, k).round(), c)];
    final status = d['status'] ?? '', rest = status == 'OFF' || status == 'HOLIDAY', none = d['state'] == 'NONE';
    final color = d['state'] == 'INCOMPLETE' ? C.warning : status == 'ABSENT' ? C.danger : status == 'LEAVE' ? C.leave : status == 'HOLIDAY' ? C.holiday : d['checkIn'] != null || status == 'WFH' ? C.primary : C.muted;
    return InkWell(
      borderRadius: r6,
      onTap: none ? null : () => setState(() => picked = picked == d['date'] ? null : d['date']),
      child: Container(
        height: 48,
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
        decoration: BoxDecoration(color: none || status == 'OFF' ? null : color.withOpacity(.10), borderRadius: r6, border: Border.all(color: picked == d['date'] ? C.text : Colors.transparent)),
        child: Column(children: [
          Text('${DateTime.parse(d['date']).day}', style: TextStyle(fontSize: 13, height: 1.1, fontWeight: FontWeight.w700, color: none || rest ? C.muted : C.text)),
          // The day's late, LOP and extra time, each in its colour.
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: Column(children: [for (final (m, c) in marks) Text(hText(m), style: TextStyle(fontSize: 10, height: 1.15, fontWeight: FontWeight.w700, color: c))]))),
        ]),
      ),
    );
  }

  Widget _year() => Column(children: [
        for (final m in ((data!['months'] as List?) ?? const []).cast<Map>())
          if (DateTime.parse('${m['month']}-01') case final first when !first.isAfter(DateTime.now()))
            InkWell(
              onTap: () => show('month', first),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(children: [
                  SizedBox(width: 44, child: Text(DateFormat('MMM').format(first), style: const TextStyle(fontWeight: FontWeight.w700))),
                  Expanded(child: _notes(m['totals'] as Map, 'No late or LOP')),
                  Text(hText(_v(m['totals'] as Map, 'worked').round()), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const Icon(Icons.chevron_right, size: 18, color: C.muted),
                ]),
              ),
            ),
      ]);

  Widget _notes(Map d, String none) {
    final notes = <(String, Color)>[
      if (_v(d, 'late') > 0) ('Late ${hSigned(_v(d, 'late'))}', C.warning),
      if (_v(d, 'remaining') > 0) ('Short ${hSigned(_v(d, 'remaining'))}', C.danger),
      if (_v(d, 'extra') > 0) ('Extra ${hSigned(_v(d, 'extra'))}', C.primary),
      if (_v(d, 'extraPending') > 0) ('Extra ${hSigned(_v(d, 'extraPending'))} waiting', C.warning),
      if (_v(d, 'lop') > 0) ('LOP ${hSigned(_v(d, 'lop'))}', C.danger),
    ];
    return Wrap(spacing: 8, children: [
      if (notes.isEmpty) Text(none, style: const TextStyle(fontSize: 12, color: C.muted)),
      for (final (t, c) in notes) Text(t, style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600)),
    ]);
  }
}

class _Key extends StatelessWidget {
  final String label;
  final Color color;
  const _Key(this.label, this.color);
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: C.muted, fontSize: 11)),
      ]);
}

/// The same from the Profile tab.
class PeriodScreen extends StatelessWidget {
  const PeriodScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My hours')),
        body: ListView(padding: const EdgeInsets.all(16), children: const [PeriodCard()]),
      );
}
