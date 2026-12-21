import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../services/day_state.dart';
import '../theme.dart';
import 'home.dart';
import 'widgets.dart';

/// Days of the running month can be corrected until its last day.
bool canCorrect(DateTime day) {
  final n = DateTime.now();
  return day.year == n.year && day.month == n.month && day.day <= n.day;
}

/// Ask the admin to count time that was not recorded (came late, short day, phone off), or change a waiting request
/// ([old]). [day]: the day's card, to offer the missing time. True when it was sent.
Future<bool> askCorrection(BuildContext context, {DateTime? date, Map? day, Map? old}) async {
  final shift = (await DayState.cached('/me/attendance/today'))?['shift'] as Map?;
  if (!context.mounted) return false;
  TimeOfDay? clock(String? t) => t == null ? null : TimeOfDay(hour: int.parse(t.substring(0, 2)), minute: int.parse(t.substring(3, 5)));
  TimeOfDay? of(dynamic iso) => iso == null ? null : TimeOfDay.fromDateTime(DateTime.parse(iso).toLocal());
  int m(TimeOfDay t) => t.hour * 60 + t.minute;
  var d = old != null ? DateTime.parse((old['date'] as String).substring(0, 10)) : date ?? DateTime.now();
  TimeOfDay? from = of(old?['fromAt']), to = of(old?['toAt']);
  if (old == null && day != null) {
    final start = clock(shift?['startTime']), end = clock(shift?['endTime']), came = of(day['checkIn']), left = of(day['checkOut']);
    if (came == null) {
      from = start; to = end; // not recorded at all
    } else if (start != null && m(came) > m(start)) {
      from = start; to = came; // came late
    } else if (end != null && left != null && m(left) < m(end)) {
      from = left; to = end; // left early
    }
  }
  final reason = TextEditingController(text: old?['reason']);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final mins = from == null || to == null ? 0 : m(to!) - m(from!), now = DateTime.now();
      final future = to != null && DateTime(d.year, d.month, d.day, to!.hour, to!.minute).isAfter(now);
      Future<void> pick(bool start) async {
        final t = await showTimePicker(context: ctx, initialTime: (start ? from : to) ?? const TimeOfDay(hour: 10, minute: 0));
        if (t != null) set(() => start ? from = t : to = t);
      }
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(old == null ? 'Request time correction' : 'Change time correction', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text('Choose the time you worked that was not counted. Once your admin approves, your hours, late time and loss of pay of that day are counted again.', style: TextStyle(color: C.muted, fontSize: 13)),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            icon: const Icon(Icons.event, size: 18),
            onPressed: () async {
              final x = await showDatePicker(context: ctx, initialDate: d, firstDate: DateTime(now.year, now.month), lastDate: now, helpText: 'A day of this month');
              if (x != null) set(() => d = x);
            },
            label: Text(DateFormat('EEE, d MMM yyyy').format(d)),
          ),
          const SizedBox(height: 10),
          // The hours of the shift: tap the ones that were not counted, or the whole day.
          if (clock(shift?['startTime']) case final s? when clock(shift?['endTime']) != null) ...[
            Row(children: [
              const Expanded(child: Text('Tap the hours to count', style: TextStyle(color: C.muted, fontSize: 12))),
              TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => set(() { from = s; to = clock(shift!['endTime']); }), child: const Text('Full day')),
            ]),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var h = s.hour; h < (clock(shift!['endTime'])!.hour + (clock(shift['endTime'])!.minute > 0 ? 1 : 0)); h++)
                Builder(builder: (_) {
                  final a = TimeOfDay(hour: h, minute: h == s.hour ? s.minute : 0), z = TimeOfDay(hour: h + 1 > 23 ? 23 : h + 1, minute: h + 1 > 23 ? 59 : 0), end = clock(shift['endTime'])!;
                  final b = m(z) > m(end) ? end : z, on = from != null && to != null && m(a) >= m(from!) && m(b) <= m(to!);
                  return FilterChip(
                    label: Text('${a.format(ctx)} – ${b.format(ctx)}', style: const TextStyle(fontSize: 12)),
                    selected: on,
                    showCheckmark: false,
                    selectedColor: C.light,
                    onSelected: (_) => set(() {
                      // Hours next to each other make one time; a tap outside extends it to there.
                      if (from == null || to == null) { from = a; to = b; }
                      else if (on && m(a) == m(from!)) { from = m(b) < m(to!) ? b : null; if (from == null) to = null; }
                      else if (on && m(b) == m(to!)) { to = a; }
                      else { if (m(a) < m(from!)) from = a; if (m(b) > m(to!)) to = b; }
                    }),
                  );
                }),
            ]),
            const SizedBox(height: 10),
          ],
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => pick(true), child: Text(from == null ? 'From' : 'From ${from!.format(ctx)}'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => pick(false), child: Text(to == null ? 'To' : 'To ${to!.format(ctx)}'))),
          ]),
          if (from != null && to != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(mins <= 0 ? 'The end must be after the start' : future ? 'Choose a time that is already over' : 'Time to count: ${hText(mins)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: mins > 0 && !future ? C.primary : C.danger)),
          ),
          const SizedBox(height: 10),
          TextField(controller: reason, maxLines: 3, onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'Reason (required)', hintText: 'e.g. I was in the office, but the phone was off')),
          const SizedBox(height: 14),
          FilledButton(onPressed: mins > 0 && !future && reason.text.trim().length >= 3 ? () => Navigator.pop(ctx, true) : null, child: Text(old == null ? 'Send request' : 'Save changes')),
        ])),
      );
    }),
  );
  if (ok != true) return false;
  String hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  try {
    final body = {'date': DateFormat('yyyy-MM-dd').format(d), 'from': hm(from!), 'to': hm(to!), 'reason': reason.text.trim()};
    await (old == null ? Api.post('/me/corrections', body) : Api.put('/me/corrections/${old['id']}', body));
    if (context.mounted) toast(context, old == null ? 'Request sent to your admin' : 'Changes sent to your admin');
    return true;
  } catch (e) {
    if (context.mounted) toast(context, e.toString(), error: true);
    return false;
  }
}

