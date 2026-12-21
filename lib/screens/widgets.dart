import 'dart:async';
import 'package:intl/intl.dart';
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
        child: Row(children: [Expanded(child: Text(k, style: const TextStyle(color: C.muted, fontSize: 13))), const SizedBox(width: 8), Flexible(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)))]),
      );
}

/// "1h 5m", "-1h 5m", "0h" for nothing.
String hSigned(num m, {bool plus = false}) {
  final a = m.abs().round();
  return a == 0 ? '0h' : '${m < 0 ? '-' : plus ? '+' : ''}${a ~/ 60}h ${a % 60}m';
}

/// The employee's month in numbers, the same as in the admin's monthly report.
class MonthTotals extends StatelessWidget {
  final Map totals;
  final String? joined; // joined in this month: counted from that day
  const MonthTotals(this.totals, {super.key, this.joined});
  @override
  Widget build(BuildContext context) {
    num v(String k) => (totals[k] as num?) ?? 0;
    Color sign(num n) => n < 0 ? C.danger : n > 0 ? C.primary : C.text;
    Widget row(String l, String value, [Color c = C.text]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Expanded(child: Text(l, style: const TextStyle(color: C.muted, fontSize: 13))), const SizedBox(width: 8), Text(value, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c))]),
        );
    Widget group(String title, IconData icon, Color c, List<Widget> rows, {bool strong = false}) => Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          decoration: BoxDecoration(color: c.withOpacity(strong ? .07 : .04), borderRadius: r6, border: Border.all(color: c.withOpacity(strong ? .35 : .15))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Icon(icon, size: 16, color: c), const SizedBox(width: 6), Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c)))]),
            const SizedBox(height: 4),
            ...rows,
          ]),
        );
    final lopDays = v('lopDays');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (joined != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('You joined on ${DateFormat('d MMMM').format(DateTime.parse(joined!))}. This month counts from that day.', style: const TextStyle(color: Color(0xFF2F7FC1), fontSize: 12))),
      Text('${v('present')} present · ${v('absent')} absent · ${v('lateDays')} late · ${v('halfDays')} half day${v('halfDays') == 1 ? '' : 's'}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      group('Working hours', Icons.schedule, C.primary, [
        row('Total hours', hSigned(v('scheduled'))),
        row('Worked hours', hSigned(v('worked'))),
        if (v('beforeShift') > 0) row('   Before the shift', hSigned(v('beforeShift'))),
        row('   In the shift', hSigned(v('inShift'))),
        row('   After the shift', hSigned(v('afterShift'))),
        if (v('present') > 0) row('Average per day', hSigned(v('worked') / v('present'))),
        row('Extra hours', hSigned(v('extra')), v('extra') > 0 ? C.primary : C.text),
        if (v('extraPending') > 0) row('Extra waiting for approval', hSigned(v('extraPending')), C.warning),
      ]),
      group('Late and missing time', Icons.alarm, C.warning, [
        row('Late hours', hSigned(v('late')), v('late') > 0 ? C.warning : C.text),
        row('Remaining hours', hSigned(v('remaining')), v('remaining') > 0 ? C.danger : C.text),
        row('Final hours', hSigned(v('balance'), plus: true), sign(v('balance'))),
      ]),
      group('Loss of pay', Icons.money_off, C.danger, strong: true, [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            const Expanded(child: Text('LOP hours', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            Text(hSigned(v('lop')), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: v('lop') > 0 ? C.danger : C.text)),
          ]),
        ),
        if (lopDays > 0) row('LOP days (leave or absent)', '${lopDays == lopDays.roundToDouble() ? lopDays.round() : lopDays}', C.danger),
        const Text('Counted for this period only. The next month starts again.', style: TextStyle(color: C.muted, fontSize: 11)),
      ]),
      if (v('incomplete') > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${v('incomplete')} day${v('incomplete') == 1 ? '' : 's'} without a sure check-out not counted yet. Ask your admin to correct ${v('incomplete') == 1 ? 'it' : 'them'}.', style: const TextStyle(color: C.warning, fontSize: 12))),
    ]);
  }
}

