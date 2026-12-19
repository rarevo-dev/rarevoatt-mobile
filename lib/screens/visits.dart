import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../services/day_state.dart';
import '../theme.dart';
import 'widgets.dart';

/// Client visits: ask for hours away from the office during the shift. Once the admin approves,
/// time away in those hours counts as work instead of a break.
class VisitsScreen extends StatefulWidget {
  const VisitsScreen({super.key});
  @override
  State<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends State<VisitsScreen> {
  List visits = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/me/visits');
      if (mounted) setState(() { visits = r; loading = false; });
    } catch (e) {
      if (mounted) { setState(() => loading = false); toast(context, e.toString(), error: true); }
    }
  }

  String _hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Ask for a visit, or change one ([old]).
  Future<void> request([Map? old]) async {
    DateTime at(String k) => DateTime.parse(old![k]).toLocal();
    var date = old == null ? DateTime.now() : at('fromAt');
    TimeOfDay? from = old == null ? null : TimeOfDay.fromDateTime(at('fromAt')), to = old == null ? null : TimeOfDay.fromDateTime(at('toAt'));
    final today = old == null ? await DayState.cached('/me/attendance/today') : null;
    final n = today?['now'] as Map?;
    if (!mounted) return;
    if (n?['state'] == 'OUT') { // already outside: offer the time they left
      final left = DateTime.parse(n!['since']).toLocal();
      if (DateUtils.isSameDay(left, DateTime.now())) from = TimeOfDay.fromDateTime(left);
    }
    final approved = old?['status'] == 'APPROVED', week = DateTime.now().subtract(const Duration(days: 7)), firstDate = date.isBefore(week) ? date : week;
    final client = TextEditingController(text: old?['client']), purpose = TextEditingController(text: old?['purpose']);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(old == null ? 'Request client visit' : 'Change client visit', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(approved ? 'This visit is approved. After you change it, your admin has to approve it again.' : 'Choose the hours you will be at the client. Your admin approves them.', style: const TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                onPressed: () async {
                  final d = await showDatePicker(context: ctx, initialDate: date, firstDate: firstDate, lastDate: DateTime.now().add(const Duration(days: 90)));
                  if (d != null) set(() => date = d);
                },
                label: Text(DateFormat('EEE, d MMM yyyy').format(date)),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: OutlinedButton(
                  onPressed: () async { final t = await showTimePicker(context: ctx, initialTime: from ?? const TimeOfDay(hour: 11, minute: 0)); if (t != null) set(() => from = t); },
                  child: Text(from == null ? 'From' : from!.format(ctx)),
                )),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(
                  onPressed: () async { final t = await showTimePicker(context: ctx, initialTime: to ?? const TimeOfDay(hour: 13, minute: 0)); if (t != null) set(() => to = t); },
                  child: Text(to == null ? 'To' : to!.format(ctx)),
                )),
              ]),
              const SizedBox(height: 10),
              TextField(controller: client, decoration: const InputDecoration(labelText: 'Client name / place')),
              const SizedBox(height: 10),
              TextField(controller: purpose, maxLines: 2, decoration: const InputDecoration(labelText: 'Purpose (optional)')),
              const SizedBox(height: 14),
              FilledButton(onPressed: from == null || to == null ? null : () => Navigator.pop(ctx, true), child: Text(old == null ? 'Send request' : 'Save changes')),
            ]),
          )),
    );
    if (ok != true || from == null || to == null) return;
    try {
      final body = {'date': DateFormat('yyyy-MM-dd').format(date), 'from': _hm(from!), 'to': _hm(to!), 'client': client.text.trim(), 'purpose': purpose.text.trim()};
      await (old == null ? Api.post('/me/visits', body) : Api.put('/me/visits/${old['id']}', body));
      if (!mounted) return;
      toast(context, old == null ? 'Visit request sent to your admin' : 'Changes sent to your admin');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> addExtra(Map v) async {
    if (await askExtraTime(context, v, until: v['extraStatus'] == 'PENDING' ? DateTime.parse(v['extraTo']).toLocal() : null)) load();
  }

  Future<void> cancelExtra(Map v) async {
    try {
      await Api.delete('/me/visits/${v['id']}/extra');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  /// "Extra time until 06:00 PM: waiting for approval", or null when none was asked for.
  Widget? _extraLine(Map v, DateFormat t) {
    final st = v['extraStatus'];
    if (st == null || v['extraTo'] == null) return null;
    final until = t.format(DateTime.parse(v['extraTo']).toLocal());
    final (text, color) = switch (st) {
      'PENDING' => ('Extra time until $until: waiting for approval', C.warning),
      'APPROVED' => ('Extra time until $until: accepted', C.primary),
      _ => ('Extra time until $until: rejected', C.danger),
    };
    return Text('$text${v['extraNote'] != null ? '\nAdmin: ${v['extraNote']}' : ''}', style: TextStyle(fontSize: 12, color: color));
  }

  Future<void> cancel(Map v) async {
    if (!await confirmCancel(context, 'Cancel this visit?', '${v['client']}: these hours will not count as a client visit.', 'Cancel visit')) return;
    try {
      await Api.delete('/me/visits/${v['id']}');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DateFormat('hh:mm a'), d = DateFormat('EEE, d MMM');
    return Scaffold(
      appBar: AppBar(title: const Text('Client visits')),
      floatingActionButton: FloatingActionButton.extended(backgroundColor: C.primary, foregroundColor: Colors.white, shape: const RoundedRectangleBorder(borderRadius: r6), onPressed: request, icon: const Icon(Icons.add), label: const Text('Request visit')),
      body: RefreshIndicator(
        onRefresh: load,
        child: loading
            ? ListView(children: const [Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))])
            : visits.isEmpty
                ? ListView(children: const [Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No client visits yet.\nTap "Request visit" when you need to go to a client during your shift.', textAlign: TextAlign.center, style: TextStyle(color: C.muted))))])
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                    itemCount: visits.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final v = visits[i];
                      final st = v['status'] as String;
                      final extra = _extraLine(v, t), waiting = v['extraStatus'] == 'PENDING';
                      final canAdd = st == 'APPROVED' && !waiting && !DateTime.parse(v['fromAt']).isAfter(DateTime.now());
                      final mine = st == 'PENDING' || (st == 'APPROVED' && DateTime.parse(v['fromAt']).isAfter(DateTime.now())); // theirs to change until it starts
                      return Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(v['client'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${d.format(DateTime.parse(v['fromAt']).toLocal())}  ·  ${t.format(DateTime.parse(v['fromAt']).toLocal())} – ${t.format(DateTime.parse(v['toAt']).toLocal())}', style: const TextStyle(color: C.muted, fontSize: 13)),
                          if (v['adminNote'] != null) Text('Admin: ${v['adminNote']}', style: const TextStyle(fontSize: 12)),
                          if (extra != null) Padding(padding: const EdgeInsets.only(top: 2), child: extra),
                          ChangedLine(v),
                        ])),
                        const SizedBox(width: 8),
                        StatusBadge(st == 'PENDING' ? 'LATE' : st == 'APPROVED' ? 'PRESENT' : st == 'CANCELLED' ? 'OUT' : 'ABSENT', label: st == 'PENDING' ? 'Waiting' : statusLabel(st)),
                      ]),
                        if (mine || canAdd || waiting) Wrap(alignment: WrapAlignment.end, children: [
                          if (mine) TextButton.icon(onPressed: () => request(v), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Edit')),
                          if (mine) TextButton(onPressed: () => cancel(v), child: const Text('Cancel')),
                          if (canAdd) TextButton(onPressed: () => addExtra(v), child: const Text('Add extra time')),
                          if (waiting) TextButton.icon(onPressed: () => addExtra(v), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Edit extra')),
                          if (waiting) TextButton(onPressed: () => cancelExtra(v), child: const Text('Cancel extra')),
                        ]),
                      ]));
                    },
                  ),
      ),
    );
  }
}

