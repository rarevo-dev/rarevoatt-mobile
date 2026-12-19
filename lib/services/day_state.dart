import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'notify.dart';
import 'outbox.dart';

/// Today's attendance as known on the phone, from the last server answer saved in phone storage plus anything
/// waiting in the offline outbox. Works with no internet and from the background (arrival detection).
class DayState {
  final Map? office; // name, timezone, latitude, longitude, radiusM
  final Map? shift; // startTime, endTime, weeklyOffDays, ...
  final bool checkedIn, checkedOut;
  DayState(this.office, this.shift, this.checkedIn, this.checkedOut);

  static String get todayKey => DateTime.now().toIso8601String().substring(0, 10);

  /// The working day [now] belongs to (yyyy-MM-dd). A night shift goes on after midnight: those hours are still yesterday.
  static String workKey(DateTime now, Map? shift) {
    final s = _hm(shift?['startTime'] ?? '09:30'), e = _hm(shift?['endTime'] ?? '18:30'), m = now.hour * 60 + now.minute;
    final day = e <= s && m < e + (s - e) / 2 ? DateTime(now.year, now.month, now.day - 1) : now;
    return day.toIso8601String().substring(0, 10);
  }

  static Future<Map?> cached(String path) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final s = p.getString('cache:$path');
    return s == null ? null : jsonDecode(s) as Map?;
  }

  static Future<DayState> load() async {
    final t = await cached('/me/attendance/today');
    final rec = t?['record'];
    final isToday = rec != null && (rec['date'] as String? ?? '').startsWith(workKey(DateTime.now(), t?['shift']));
    final pending = await Outbox.pendingPunchesToday();
    return DayState(
      t?['office'],
      t?['shift'],
      (isToday && rec['checkIn'] != null) || pending.contains('CHECK_IN'),
      (isToday && rec['checkOut'] != null) || pending.contains('CHECK_OUT'),
    );
  }

  static int _hm(String? s) {
    final p = (s ?? '00:00').split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  int get startMin => _hm(shift?['startTime'] ?? '09:30');
  int get endMin => _hm(shift?['endTime'] ?? '18:30');

  /// True once today's shift has ended (overnight shifts: between the end and the next start).
  bool afterShiftEnd(DateTime now) {
    final m = now.hour * 60 + now.minute;
    return endMin > startMin ? m >= endMin : (m >= endMin && m < startMin);
  }

  /// When to look for a missed arrival in the background: from 2 hours before the shift until it ends, on working days.
  bool mayArrive(DateTime now) {
    final off = ((shift?['weeklyOffDays'] as List?) ?? const [0]).map((e) => (e as num).toInt());
    if (checkedIn || shift == null || off.contains(now.weekday % 7)) return false;
    final m = now.hour * 60 + now.minute;
    return endMin > startMin ? m >= startMin - 120 && m < endMin : m >= startMin - 120;
  }

  /// The two halves of the shift for half-day leave, e.g. ("10:00 AM – 2:00 PM", "2:00 PM – 6:00 PM").
  static (String, String) halves(Map? shift) {
    final s = _hm(shift?['startTime'] ?? '09:30'), e0 = _hm(shift?['endTime'] ?? '18:30'), e = e0 <= s ? e0 + 1440 : e0, mid = ((s + e) / 2).round();
    String t(int m) => fmt(m % 1440);
    return ('${t(s)} – ${t(mid)}', '${t(mid)} – ${t(e)}');
  }

  /// "14:00" as "2:00 PM".
  static String clock(String hm) => fmt(_hm(hm));

  /// What a leave request is on one day, e.g. "Evening, 2:00 PM – 6:00 PM (4h)". Empty when the server sent no times.
  static String leaveText(Map r) {
    final t = r['time'] as Map?, part = switch (r['half']) { 'FIRST' => 'Morning, ', 'SECOND' => 'Evening, ', 'HOURS' => '', _ => 'Full day, ' };
    if (t == null) return r['half'] == 'HOURS' && r['leaveFrom'] != null ? '${clock(r['leaveFrom'])} – ${clock(r['leaveTo'])}' : part.replaceAll(', ', '');
    final m = (t['minutes'] as num).round();
    return '$part${clock(t['from'])} – ${clock(t['to'])} (${m ~/ 60}h${m % 60 > 0 ? ' ${m % 60}m' : ''})';
  }

  /// Length of half a shift, in minutes.
  static int halfMinutes(Map? shift) {
    final s = _hm(shift?['startTime'] ?? '09:30'), e0 = _hm(shift?['endTime'] ?? '18:30'), e = e0 <= s ? e0 + 1440 : e0;
    return ((e - s) / 2).round();
  }

  static String fmt(int minutes) {
    final h = minutes ~/ 60, m = minutes % 60;
    return '${h % 12 == 0 ? 12 : h % 12}:${m.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
  }
}

/// Check-in and check-out reminders at the employee's shift times, scheduled on the phone so they fire
/// even with no internet or when the app is closed. Skips weekly offs, holidays and approved leave.
class Reminders {
  static const _checkIn = 100, _checkOut = 200, _days = 7;

  static Future<void> sync() async {
    try {
      for (var i = 0; i < _days; i++) {
        await Notify.cancel(_checkIn + i);
        await Notify.cancel(_checkOut + i);
      }
      final st = await DayState.load();
      if (st.shift == null || st.office == null) return;
      final zone = (st.office!['timezone'] as String?) ?? 'Asia/Kolkata';
      final off = ((st.shift!['weeklyOffDays'] as List?) ?? [0]).map((e) => (e as num).toInt()).toSet();
      final holidays = (await _list('/leave/holidays')).map((h) => (h['date'] as String).substring(0, 10)).toSet();
      final leaves = await _list('/leave/requests?status=APPROVED');
      bool onLeave(String d) => leaves.where((l) => l['kind'] != 'WFH').any((l) {
            final ds = (l['dates'] as List?) ?? const [];
            if (ds.isNotEmpty) return ds.any((x) => (x as String).startsWith(d));
            return (l['fromDate'] as String).substring(0, 10).compareTo(d) <= 0 && (l['toDate'] as String).substring(0, 10).compareTo(d) >= 0;
          });

      final now = DateTime.now();
      for (var i = 0; i < _days; i++) {
        final day = DateTime(now.year, now.month, now.day + i);
        final key = day.toIso8601String().substring(0, 10);
        if (off.contains(day.weekday % 7) || holidays.contains(key) || onLeave(key)) continue;
        final start = day.add(Duration(minutes: st.startMin));
        if (!(i == 0 && st.checkedIn)) {
          await Notify.scheduleAt(_checkIn + i, start, zone, 'Time to check in', 'Your shift starts at ${DayState.fmt(st.startMin)}. Tap to check in.',
              payload: 'shift_start', fullScreen: true);
        }
        // Check-out reminder only for today, once checked in (future days are set when they check in).
        if (i == 0 && st.checkedIn && !st.checkedOut) {
          var end = day.add(Duration(minutes: st.endMin + 15));
          if (st.endMin <= st.startMin) end = end.add(const Duration(days: 1));
          await Notify.scheduleAt(_checkOut, end, zone, 'Your shift has ended', 'Tap to check out. If you leave the office you will be checked out automatically.',
              payload: 'checkout');
        }
      }
    } catch (_) {}
  }

  /// A list saved from an earlier server answer (holidays, leave), or empty.
  static Future<List> _list(String path) async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('cache:$path');
    if (s == null) return [];
    final d = jsonDecode(s);
    return d is List ? d : [];
  }
}