/// The day in parts, e.g. 10:00 - 13:00 worked, 13:00 - 14:00 client visit, 14:00 - 18:00 LOP.
class DayParts extends StatelessWidget {
  final List parts;
  const DayParts(this.parts, {super.key});
  @override
  Widget build(BuildContext context) {
    final t = DateFormat('hh:mm a');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final p in parts.cast<Map>())
          Builder(builder: (_) {
            final (label, color) = switch (p['kind']) {
              'WORK' => ('Worked', C.primary),
              'LATE' => ('Late', const Color(0xFFC2410C)),
              'BREAK' => ('Break', const Color(0xFF8D6E63)),
              'MARKED' => ('Approved time', const Color(0xFF2F7FC1)),
              'VISIT' => ('Client visit', const Color(0xFF1AA3C9)),
              'EXTRA' => ('Extra time', const Color(0xFF7A5AF8)),
              'LEAVE' => ('Half-day leave', C.leave),
              'LOP' => ('LOP (not worked)', C.danger),
              _ => ('Out of the office', C.warning),
            };
            return Container(
              margin: const EdgeInsets.only(bottom: 3),
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              decoration: BoxDecoration(color: color.withOpacity(.07), border: Border(left: BorderSide(color: color, width: 3))),
              child: Row(children: [
                Expanded(child: Text('${t.format(DateTime.parse(p['from']).toLocal())} – ${t.format(DateTime.parse(p['to']).toLocal())}\n$label', style: TextStyle(fontSize: 12, color: color, height: 1.3))),
                Text(hText((p['minutes'] as num).round()), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
              ]),
            );
          }),
      ]),
    );
  }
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

/// Minutes as hours for the circle: 480 -> "8", 390 -> "6:30".
String hShort(int m) => m % 60 == 0 ? '${m ~/ 60}' : '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';

/// "1h", "45m", "1h 30m".
String hText(int m) => m < 60 ? '${m}m' : '${m ~/ 60}h${m % 60 > 0 ? ' ${m % 60}m' : ''}';

/// Today's hours as a circle: worked / needed (6:30/8), and what is beyond the full day as extra (8/8 +1h).
/// Next to it: hours needed, left or extra, and the late time with what is still missing for a full Present.
class WorkRing extends StatelessWidget {
  final int worked, target, late;
  final bool coverLate; // late time can be made up by staying on
  final int? afterShift; // worked after the shift end (null: not known)
  const WorkRing({super.key, required this.worked, required this.target, this.late = 0, this.coverLate = true, this.afterShift});

  /// From /me/attendance/today. Null when the server sent neither today's numbers nor the rules.
  static Widget? of(Map? today) {
    final day = today?['day'] as Map?, rules = today?['rules'] as Map?;
    final target = ((day?['targetMinutes'] ?? rules?['minWorkMinutes']) as num?)?.round() ?? 0;
    if (target <= 0) return null;
    return WorkRing(
      worked: (day?['workMinutes'] as num?)?.round() ?? 0,
      target: target,
      late: (today?['record']?['lateMinutes'] as num?)?.round() ?? 0,
      coverLate: rules?['lateCoverEvening'] != false,
      afterShift: (day?['afterShift'] as num?)?.round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final full = worked >= target, extra = full ? worked - target : 0, left = full ? 0 : target - worked;
    Widget line(String l, String v, [Color c = C.text]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(child: Text(l, style: const TextStyle(color: C.muted, fontSize: 13))), Text(v, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: c))]),
        );
    return Row(children: [
      SizedBox(
        width: 112, height: 112,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(child: CircularProgressIndicator(value: (worked / target).clamp(0, 1).toDouble(), strokeWidth: 9, strokeCap: StrokeCap.round, backgroundColor: C.border, color: C.primary)),
          // Extra time: a second, inner circle.
          if (extra > 0) SizedBox(width: 88, height: 88, child: CircularProgressIndicator(value: (extra / target).clamp(0, 1).toDouble(), strokeWidth: 5, strokeCap: StrokeCap.round, color: C.warning)),
          SizedBox(width: 72, child: Column(mainAxisSize: MainAxisSize.min, children: [
            FittedBox(child: Text('${hShort(full ? target : worked)}/${hShort(target)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
            if (extra > 0) FittedBox(child: Text('+${hText(extra)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.warning)))
            else const Text('hours', style: TextStyle(fontSize: 11, color: C.muted)),
          ])),
        ]),
      ),
      const SizedBox(width: 16),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        line('Worked', hText(worked)),
        if (afterShift != null) ...[line('  In shift', hText(worked - afterShift!)), line('  After shift', hText(afterShift!))],
        line('Needed', hText(target)),
        if (extra > 0) line('Extra', '+${hText(extra)}', C.warning) else line('Left', left == 0 ? 'Done' : hText(left), left == 0 ? C.primary : C.text),
        if (late > 0) line('Late', hText(late), full && coverLate ? C.muted : C.warning),
        if (late > 0 && coverLate) Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(full ? 'Late time made up: full Present' : 'Work ${hText(left)} more before 12 am for full Present', style: TextStyle(fontSize: 12, color: full ? C.primary : C.warning)),
        ),
      ])),
    ]);
  }
}

