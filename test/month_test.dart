import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:rarevoatt/screens/calendar.dart';
import 'package:rarevoatt/screens/widgets.dart';

void main() {
  test('minutes are shown as hours and minutes, never as decimals', () {
    expect([hSigned(100), hSigned(-65), hSigned(60, plus: true), hSigned(0, plus: true)], ['1h 40m', '-1h 5m', '+1h 0m', '0h']);
  });

  testWidgets('calendar shows the chosen day, the totals show the month', (t) async {
    FlutterSecureStorage.setMockInitialValues({'token': 'x'});
    t.view.physicalSize = const Size(1080, 6000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final rec = {'date': '${today}T00:00:00.000Z', 'status': 'LATE', 'checkIn': '${today}T05:30:00Z', 'checkOut': '${today}T12:30:00Z', 'workMinutes': 420, 'lateMinutes': 60};
    final totals = {'present': 3, 'absent': 0, 'lateDays': 1, 'halfDays': 0, 'scheduled': 1440, 'worked': 1440, 'remaining': 60, 'extra': 60, 'extraPending': 30, 'balance': 0, 'lop': 60, 'incomplete': 1};
    final day = {'date': today, 'state': 'DONE', 'status': 'LATE', 'checkIn': '${today}T05:30:00Z', 'checkOut': '${today}T12:30:00Z', 'inShift': 420, 'afterShift': 0, 'scheduled': 480, 'worked': 420, 'late': 60, 'remaining': 60, 'extra': 0, 'extraPending': 0, 'balance': -60, 'lop': 60};
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CalendarScreen()));
      await t.pumpAndSettle();
    }, () => MockClient((r) async => http.Response(jsonEncode(r.url.path.endsWith('/month') ? {'totals': totals, 'days': [day]} : {'records': [rec], 'holidays': [], 'leaves': [], 'events': []}), 200)));
    expect(t.takeException(), isNull);
    for (final x in ['7h', 'of 8h', 'In shift 7h', 'After shift 0m']) { expect(find.text(x), findsOneWidget, reason: x); } // the chosen day's card
    // The month's totals are shown once, on Home and in My hours.
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MonthTotals(totals))));
    expect(find.text('3 present · 0 absent · 1 late · 0 half days'), findsOneWidget);
    expect(find.text('24h 0m'), findsNWidgets(2)); // total and worked
    expect(find.text('8h 0m'), findsOneWidget); // average per day
    expect(find.textContaining('1 day without a sure check-out'), findsOneWidget);
  });
}
