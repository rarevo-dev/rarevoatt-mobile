import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme.dart';
import 'corrections.dart';
import 'home.dart';
import 'visits.dart';
import 'widgets.dart';

/// Colours of the three kinds of working time, the same in every chart of the app and the admin.
const earlyColor = Color(0xFF0E9F8E), shiftColor = C.primary, afterColor = Color(0xFF7A5AF8), visitColor = Color(0xFF1AA3C9);

num _v(Map d, String k) => (d[k] as num?) ?? 0;

/// One day as a card: came and left, hours against what was needed, the day as a line, and each kind of hours in a box.
class DayCard extends StatelessWidget {
  final Map d;
  final bool small; // in a list: without the boxes that are empty and the single trips
  final VoidCallback? onChanged; // a request was sent: load again
  const DayCard(this.d, {super.key, this.small = false, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final came = d['checkIn'] != null, open = d['state'] == 'OPEN', unsure = d['state'] == 'INCOMPLETE';
    final after = _v(d, 'afterShift'), before = _v(d, 'beforeShift'), worked = _v(d, 'worked'), need = _v(d, 'scheduled');
    final boxes = <(String, IconData, num, Color)>[
      ('Extra', Icons.add_alarm, _v(d, 'extra'), C.primary),
      ('Late', Icons.schedule, _v(d, 'late'), C.warning),
      ('LOP', Icons.money_off, _v(d, 'lop'), C.danger),
      ('Short', Icons.hourglass_bottom, _v(d, 'remaining'), C.danger),
      ('Break', Icons.coffee_outlined, _v(d, 'breakMinutes'), C.muted),
      ('Needed', Icons.flag_outlined, need, C.muted),
    ].where((b) => !small || (b.$3 > 0 && b.$1 != 'Needed' && b.$1 != 'Break')).toList();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: r6, border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(DateFormat(small ? 'EEE, d MMM' : 'EEEE, d MMMM').format(DateTime.parse(d['date'])), style: const TextStyle(fontWeight: FontWeight.w700))),
          d['status'] == 'OFF' ? const StatusBadge('', label: 'Weekly off') : StatusBadge(open ? 'WORKING' : d['status'], label: unsure ? 'Check-out not sure' : null),
        ]),
        if (d['holiday'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${d['holiday']}', style: const TextStyle(color: C.muted, fontSize: 13))),
        if (came) ...[
          const SizedBox(height: 10),
          Row(children: [
            _time(Icons.login, 'Came', fmtT(d['checkIn'])),
            const Icon(Icons.arrow_forward, size: 16, color: C.muted),
            const SizedBox(width: 12),
            _time(Icons.logout, 'Left', d['checkOut'] != null ? fmtT(d['checkOut']) : open ? 'Not yet' : 'Not sure'),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(hText(worked.round()), style: const TextStyle(fontSize: 20, height: 1.1, fontWeight: FontWeight.w800)),
              Text(need > 0 ? 'of ${hText(need.round())}' : 'worked', style: const TextStyle(color: C.muted, fontSize: 12)),
            ]),
          ]),
          const SizedBox(height: 10),
          _HoursBar(shift: worked - after, after: after, need: need), // before the shift is in the green part
          const SizedBox(height: 6),
          Wrap(spacing: 14, runSpacing: 4, children: [if (before > 0) _Legend('Before shift ${hText(before.round())}', earlyColor), _Legend('In shift ${hText((worked - after - before).round())}', shiftColor), _Legend('After shift ${hText(after.round())}', afterColor)]),
          if (!small) _line(),
        ],
        for (final v in ((d['visits'] as List?) ?? const []).cast<Map>()) if (!small || _v(v, 'over') > 0 || v['extraStatus'] == 'PENDING') _visit(context, v),
        if (boxes.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (var i = 0; i < boxes.length; i += 3) Padding(
            padding: EdgeInsets.only(top: i > 0 ? 8 : 0),
            child: Row(children: [for (var j = i; j < i + 3; j++) ...[if (j > i) const SizedBox(width: 8), Expanded(child: j < boxes.length ? _box(boxes[j]) : const SizedBox.shrink())]]),
          ),
        ],
        for (final c in ((d['corrections'] as List?) ?? const []).cast<Map>()) CorrectionLine(c),
        if (onChanged != null && _missing && canCorrect(DateTime.parse(d['date'])) && !((d['corrections'] as List?) ?? const []).any((c) => c['status'] == 'PENDING')) Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(onPressed: () async { if (await askCorrection(context, date: DateTime.parse(d['date']), day: d)) onChanged!(); }, icon: const Icon(Icons.edit_calendar_outlined, size: 18), label: const Text('Request correction')),
        ),
      ]),
    );
  }

  /// Something of this day is missing: late, short, loss of pay, absent, or the leaving time is not known.
  bool get _missing => _v(d, 'late') > 0 || _v(d, 'lop') > 0 || (_v(d, 'remaining') > 0 && d['state'] == 'DONE') || d['state'] == 'INCOMPLETE' || d['status'] == 'ABSENT';

  /// A client visit of the day. Ran over its approved end: the time after it is loss of pay until the admin accepts more.
  Widget _visit(BuildContext context, Map v) {
    final over = _v(v, 'over').round(), waiting = v['extraStatus'] == 'PENDING', until = v['until'] == null ? null : DateTime.parse(v['until']).toLocal();
    Widget line(String t, Color c) => Padding(padding: const EdgeInsets.only(top: 6), child: Text(t, style: TextStyle(fontSize: 13, color: c)));
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: (over > 0 ? C.danger : visitColor).withOpacity(.08), borderRadius: r6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.business_center_outlined, size: 16, color: visitColor),
          const SizedBox(width: 8),
          Expanded(child: Text('${v['client']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
          Text('${fmtT(v['fromAt'])} – ${fmtT(v['toAt'])}', style: const TextStyle(fontSize: 12, color: C.muted)),
        ]),
        if (over > 0) line('The visit ran over: ${hText(over)} after ${fmtT(v['toAt'])} is loss of pay.', C.danger),
        if (waiting) line('Extra time until ${fmtT(v['extraTo'])}: waiting for approval', const Color(0xFF9A6516)),
        if (v['extraStatus'] == 'REJECTED') line('Extra time until ${fmtT(v['extraTo'])}: rejected${v['extraNote'] != null ? '. Admin: ${v['extraNote']}' : ''}', C.danger),
        if (over > 0 && !waiting) Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: C.primary, minimumSize: const Size.fromHeight(40), shape: const RoundedRectangleBorder(borderRadius: r6)),
            onPressed: () async { if (await askExtraTime(context, v, until: until)) onChanged?.call(); },
            icon: const Icon(Icons.more_time, size: 18),
            label: const Text('Ask for extra time'),
          ),
        ),
      ]),
    );
  }

  Widget _time(IconData i, String l, String v) => Expanded(child: Row(children: [
        Icon(i, size: 18, color: C.primary),
        const SizedBox(width: 8),
        Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(color: C.muted, fontSize: 12)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
        ])),
      ]));

  Widget _box((String, IconData, num, Color) b) {
    final (l, icon, m, c) = b;
    final on = m > 0;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: (on ? c : C.muted).withOpacity(.08), borderRadius: r6),
      child: Row(children: [
        Icon(icon, size: 16, color: on ? c : C.muted),
        const SizedBox(width: 6),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(color: C.muted, fontSize: 11)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(hText(m.round()), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? C.text : C.muted))),
        ])),
      ]),
    );
  }

  /// The day from coming to leaving as one line, with the time out left empty, and every stay written below it.
  Widget _line() {
    final list = ((d['sessions'] as List?) ?? const []).cast<Map>(), now = DateTime.now();
    if (list.isEmpty) return const SizedBox.shrink();
    DateTime at(dynamic x) => x == null ? now : DateTime.parse(x);
    const look = {'NORMAL': ('In shift', shiftColor), 'ADDITIONAL': ('After shift', afterColor), 'VISIT': ('Client visit', visitColor)};
    final first = at(list.first['in']), last = list.map((s) => at(s['out'])).reduce((a, b) => a.isAfter(b) ? a : b), whole = max(1, last.difference(first).inMinutes);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(padding: EdgeInsets.only(top: 14, bottom: 6), child: Text('The day', style: TextStyle(color: C.muted, fontSize: 12))),
      LayoutBuilder(builder: (_, box) => SizedBox(height: 14, child: Stack(children: [
            Positioned.fill(child: Container(decoration: const BoxDecoration(color: C.border, borderRadius: BorderRadius.all(Radius.circular(4))))),
            for (final s in list) Positioned(
              left: at(s['in']).difference(first).inMinutes / whole * box.maxWidth, top: 0, bottom: 0,
              width: max(3, at(s['out']).difference(at(s['in'])).inMinutes / whole * box.maxWidth - 2),
              child: Container(decoration: BoxDecoration(color: look[s['type']]?.$2 ?? C.muted, borderRadius: const BorderRadius.all(Radius.circular(4)))),
            ),
          ]))),
      const SizedBox(height: 6),
      for (final s in list) Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: _Legend('${fmtT(s['in'])} – ${s['out'] == null ? 'now' : fmtT(s['out'])}', look[s['type']]?.$2 ?? C.muted)),
          Text('${look[s['type']]?.$1 ?? ''}  ', style: const TextStyle(color: C.muted, fontSize: 12)),
          Text(hText((s['minutes'] as num).round()), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      ),
    ]);
  }
}

