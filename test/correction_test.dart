import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:rarevoatt/screens/corrections.dart';
import 'package:rarevoatt/screens/day_card.dart';
import 'package:rarevoatt/services/consent.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'token': 'x'});
    SharedPreferences.setMockInitialValues({'cache:/me/attendance/today': jsonEncode({'shift': {'startTime': '00:00', 'endTime': '23:59', 'minWorkMinutes': 480}})});
  });
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(1080, 3000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  // The 1st of this month at 00:30: always in this month and over (except in its first minutes).
  final n = DateTime.now(), day = DateTime(n.year, n.month), key = DateFormat('yyyy-MM-dd').format(day);
  String at(int h, int m) => DateTime(day.year, day.month, day.day, h, m).toUtc().toIso8601String();
  Map card(Map more) => {'date': key, 'state': 'DONE', 'status': 'LATE', 'checkIn': at(0, 30), 'checkOut': at(8, 0), 'scheduled': 480, 'worked': 450, 'inShift': 450, 'late': 30, 'lop': 30, 'remaining': 30, 'sessions': [], ...more};

  testWidgets('a late day: ask for the missing morning, with a reason', (t) async {
    phone(t);
    final sent = <http.Request>[];
    var changed = 0;
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DayCard(card({}), onChanged: () => changed++)))));
      await t.tap(find.text('Request correction'));
      await t.pumpAndSettle();
      expect(find.text('From 12:00 AM'), findsOneWidget); // shift start to when they came is offered
      expect(find.text('To 12:30 AM'), findsOneWidget);
      expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send request')).onPressed, isNull); // no reason yet
      await t.enterText(find.byType(TextField), 'Phone was off');
      await t.pump();
      await t.ensureVisible(find.text('Send request'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }, () => MockClient((r) async { sent.add(r); return http.Response('{}', 200); }));
    expect(sent.single.url.path, '/api/me/corrections');
    expect(jsonDecode(sent.single.body), {'date': key, 'from': '00:00', 'to': '00:30', 'reason': 'Phone was off'});
    expect(changed, 1);
  });

  testWidgets('hours are picked by tapping, or the whole day at once', (t) async {
    phone(t);
    SharedPreferences.setMockInitialValues({'cache:/me/attendance/today': jsonEncode({'shift': {'startTime': '10:00', 'endTime': '18:00', 'minWorkMinutes': 480}})});
    final sent = <http.Request>[];
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => askCorrection(c, date: day), child: const Text('go'))))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.tap(find.text('11:00 AM – 12:00 PM'));
      await t.pump();
      await t.tap(find.text('1:00 PM – 2:00 PM')); // extends to here
      await t.pump();
      expect(find.text('From 11:00 AM'), findsOneWidget);
      expect(find.text('To 2:00 PM'), findsOneWidget);
      await t.tap(find.text('Full day'));
      await t.pump();
      expect(find.text('Time to count: 8h'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Phone was lost');
      await t.pump();
      await t.ensureVisible(find.text('Send request'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
    }, () => MockClient((r) async { sent.add(r); return http.Response('{}', 200); }));
    final b = jsonDecode(sent.single.body);
    expect([b['from'], b['to']], ['10:00', '18:00']);
  });

  testWidgets('no button for a waiting day, a full day or another month; the answer is shown', (t) async {
    phone(t);
    Future<void> show(Map d) => t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DayCard(d, onChanged: () {})))));
    final c = {'id': 'c', 'fromAt': at(0, 0), 'toAt': at(0, 30), 'status': 'PENDING', 'adminNote': null};
    await show(card({'corrections': [c]}));
    expect(find.textContaining('waiting for approval'), findsOneWidget);
    expect(find.text('Request correction'), findsNothing);
    await show(card({'corrections': [{...c, 'status': 'REJECTED', 'adminNote': 'Not seen'}]}));
    expect(find.textContaining('rejected\nAdmin: Not seen'), findsOneWidget);
    expect(find.text('Request correction'), findsOneWidget); // may ask again
    await show(card({'late': 0, 'lop': 0, 'remaining': 0, 'status': 'PRESENT'}));
    expect(find.text('Request correction'), findsNothing);
    await show(card({'date': '2020-01-10'}));
    expect(find.text('Request correction'), findsNothing);
  });

  testWidgets('list of requests: only a waiting one can be changed or cancelled', (t) async {
    phone(t);
    final sent = <String>[];
    Map c(String id, String s) => {'id': id, 'date': '${key}T00:00:00.000Z', 'fromAt': at(0, 0), 'toAt': at(0, 30), 'reason': 'r $id', 'status': s, 'adminNote': null};
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: CorrectionsScreen()));
      await t.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      await t.tap(find.text('Cancel request'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Cancel request'));
      await t.pumpAndSettle();
    }, () => MockClient((r) async { sent.add('${r.method} ${r.url.path}'); return http.Response(jsonEncode(r.method == 'GET' ? [c('a', 'PENDING'), c('b', 'APPROVED')] : {'ok': true}), 200); }));
    expect(sent, contains('DELETE /api/me/corrections/a'));
  });

  testWidgets('location: told what it is for first; only "I agree" counts, and it is asked once', (t) async {
    phone(t);
    final got = <bool>[];
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => got.add(await askLocationConsent(c)), child: const Text('go')))));
    Future<void> open() async { await t.tap(find.text('go')); await t.pumpAndSettle(); }
    await open();
    expect(find.textContaining('collects location data'), findsOneWidget);
    expect(find.textContaining('even when the app is closed or not in use'), findsOneWidget);
    await t.tapAt(const Offset(5, 5)); // beside it: no answer
    await t.pumpAndSettle();
    expect(got, isEmpty);
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(await locationDisclosed(), false);
    await open();
    await t.tap(find.text('I agree'));
    await t.pumpAndSettle();
    await open();
    expect(got, [false, true, true]);
  });
}
