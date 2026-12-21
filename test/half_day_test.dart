import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:rarevoatt/screens/attendance.dart';
import 'package:rarevoatt/screens/day_card.dart';
import 'package:rarevoatt/screens/leave_days.dart';
import 'package:rarevoatt/screens/period_card.dart';
import 'package:rarevoatt/screens/profile.dart';
import 'package:rarevoatt/screens/widgets.dart';
import 'package:rarevoatt/services/day_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const shift = {'startTime': '10:00', 'endTime': '18:00', 'minWorkMinutes': 480};

void phone(WidgetTester t, [double height = 2400]) {
  t.view.physicalSize = Size(1080, height);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  FlutterSecureStorage.setMockInitialValues({'token': 'x'});
}

void main() {
  testWidgets('one leave request with a different part for each date', (t) async {
    phone(t, 3600);
    SharedPreferences.setMockInitialValues({'cache:/me/attendance/today': jsonEncode({'shift': shift})});
    final sent = <http.Request>[];
    final next = DateTime(DateTime.now().year, DateTime.now().month + 1), f = DateFormat('yyyy-MM-dd');
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: LeaveScreen()));
      await t.pumpAndSettle();
      await t.tap(find.text('New request'));
      await t.pumpAndSettle();
      await t.tap(find.text('Select dates (one or more)'));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.chevron_right)); // next month: every day can be chosen
      await t.pumpAndSettle();
      for (final d in ['13', '14', '15']) {
        await t.tap(find.text(d));
        await t.pump();
      }
      await t.tap(find.widgetWithText(FilledButton, 'Done'));
      await t.pumpAndSettle();
      expect(find.text('Total: 3 days of leave (24h)'), findsOneWidget); // full days until changed
      // First row of buttons = "set all", then one row for each date.
      await t.tap(find.text('Evening').at(2));
      await t.pumpAndSettle();
      await t.tap(find.text('Hours').at(3));
      await t.pumpAndSettle();
      expect(find.text('On leave 2:00 PM – 6:00 PM (4h)'), findsOneWidget);
      expect(find.text('On leave 10:00 AM – 12:00 PM (2h)'), findsOneWidget);
      expect(find.text('Total: 1.75 days of leave (14h)'), findsOneWidget);
      await t.ensureVisible(find.text('Continue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('1.75 paid leave days'), findsOneWidget);
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
    }, () => MockClient((r) async {
      sent.add(r);
      final p = r.url.path;
      return http.Response(jsonEncode(p.endsWith('/types') ? [{'id': 't1', 'name': 'Casual'}] : p.endsWith('/preview') ? {'days': 1.75, 'paid': 1.75, 'lop': 0, 'skipped': 0, 'lopDates': []} : p.endsWith('/summary') ? null : []), 200);
    }));
    final body = jsonDecode(sent.where((r) => r.method == 'POST' && r.url.path.endsWith('/leave/requests')).single.body);
    String day(int d) => f.format(DateTime(next.year, next.month, d));
    expect(body['dates'], [day(13), day(14), day(15)]);
    expect(body['parts'], {day(13): 'FULL', day(14): 'SECOND', day(15): '10:00-12:00'});
  });

  testWidgets('set all, remove a date, and wrong hours', (t) async {
    phone(t, 3000);
    var days = {DateTime(2026, 12, 21): LeavePart.full, DateTime(2026, 12, 22): const LeavePart('HOURS', TimeOfDay(hour: 14, minute: 0), TimeOfDay(hour: 14, minute: 0))};
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(builder: (_, set) => SingleChildScrollView(child: LeaveDays(days: days, shift: shift, onChanged: (v) => set(() => days = v)))))));
    expect(find.text('The end must be after the start'), findsOneWidget);
    await t.tap(find.text('Morning').first);
    await t.pump();
    expect(days.values.map((p) => p.value).toSet(), {'FIRST'});
    expect(find.text('Total: 1 day of leave (8h)'), findsOneWidget);
    await t.tap(find.byTooltip('Remove this date').first);
    await t.pump();
    expect(days.length, 1);
    expect(find.text('Total: 0.5 days of leave (4h)'), findsOneWidget);
  });

  testWidgets('check-out offers to stay only at the office with hours missing', (t) async {
    Future<void> show({int left = 80, bool atOffice = true}) => t.pumpWidget(MaterialApp(home: CheckOutDialog(key: UniqueKey(), worked: 480 - left, left: left, late: 42, atOffice: atOffice, canCover: true)));
    await show();
    expect(find.text('Stay 1h 20m more?'), findsOneWidget);
    expect(find.textContaining('came 42m late. If you stay 1h 20m more (until 12 am)'), findsOneWidget);
    await show(atOffice: false);
    expect(find.text('Check out now?'), findsOneWidget);
    expect(find.textContaining('1h 20m of today is still missing'), findsOneWidget);
    await show(left: 0);
    expect(find.text('You have completed your hours for today.'), findsOneWidget);
  });

  testWidgets('checked out during the shift: check in again, no additional hours; limit; after the shift', (t) async {
    phone(t, 6000);
    final now = DateTime.now();
    Future<void> show({required bool over, int? max, int used = 1, bool leave = false}) async {
      SharedPreferences.setMockInitialValues({});
      // A shift around the present moment, so the test is right at any hour.
      String hm(int m) => '${(m ~/ 60 % 24).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
      final m = now.hour * 60 + now.minute, s = over ? (m - 120 + 1440) % 1440 : (m - 60 + 1440) % 1440, e = over ? (m - 30 + 1440) % 1440 : (m + 60) % 1440;
      final sh = {'startTime': hm(s), 'endTime': hm(e), 'minWorkMinutes': 480};
      final data = {
        'record': {'date': '${DayState.workKey(now, sh)}T00:00:00.000Z', 'checkIn': now.subtract(const Duration(hours: 2)).toUtc().toIso8601String(), 'checkOut': now.toUtc().toIso8601String(), 'status': 'PRESENT', 'events': []},
        'shift': sh, 'office': {'name': 'Office', 'latitude': 17.4, 'longitude': 78.4, 'radiusM': 100}, 'checkInsMax': max, 'checkInsUsed': used, 'onLeave': leave, 'rules': {}, if (leave) 'record': null,
      };
      await http.runWithClient(() async {
        await t.pumpWidget(MaterialApp(home: AttendanceScreen(key: UniqueKey(), onChanged: () {})));
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(seconds: 1));
      }, () => MockClient((r) async => http.Response(jsonEncode(data), 200)));
    }

    await show(over: false, max: 3);
    expect(find.text('Check in again'), findsOneWidget);
    expect(find.text('2 of 3 check-ins left today'), findsOneWidget);
    expect(find.text('Start additional hours'), findsNothing);
    await show(over: false, max: 2, used: 2);
    expect(find.text('No check-in left today'), findsOneWidget);
    expect(find.text('Check in again'), findsNothing);
    expect(find.text('Start additional hours'), findsNothing);
    await show(over: false, leave: true); // on leave, but came to work
    expect(find.text('Check in'), findsOneWidget);
    expect(find.text('You are on leave today. Working today gives the leave back.'), findsOneWidget);
    await show(over: true);
    expect(find.text('Start additional hours'), findsOneWidget);
    expect(find.text('Check in again'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  testWidgets('hours by week, month and year: tap a day for all of it', (t) async {
    phone(t, 4200);
    final now = DateTime.now(), ym = DateFormat('yyyy-MM').format(now), f = DateFormat('yyyy-MM-dd');
    final totals = {'present': 2, 'absent': 0, 'lateDays': 1, 'halfDays': 0, 'scheduled': 960, 'worked': 1020, 'inShift': 900, 'afterShift': 120, 'late': 60, 'remaining': 60, 'extra': 60, 'balance': 0, 'lop': 60};
    String at(int d, int h) => DateTime(now.year, now.month, d, h).toUtc().toIso8601String();
    Map day(int d, Map x) => {'date': '$ym-${'$d'.padLeft(2, '0')}', 'state': 'NONE', 'status': '', 'worked': 0, 'late': 0, 'remaining': 0, 'extra': 0, 'lop': 0, ...x};
    final asked = <String>[];
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: PeriodCard()))));
      await t.pumpAndSettle();
      expect(find.text('LOP hours'), findsOneWidget);
      expect(find.text('   After the shift'), findsOneWidget);
      expect(find.text('Came'), findsNothing);
      await t.tap(find.text('2').first);
      await t.pumpAndSettle();
      for (final x in ['Came', '10:00 AM', 'Left', '08:00 PM', '9h', 'of 8h', 'In shift 7h', 'After shift 2h', '10:00 AM – 06:00 PM', '06:00 PM – 08:00 PM']) { expect(find.text(x), findsWidgets, reason: x); }
      await t.ensureVisible(find.text('See every day'));
      await t.pumpAndSettle();
      await t.tap(find.text('See every day'));
      await t.pumpAndSettle();
      expect(find.byType(DayCard), findsNWidgets(2)); // the open day and the list
      await t.ensureVisible(find.byTooltip('Previous month'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Previous month'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Week'));
      await t.pumpAndSettle();
      await t.tap(find.text('Week'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Year'));
      await t.pumpAndSettle();
      await t.tap(find.text('Year'));
      await t.pumpAndSettle();
      expect(find.text('Jan'), findsNWidgets(2)); // the bar and the line
      await t.ensureVisible(find.text('Jan').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Jan').last); // opens that month
      await t.pumpAndSettle();
    }, () => MockClient((r) async {
      asked.add('${r.url.queryParameters['period']} ${r.url.queryParameters['date']}');
      return http.Response(jsonEncode({'totals': totals, 'months': [{'month': '${now.year}-01', 'totals': totals}], 'days': [
        day(1, {}), day(2, {'state': 'DONE', 'status': 'LATE', 'checkIn': at(2, 10), 'checkOut': at(2, 20), 'scheduled': 480, 'worked': 540, 'inShift': 420, 'afterShift': 120, 'late': 60, 'extra': 60,
          'sessions': [{'type': 'NORMAL', 'in': at(2, 10), 'out': at(2, 18), 'minutes': 480}, {'type': 'ADDITIONAL', 'in': at(2, 18), 'out': at(2, 20), 'minutes': 120}]}),
      ]}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    final today = f.format(now);
    expect(asked, ['month $today', 'month ${f.format(DateTime(now.year, now.month - 1))}', 'week $today', 'year $today', 'month ${now.year}-01-01']);
  });

  test('a request says from when to when and how many hours', () {
    expect(DayState.leaveText({'half': 'SECOND', 'time': {'from': '14:00', 'to': '18:00', 'minutes': 240}}), 'Evening, 2:00 PM – 6:00 PM (4h)');
    expect(DayState.leaveText({'half': 'HOURS', 'time': {'from': '10:00', 'to': '12:30', 'minutes': 150}}), '10:00 AM – 12:30 PM (2h 30m)');
    expect(DayState.leaveText({'time': {'from': '10:00', 'to': '18:00', 'minutes': 480}}), 'Full day, 10:00 AM – 6:00 PM (8h)');
  });

  test('halves of a night shift', () => expect(DayState.halves({'startTime': '22:00', 'endTime': '06:00'}), ('10:00 PM – 2:00 AM', '2:00 AM – 6:00 AM')));

  testWidgets('a day in parts', (t) async {
    String at(int h) => DateTime(2026, 12, 21, h).toUtc().toIso8601String();
    Map p(String k, int a, int b) => {'kind': k, 'from': at(a), 'to': at(b), 'minutes': (b - a) * 60};
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DayParts([p('WORK', 10, 13), p('VISIT', 13, 14), p('LOP', 14, 18)]))));
    expect(find.text('02:00 PM – 06:00 PM\nLOP (not worked)'), findsOneWidget);
    expect(find.text('4h'), findsOneWidget);
  });

  testWidgets('leave dates: a range from the first to the last day, without Sundays', (t) async {
    phone(t);
    final next = DateTime(DateTime.now().year, DateTime.now().month + 1);
    Set<DateTime>? got;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => got = await showDialog<Set<DateTime>>(context: c, builder: (_) => const MultiDatePicker(initial: {})), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.chevron_right));
    await t.pumpAndSettle();
    await t.tap(find.text('Range'));
    await t.pump();
    await t.tap(find.text('3'));
    await t.pump();
    await t.tap(find.text('12'));
    await t.pump();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    final want = [for (var d = 3; d <= 12; d++) DateTime(next.year, next.month, d)].where((d) => d.weekday != DateTime.sunday).toSet();
    expect(got, want);
  });
}