/// Worked hours against the needed hours: in the shift, then after it. The light rest is what is missing.
class _HoursBar extends StatelessWidget {
  final num shift, after, need;
  const _HoursBar({required this.shift, required this.after, required this.need});
  @override
  Widget build(BuildContext context) {
    final rest = max<num>(0, need - shift - after);
    Widget part(num m, Color c) => Expanded(flex: m.round(), child: Container(height: 10, decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.all(Radius.circular(5)))));
    final parts = [if (shift > 0) part(shift, shiftColor), if (after > 0) part(after, afterColor), if (rest > 0) part(rest, C.border)];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Row(children: [for (final (i, p) in parts.indexed) ...[if (i > 0) const SizedBox(width: 2), p]]);
  }
}

class _Legend extends StatelessWidget {
  final String label;
  final Color color;
  const _Legend(this.label, this.color);
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.all(Radius.circular(2)))),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500))),
      ]);
}

/// Worked hours of each day (or month), in the shift and after it. Tap a bar to open it.
class HoursBars extends StatelessWidget {
  final List<({String label, num shift, num after, String key})> bars;
  final num need; // a full day, drawn as a dashed line (0: no line)
  final String? picked;
  final void Function(String key) onTap;
  const HoursBars({super.key, required this.bars, required this.onTap, this.need = 0, this.picked});