/// Today's numbers from the server (`day` in /me/attendance/today): break used / allowed, exits.
class DayStrip extends StatelessWidget {
  final Map day;
  const DayStrip(this.day, {super.key});
  @override
  Widget build(BuildContext context) {
    final brk = (day['breakMinutes'] as num?) ?? 0, allowed = (day['breakAllowed'] as num?) ?? 0, extra = (day['extraBreakMinutes'] as num?) ?? 0;
    final exits = (day['exitCount'] as num?) ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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

/// "Changed by your admin. It was 17 Dec, 2:00 pm – 4:00 pm" under a request that was changed after it was sent.
class ChangedLine extends StatelessWidget {
  final Map r;
  const ChangedLine(this.r, {super.key});
  @override
  Widget build(BuildContext context) => r['changedAt'] == null
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.only(top: 2), child: Text('${r['changedBy'] == 'admin' ? 'Changed by your admin' : 'Changed by you'}. It was ${r['changedFrom']}', style: TextStyle(fontSize: 12, color: r['changedBy'] == 'admin' ? C.leave : C.muted)));
}

/// Asks before something is cancelled. True = go on.
Future<bool> confirmCancel(BuildContext context, String title, String text, String yes) async =>
    await showDialog<bool>(context: context, builder: (c) => AlertDialog(shape: const RoundedRectangleBorder(borderRadius: r6), title: Text(title), content: Text(text),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes))])) ?? false;

/// Where the employee is right now, from the server: in the office, at a client, out, on a break, extra time or checked
/// out. Reloads every minute while it is on screen, because a visit starts and ends without a tap.
class NowCard extends StatefulWidget {
  final Map now;
  final Map? day;
  final VoidCallback? onRefresh, onVisit;
  const NowCard(this.now, {super.key, this.day, this.onRefresh, this.onVisit});
  @override
  State<NowCard> createState() => _NowCardState();
}

class _NowCardState extends State<NowCard> {
  late final Timer _t = Timer.periodic(const Duration(minutes: 1), (_) { if (mounted) setState(() {}); widget.onRefresh?.call(); });

  @override
  void initState() {
    super.initState();
    _t.isActive; // starts it
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.now, f = DateFormat('hh:mm a');
    String at(String k) => f.format(DateTime.parse(n[k]).toLocal());
    final (icon, title, color, note) = switch (n['state']) {
      'VISIT' => (Icons.business_center, 'At client: ${n['client']}', const Color(0xFF1AA3C9), 'Approved until ${at('until')}. This time counts as work. No check-out needed: coming back to the office is detected.'),
      'VISIT_WAITING' => (Icons.hourglass_top, 'At client: ${n['client']}', const Color(0xFFB45309), 'Asked until ${at('until')}. It counts as work once your admin approves it.'),
      'OUT' => (Icons.directions_walk, 'Out of the office', C.warning, n['after'] != null ? 'Your visit to ${n['after']} is over. Still there? Add extra time in Client visits. Coming back to the office checks you in again.' : 'This time does not count as work. Are you at a client? Ask for a client visit. Coming back checks you in again.'),
      'BREAK' => (Icons.coffee, 'On a break', const Color(0xFF8D6E63), 'Tap End break when you are back at work.'),
      'EXTRA' => (Icons.more_time, 'Extra time in the office', const Color(0xFF7A5AF8), 'Counting until you leave the office.'),
      'CHECKED_OUT' => (Icons.logout, 'Checked out', C.muted, ''),
      _ => (Icons.apartment, 'In the office', C.primary, n['visitNow'] != null ? 'Your visit to ${n['visitNow']} is approved for now. It starts by itself when you leave the office.' : ''),
    };
    final mins = DateTime.now().difference(DateTime.parse(n['since'])).inMinutes, d = widget.day;
    final visit = (d?['visitMinutes'] as num?)?.round() ?? 0, work = (d?['workMinutes'] as num?)?.round() ?? 0, off = n['state'] == 'CHECKED_OUT';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: color.withOpacity(.07), borderRadius: r6, border: Border.all(color: color.withOpacity(.35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 40, height: 40, decoration: BoxDecoration(color: color, borderRadius: r6), child: Icon(icon, color: Colors.white, size: 22)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: color)),
            Text('${off ? 'at' : 'since'} ${at('since')}', style: const TextStyle(color: C.muted, fontSize: 13)),
          ])),
          if (!off && mins > 0) Text(hText(mins), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: color)),
        ]),
        if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(note, style: const TextStyle(fontSize: 13))),
        if (visit > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Today: office ${hText((work - visit).clamp(0, 1440))}  ·  client visit ${hText(visit)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
        if (widget.onVisit != null && n['state'] == 'OUT') Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: widget.onVisit, icon: const Icon(Icons.business_center_outlined, size: 18), label: Text(n['after'] != null ? 'Add extra time' : 'Ask for a client visit'))),
      ]),
    );
  }
}
