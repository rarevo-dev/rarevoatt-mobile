import 'package:flutter/material.dart';
import '../theme.dart';

class Box extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const Box({super.key, required this.child, this.padding = const EdgeInsets.all(14)});
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: padding, child: child));
}

class StatusBadge extends StatelessWidget {
  final String? status;
  final String? label;
  const StatusBadge(this.status, {super.key, this.label});
  @override
  Widget build(BuildContext context) {
    // Late shows as Present with an orange dot.
    final late = status == 'LATE' && label == null;
    final c = statusColor(late ? 'PRESENT' : status);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withOpacity(.1), borderRadius: BorderRadius.circular(4)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(late ? 'Present' : label ?? statusLabel(status), style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
        if (late) Container(margin: const EdgeInsets.only(left: 5), width: 7, height: 7, decoration: const BoxDecoration(color: C.warning, shape: BoxShape.circle)),
      ]),
    );
  }
}

class KV extends StatelessWidget {
  final String k, v;
  const KV(this.k, this.v, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [Expanded(child: Text(k, style: const TextStyle(color: C.muted, fontSize: 13))), Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))]),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
        child: Row(children: [Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15))), if (trailing != null) trailing!]),
      );
}

void toast(BuildContext context, String msg, {bool error = false}) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      backgroundColor: error ? C.danger : C.text,
      shape: const RoundedRectangleBorder(borderRadius: r6),
    ));

String fmtMin(num? m) => (m == null || m == 0) ? '–' : '${m ~/ 60}h ${(m % 60).round()}m';

/// Today's numbers from the server (`day` in /me/attendance/today): worked vs target, break used / allowed, exits.
class DayStrip extends StatelessWidget {
  final Map day;
  const DayStrip(this.day, {super.key});
  @override
  Widget build(BuildContext context) {
    final worked = (day['workMinutes'] as num?) ?? 0, target = (day['targetMinutes'] as num?) ?? 480;
    final brk = (day['breakMinutes'] as num?) ?? 0, allowed = (day['breakAllowed'] as num?) ?? 0, extra = (day['extraBreakMinutes'] as num?) ?? 0;
    final exits = (day['exitCount'] as num?) ?? 0;
    final pct = target > 0 ? (worked / target).clamp(0, 1).toDouble() : 0.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(borderRadius: r6, child: LinearProgressIndicator(value: pct, minHeight: 6, backgroundColor: C.border, color: pct >= 1 ? C.dark : C.primary)),
      const SizedBox(height: 6),
      Text('${(pct * 100).round()}% of ${fmtMin(target)}', style: const TextStyle(color: C.muted, fontSize: 12)),
      const SizedBox(height: 8),
      Wrap(spacing: 14, runSpacing: 6, children: [
        _chip(Icons.coffee_outlined, 'Break ${brk.round()} / ${allowed.round()} min', extra > 0 ? C.danger : C.text),
        _chip(Icons.hourglass_bottom, extra > 0 ? '${extra.round()} min over' : '${((day['breakLeft'] as num?) ?? 0).round()} min left', extra > 0 ? C.danger : C.primary),
        _chip(Icons.directions_walk, day['exitIsCheckout'] == true
            ? 'Out of office ${exits.round()}×${exits > 0 ? ' · ${((day['outMinutes'] as num?) ?? 0).round()} min not counted' : ''}'
            : 'Went out ${exits.round()}×${exits > 0 ? ' · ${(day['exitMinutes'] as num? ?? 0).round()} min' : ''}', day['outNow'] == true ? C.warning : C.text),
      ]),
      if (extra > 0 && day['breakPaid'] == true) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Break over the allowed time is cut from your working hours.', style: TextStyle(color: C.danger, fontSize: 12))),
      if (day['breakPaid'] == false) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Break time is not counted as working time.', style: TextStyle(color: C.muted, fontSize: 12))),
    ]);
  }

  Widget _chip(IconData i, String t, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 15, color: c), const SizedBox(width: 4), Text(t, style: TextStyle(fontSize: 13, color: c, fontWeight: FontWeight.w500))]);
}

/// "445 min (7h 25m)"; under an hour just "45 min".
String minH(dynamic v) {
  final m = (v as num?)?.round() ?? 0;
  if (m <= 0) return '–';
  if (m < 60) return '$m min';
  return '$m min (${m ~/ 60}h${m % 60 > 0 ? ' ${m % 60}m' : ''})';
}