  @override
  Widget build(BuildContext context) {
    final top = bars.fold<num>(need, (a, b) => max(a, b.shift + b.after));
    if (bars.every((b) => b.shift + b.after <= 0)) return const SizedBox.shrink();
    const plot = 96.0;
    final many = bars.length > 12;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [const Expanded(child: Text('Hours worked', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600))), if (need > 0) Text('- - Full day ${hText(need.round())}', style: const TextStyle(fontSize: 11, color: C.muted))]),
      const SizedBox(height: 10),
      SizedBox(height: plot + 18, child: Stack(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final (i, b) in bars.indexed) Expanded(child: Semantics(
            label: '${b.label}: ${hText(b.shift.round())} in shift, ${hText(b.after.round())} after shift',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: b.shift + b.after > 0 ? () => onTap(b.key) : null,
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 20), child: Column(children: [
                  if (b.after > 0) Container(margin: EdgeInsets.fromLTRB(many ? 1 : 2, 0, many ? 1 : 2, b.shift > 0 ? 2 : 0), height: max(2, b.after / top * plot - 2), decoration: const BoxDecoration(color: afterColor, borderRadius: BorderRadius.vertical(top: Radius.circular(3)))),
                  if (b.shift > 0) Container(margin: EdgeInsets.symmetric(horizontal: many ? 1 : 2), height: b.shift / top * plot, decoration: BoxDecoration(color: shiftColor, borderRadius: b.after > 0 ? null : const BorderRadius.vertical(top: Radius.circular(3)))),
                ])),
                SizedBox(height: 18, child: !many || i == 0 || (i + 1) % 5 == 0 || picked == b.key
                    ? OverflowBox(maxWidth: 40, child: Text(b.label, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: picked == b.key ? C.text : C.muted, fontWeight: picked == b.key ? FontWeight.w800 : FontWeight.w400)))
                    : null),
              ]),
            ),
          )),
        ]),
        if (need > 0) Positioned(left: 0, right: 0, bottom: 18 + need / top * plot, child: const IgnorePointer(child: CustomPaint(size: Size.fromHeight(1.5), painter: _Dashes()))),
      ])),
      const SizedBox(height: 4),
      const Wrap(spacing: 14, children: [_Legend('In shift', shiftColor), _Legend('After shift', afterColor)]),
    ]);
  }
}

class _Dashes extends CustomPainter {
  const _Dashes();
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..color = C.muted..strokeWidth = 1.5;
    for (var x = 0.0; x < s.width; x += 10) { c.drawLine(Offset(x, 0), Offset(min(x + 6, s.width), 0), p); }
  }

  @override
  bool shouldRepaint(_) => false;
}
