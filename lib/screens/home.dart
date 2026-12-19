import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../services/outbox.dart';
import '../services/web_push.dart';
import '../theme.dart';
import 'notifications.dart';
import 'greeting.dart' show eventIcon;
import 'period_card.dart';
import 'widgets.dart';

final tFmt = DateFormat('hh:mm a');
String fmtT(dynamic iso) => iso == null ? '–' : tFmt.format(DateTime.parse(iso).toLocal());

class HomeScreen extends StatefulWidget {
  final void Function(int) goTo;
  const HomeScreen({super.key, required this.goTo});
  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  Map? me, today, wfh, feed;
  List history = [];
  int unread = 0;
  String? error;
  final monthKey = GlobalKey<PeriodCardState>();

  @override
  void initState() {
    super.initState();
    Outbox.synced.addListener(load);
    load();
  }

  @override
  void dispose() {
    Outbox.synced.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    monthKey.currentState?.load();
    try {
      final r = await Future.wait([Api.getCached('/auth/me'), Api.getCached('/me/attendance/today'), Api.getCached('/me/attendance/history')]);
      final ls = await Api.getCached('/leave/summary').catchError((_) => (null, true));
      final offline = r.any((x) => x.$2);
      var t = r[1].$1;
      if (offline && t['record'] != null && !(t['record']['date'] as String).startsWith(DateTime.now().toIso8601String().substring(0, 10))) t = {...t, 'record': null};
      if (!mounted) return;
      setState(() { me = r[0].$1; today = t; history = r[2].$1; wfh = ls.$1?['wfh']; error = offline ? 'No internet. Showing your last saved data.' : null; });
      if (!offline) {
        Api.get('/events/feed').then((f) { if (mounted) setState(() => feed = f); }).catchError((_) {});
        final n = await Api.get('/notifications/unread-count');
        if (mounted) setState(() => unread = n['count']);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final rec = today?['record'];
    final hour = DateTime.now().hour;
    final greet = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
    final status = rec == null ? null : (rec['checkIn'] != null && rec['checkOut'] == null ? 'WORKING' : rec['status']);
    final day = today?['day'] as Map?;
    final worked = day?['workMinutes'] ?? (rec?['checkIn'] == null ? 0 : rec['checkOut'] != null ? rec['workMinutes'] : DateTime.now().difference(DateTime.parse(rec['checkIn'])).inMinutes);
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [ClipRRect(borderRadius: r6, child: Image.asset('assets/icon.png', width: 28, height: 28)), const SizedBox(width: 10), const Text('RarevoAtt', style: TextStyle(fontWeight: FontWeight.w700, color: C.dark))]),
        actions: [
          IconButton(
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined)),
            onPressed: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())); load(); },
          ),
        ],
      ),
      body: RefreshIndicator(
        color: C.primary,
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: const TextStyle(color: C.danger))),
          if (WebPush.needsPermission) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Box(child: Row(children: [
              const Icon(Icons.notifications_active_outlined, color: C.primary),
              const SizedBox(width: 10),
              const Expanded(child: Text('Turn on notifications for shift reminders and check-in alerts.', style: TextStyle(fontSize: 13))),
              TextButton(onPressed: () async { final ok = await WebPush.enable().catchError((_) => false); if (mounted) { toast(context, ok ? 'Notifications on' : 'Notifications are blocked. Allow them in your browser settings.', error: !ok); setState(() {}); } }, child: const Text('Turn on')),
            ])),
          ),
          Text('$greet,', style: const TextStyle(color: C.muted)),
          Text(me?['name'] ?? '…', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text('${me?['employeeCode'] ?? ''}  ·  ${DateFormat('EEEE, d MMM yyyy').format(DateTime.now())}', style: const TextStyle(color: C.muted, fontSize: 13)),
          const SizedBox(height: 16),
          Box(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Expanded(child: Text("Today's attendance", style: TextStyle(fontWeight: FontWeight.w600))), StatusBadge(status)]),
            const Divider(height: 22),
            Row(children: [
              _stat('Check-in', fmtT(rec?['checkIn'])),
              _stat('Check-out', fmtT(rec?['checkOut'])),
              _stat('Worked', hText(worked is num ? worked.round() : 0)),
            ]),
            if (today?['now'] case final Map now?) ...[const SizedBox(height: 16), NowCard(now, day: day, onRefresh: load)],
            if (WorkRing.of(today) case final ring?) ...[const SizedBox(height: 16), ring],
            if (day != null) ...[const SizedBox(height: 14), DayStrip(day)],
            if (today?['wfhToday'] == true || rec?['wfh'] == true) const Padding(padding: EdgeInsets.only(top: 10), child: Row(children: [Icon(Icons.home_outlined, size: 16, color: C.wfh), SizedBox(width: 6), Text('Work from home today: check in from home', style: TextStyle(color: C.wfh, fontSize: 13, fontWeight: FontWeight.w500))])),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => widget.goTo(1),
              icon: const Icon(Icons.fingerprint, size: 20),
              label: Text(rec?['checkIn'] == null ? 'Check in' : rec['checkOut'] == null ? 'Check out' : today?['checkInAgain'] == true ? 'Check in again' : 'View attendance'),
            ),
          ])),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _shortcut(Icons.calendar_month_outlined, 'Calendar', () => widget.goTo(2))),
            const SizedBox(width: 12),
            Expanded(child: _shortcut(Icons.location_on_outlined, today?['office']?['name'] ?? 'No office', null)),
          ]),
          if (wfh != null) Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _shortcut(Icons.home_work_outlined, 'Work from home this month: ${wfh!['used']}${wfh!['limit'] != null ? ' / ${wfh!['limit']}' : ''}${(wfh!['pending'] ?? 0) > 0 ? ' (${wfh!['pending']} waiting)' : ''}', null),
          ),
          ..._events(),
          const SectionTitle('My month'),
          PeriodCard(key: monthKey),
          SectionTitle('Recent attendance', trailing: TextButton(onPressed: () => widget.goTo(2), child: const Text('See all'))),
          Box(padding: EdgeInsets.zero, child: history.isEmpty
              ? const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('No attendance yet', style: TextStyle(color: C.muted))))
              : Column(children: [
                  for (final h in history.take(7))
                    ListTile(
                      dense: true,
                      title: Text(DateFormat('EEE, d MMM').format(DateTime.parse(h['date'])), style: const TextStyle(fontWeight: FontWeight.w500)),
                      subtitle: Text('${fmtT(h['checkIn'])} – ${fmtT(h['checkOut'])}  ·  ${fmtMin(h['workMinutes'])}'),
                      trailing: StatusBadge(h['status']),
                    ),
                ])),
        ]),
      ),
    );
  }

  /// Today's holiday / celebrations and what is coming up, from the admin's events and holidays.
  List<Widget> _events() {
    final f = feed;
    if (f == null) return const [];
    final today = <Map>[
      if (f['holiday'] != null) {'kind': 'HOLIDAY', 'title': f['holiday']['name'], 'note': 'Holiday today'},
      for (final e in (f['events'] as List? ?? const [])) e as Map,
    ];
    final next = <Map>[
      for (final h in (f['holidays'] as List? ?? const [])) {'kind': 'HOLIDAY', 'title': h['name'], 'date': h['date'], 'note': 'Holiday'},
      for (final e in (f['upcoming'] as List? ?? const [])) e as Map,
    ]..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    if (today.isEmpty && next.isEmpty) return const [];
    final df = DateFormat('EEE, d MMM');
    Widget row(Map e, {bool now = false}) => ListTile(
          dense: true,
          leading: Container(
            width: 40, height: 40, alignment: Alignment.center,
            decoration: BoxDecoration(color: now ? const Color(0xFFFFF3DC) : C.light, borderRadius: BorderRadius.circular(10)),
            child: Text(eventIcon(e['kind']), style: const TextStyle(fontSize: 20)),
          ),
          title: Text(e['title'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text([now ? 'Today' : df.format(DateTime.parse(e['date'])), if ((e['note'] ?? '').toString().isNotEmpty) e['note']].join('  ·  '), maxLines: 2, overflow: TextOverflow.ellipsis),
        );
    return [
      const SectionTitle('Events & holidays'),
      Box(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
        for (final e in today) row(e, now: true),
        for (final e in next.take(5)) row(e),
      ])),
    ];
  }

  Widget _stat(String l, String v) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l, style: const TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 2),
        Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
      ]));

  Widget _shortcut(IconData i, String l, VoidCallback? onTap) => InkWell(
        borderRadius: r6,
        onTap: onTap,
        child: Box(child: Row(children: [
          Container(padding: const EdgeInsets.all(7), decoration: const BoxDecoration(color: C.light, borderRadius: r6), child: Icon(i, size: 18, color: C.primary)),
          const SizedBox(width: 10),
          Expanded(child: Text(l, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500))),
        ])),
      );
}