/// The visit took longer than approved: ask for a later end time, right away or days later. [until]: when they were back
/// (or the shift end), offered as the real end. True when the request was sent.
Future<bool> askExtraTime(BuildContext context, Map v, {DateTime? until}) async {
  final end = DateTime.parse(v['toAt']).toLocal();
  TimeOfDay? to = until == null ? null : TimeOfDay.fromDateTime(until);
  final change = v['extraStatus'] == 'PENDING', reason = TextEditingController(text: change ? v['extraReason'] : null);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final mins = to == null ? 0 : to!.hour * 60 + to!.minute - end.hour * 60 - end.minute;
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(change ? 'Change extra time' : 'Add extra time', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('${v['client']}, ${DateFormat('EEE, d MMM').format(end)}. Approved until ${DateFormat('hh:mm a').format(end)}. Once your admin accepts, the extra time counts in your working hours.', style: const TextStyle(color: C.muted, fontSize: 13)),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            icon: const Icon(Icons.schedule, size: 18),
            onPressed: () async {
              final t = await showTimePicker(context: ctx, initialTime: to ?? TimeOfDay(hour: end.hour < 23 ? end.hour + 1 : 23, minute: end.minute));
              if (t != null) set(() => to = t);
            },
            label: Text(to == null ? 'When did the visit really end?' : 'Ended at ${to!.format(ctx)}'),
          ),
          if (to != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(mins > 0 ? 'Extra time: ${hText(mins)}' : 'Choose a time after ${DateFormat('hh:mm a').format(end)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: mins > 0 ? C.primary : C.danger)),
          ),
          const SizedBox(height: 10),
          TextField(controller: reason, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason (optional)')),
          const SizedBox(height: 14),
          FilledButton(onPressed: mins > 0 ? () => Navigator.pop(ctx, true) : null, child: const Text('Send request')),
        ]),
      );
    }),
  );
  if (ok != true || to == null) return false;
  try {
    await Api.post('/me/visits/${v['id']}/extra', {'to': '${to!.hour.toString().padLeft(2, '0')}:${to!.minute.toString().padLeft(2, '0')}', 'reason': reason.text.trim()});
    if (context.mounted) toast(context, 'Extra time request sent to your admin');
    return true;
  } catch (e) {
    if (context.mounted) toast(context, e.toString(), error: true);
    return false;
  }
}