/// "10:00 AM – 10:29 AM: waiting for approval" under a day.
class CorrectionLine extends StatelessWidget {
  final Map c;
  const CorrectionLine(this.c, {super.key});
  @override
  Widget build(BuildContext context) {
    final (text, color, icon) = switch (c['status']) {
      'PENDING' => ('waiting for approval', const Color(0xFF9A6516), Icons.hourglass_top),
      'APPROVED' => ('approved, counted as worked', C.primary, Icons.check_circle_outline),
      _ => ('rejected', C.danger, Icons.cancel_outlined),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(child: Text('Correction ${fmtT(c['fromAt'])} – ${fmtT(c['toAt'])}: $text${c['adminNote'] != null ? '\nAdmin: ${c['adminNote']}' : ''}', style: TextStyle(fontSize: 13, color: color))),
      ]),
    );
  }
}

/// Every correction asked for, with its answer. Waiting ones can be changed or cancelled.
class CorrectionsScreen extends StatefulWidget {
  const CorrectionsScreen({super.key});
  @override
  State<CorrectionsScreen> createState() => _CorrectionsScreenState();
}

class _CorrectionsScreenState extends State<CorrectionsScreen> {
  List? list;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/me/corrections');
      if (mounted) setState(() => list = r);
    } catch (e) {
      if (mounted) { setState(() => list ??= const []); toast(context, e.toString(), error: true); }
    }
  }

  Future<void> cancel(Map c) async {
    if (!await confirmCancel(context, 'Cancel this request?', 'Your admin will not see it any more.', 'Cancel request')) return;
    try {
      await Api.delete('/me/corrections/${c['id']}');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Time corrections')),
        floatingActionButton: FloatingActionButton.extended(backgroundColor: C.primary, foregroundColor: Colors.white, shape: const RoundedRectangleBorder(borderRadius: r6), onPressed: () async { if (await askCorrection(context)) load(); }, icon: const Icon(Icons.add), label: const Text('New request')),
        body: RefreshIndicator(
          onRefresh: load,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            const Text('Came late, left early or not recorded? Ask for any day of this month until its last day.', style: TextStyle(color: C.muted, fontSize: 13)),
            const SizedBox(height: 12),
            if (list == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
            if (list?.isEmpty == true) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No requests yet', style: TextStyle(color: C.muted)))),
            for (final c in (list ?? const []).cast<Map>()) Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(DateFormat('EEE, d MMM yyyy').format(DateTime.parse((c['date'] as String).substring(0, 10))), style: const TextStyle(fontWeight: FontWeight.w600))),
                  StatusBadge(c['status'] == 'PENDING' ? 'LATE' : c['status'] == 'APPROVED' ? 'PRESENT' : c['status'] == 'CANCELLED' ? 'OUT' : 'ABSENT', label: c['status'] == 'PENDING' ? 'Waiting' : statusLabel(c['status'])),
                ]),
                const SizedBox(height: 4),
                Text('${fmtT(c['fromAt'])} – ${fmtT(c['toAt'])} (${hText(DateTime.parse(c['toAt']).difference(DateTime.parse(c['fromAt'])).inMinutes)})', style: const TextStyle(color: C.muted)),
                Text('"${c['reason']}"', style: const TextStyle(fontSize: 13)),
                if (c['adminNote'] != null) Text('Admin: ${c['adminNote']}', style: const TextStyle(color: C.muted, fontSize: 13)),
                if (c['status'] == 'PENDING') Wrap(alignment: WrapAlignment.end, children: [
                  TextButton.icon(onPressed: () async { if (await askCorrection(context, old: c)) load(); }, icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Edit')),
                  TextButton(onPressed: () => cancel(c), child: const Text('Cancel request')),
                ]),
              ])),
            ),
          ]),
        ),
      );
}
