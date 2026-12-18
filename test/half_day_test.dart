import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rarevoatt/screens/profile.dart';
import 'package:rarevoatt/screens/widgets.dart';
import 'package:rarevoatt/services/day_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('half-day leave is requested from the leave screen', (t) async {
    FlutterSecureStorage.setMockInitialValues({'token': 'x'});
    SharedPreferences.setMockInitialValues({'cache:/me/attendance/today': jsonEncode({'shift': {'startTime': '10:00', 'endTime': '18:00'}})});
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final sent = <http.Request>[];
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: LeaveScreen()));
      await t.pumpAndSettle();
      await t.tap(find.text('New request'));
      await t.pumpAndSettle();
      await t.tap(find.text('Afternoon off'));
      await t.pumpAndSettle();
      expect(find.textContaining('Leave: 2:00 PM – 6:00 PM\nYou work: 10:00 AM – 2:00 PM'), findsOneWidget);
      await t.tap(find.text('Select dates (one or more)'));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.chevron_right)); // next month: every day can be chosen
      await t.pumpAndSettle();
      await t.tap(find.text('14'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Done').evaluate().isNotEmpty ? find.widgetWithText(FilledButton, 'Done') : find.byType(FilledButton).last);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Continue')); // the form scrolls on a small phone
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('0.5 paid leave days'), findsOneWidget);
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
    }, () => MockClient((r) async {
      sent.add(r);
      final p = r.url.path;
      return http.Response(jsonEncode(p.endsWith('/types') ? [{'id': 't1', 'name': 'Casual'}] : p.endsWith('/preview') ? {'days': .5, 'paid': .5, 'lop': 0, 'skipped': 0, 'lopDates': []} : p.endsWith('/summary') ? null : []), 200);
    }));
    final post = sent.where((r) => r.method == 'POST' && r.url.path.endsWith('/leave/requests')).single;
    expect(jsonDecode(post.body)['half'], 'SECOND');
    expect((jsonDecode(post.body)['dates'] as List).length, 1);
  });

  test('halves of a night shift', () => expect(DayState.halves({'startTime': '22:00', 'endTime': '06:00'}), ('10:00 PM – 2:00 AM', '2:00 AM – 6:00 AM')));

  testWidgets('a day in parts', (t) async {
    String at(int h) => DateTime(2026, 12, 21, h).toUtc().toIso8601String();
    Map p(String k, int a, int b) => {'kind': k, 'from': at(a), 'to': at(b), 'minutes': (b - a) * 60};
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DayParts([p('WORK', 10, 13), p('VISIT', 13, 14), p('LOP', 14, 18)]))));
    expect(find.text('02:00 PM – 06:00 PM\nLOP (not worked)'), findsOneWidget);
    expect(find.text('4h'), findsOneWidget);
  });
}
