import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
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

  Future<void> request() async {
    var date = DateTime.now();
    TimeOfDay? from, to;
    final client = TextEditingController(), purpose = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Request client visit', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text('Choose the hours you will be at the client. Your admin approves them.', style: TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                onPressed: () async {
                  final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime.now().subtract(const Duration(days: 7)), lastDate: DateTime.now().add(const Duration(days: 90)));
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
              FilledButton(onPressed: from == null || to == null ? null : () => Navigator.pop(ctx, true), child: const Text('Send request')),
            ]),
          )),
    );
    if (ok != true || from == null || to == null) return;
    try {
      await Api.post('/me/visits', {'date': DateFormat('yyyy-MM-dd').format(date), 'from': _hm(from!), 'to': _hm(to!), 'client': client.text.trim(), 'purpose': purpose.text.trim()});
      if (!mounted) return;
      toast(context, 'Visit request sent to your admin');
      load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> cancel(Map v) async {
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
                      return Box(child: Row(children: [
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(v['client'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${d.format(DateTime.parse(v['fromAt']).toLocal())}  ·  ${t.format(DateTime.parse(v['fromAt']).toLocal())} – ${t.format(DateTime.parse(v['toAt']).toLocal())}', style: const TextStyle(color: C.muted, fontSize: 13)),
                          if (v['adminNote'] != null) Text('Admin: ${v['adminNote']}', style: const TextStyle(fontSize: 12)),
                        ])),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          StatusBadge(st == 'PENDING' ? 'LATE' : st == 'APPROVED' ? 'PRESENT' : 'ABSENT', label: statusLabel(st)),
                          if (st == 'PENDING') TextButton(onPressed: () => cancel(v), child: const Text('Cancel')),
                        ]),
                      ]));
                    },
                  ),
      ),
    );
  }
}
