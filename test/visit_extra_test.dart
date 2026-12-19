import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rarevoatt/screens/day_card.dart';
import 'package:rarevoatt/screens/visits.dart';

Map visit(String id, {String status = 'APPROVED', String? extra, DateTime? from}) {
  final f = from ?? DateTime(2026, 12, 17, 14);
  return {
    'id': id, 'client': 'Client $id', 'status': status,
    'fromAt': f.toUtc().toIso8601String(), 'toAt': f.add(const Duration(hours: 2)).toUtc().toIso8601String(),
    'extraStatus': extra, 'extraTo': extra == null ? null : f.add(const Duration(hours: 4)).toUtc().toIso8601String(),
  };
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({'token': 'x'}));

  Future<List<http.Request>> open(WidgetTester t, List visits, Future<void> Function() body) async {
    t.view.physicalSize = const Size(1080, 2200);
    t.view.devicePixelRatio = 3; // a normal phone, 360 wide
    addTearDown(t.view.reset);
    final sent = <http.Request>[];
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: VisitsScreen()));
      await t.pumpAndSettle();
      await body();
    }, () => MockClient((r) async {
      sent.add(r);
      return http.Response(jsonEncode(r.method == 'GET' ? visits : {'ok': true}), 200);
    }));
    return sent;
  }

  testWidgets('extra time is asked for from the visit history', (t) async {
    final sent = await open(t, [visit('a')], () async {
      await t.tap(find.text('Add extra time'));
      await t.pumpAndSettle();
      expect(find.textContaining('Approved until 04:00 PM'), findsOneWidget);
      await t.tap(find.text('When did the visit really end?'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK')); // starts at one hour after the approved end
      await t.pumpAndSettle();
      expect(find.text('Extra time: 1h'), findsOneWidget);
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
    });
    final post = sent.singleWhere((r) => r.method == 'POST');
    expect(post.url.path, '/api/me/visits/a/extra');
    expect(jsonDecode(post.body), {'to': '17:00', 'reason': ''});
  });

  testWidgets('from the day history: the visit ran over into loss of pay', (t) async {
    t.view.physicalSize = const Size(1080, 3600);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    String at(int h) => DateTime(2026, 12, 17, h).toUtc().toIso8601String();
    Map day(Map v) => {'date': '2026-12-17', 'state': 'DONE', 'status': 'HALF_DAY', 'checkIn': at(10), 'checkOut': at(14), 'scheduled': 480, 'worked': 240, 'inShift': 240, 'lop': 240, 'remaining': 240, 'sessions': [], 'visits': [{'id': 'a', 'client': 'City Mall', 'fromAt': at(13), 'toAt': at(14), 'over': 240, 'until': at(18), 'extraStatus': null, ...v}]};
    final sent = <http.Request>[];
    var changed = 0;
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DayCard(day({}), onChanged: () => changed++)))));
      expect(find.text('The visit ran over: 4h after 02:00 PM is loss of pay.'), findsOneWidget);
      await t.tap(find.text('Ask for extra time'));
      await t.pumpAndSettle();
      expect(find.text('Ended at 6:00 PM'), findsOneWidget); // the shift end is offered
      expect(find.text('Extra time: 4h'), findsOneWidget);
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DayCard(day({'extraStatus': 'PENDING', 'extraTo': at(18)}), small: true)))));
      expect(find.text('Extra time until 06:00 PM: waiting for approval'), findsOneWidget);
      expect(find.text('Ask for extra time'), findsNothing);
    }, () => MockClient((r) async { sent.add(r); return http.Response('{}', 200); }));
    expect(sent.single.url.path, '/api/me/visits/a/extra');
    expect(jsonDecode(sent.single.body)['to'], '18:00');
    expect(changed, 1);
  });

  testWidgets('button only where extra time can be asked for; waiting request can be cancelled', (t) async {
    final sent = await open(t, [
      visit('a', extra: 'PENDING'),
      visit('b', status: 'PENDING'),
      visit('c', from: DateTime.now().add(const Duration(days: 2))),
      visit('d', extra: 'REJECTED'),
    ], () async {
      expect(t.takeException(), isNull);
      expect(find.text('Extra time until 06:00 PM: waiting for approval'), findsOneWidget);
      expect(find.text('Extra time until 06:00 PM: rejected'), findsOneWidget);
      expect(find.text('Add extra time'), findsOneWidget); // only d
      await t.tap(find.text('Cancel extra'));
      await t.pumpAndSettle();
    });
    expect(sent.singleWhere((r) => r.method == 'DELETE').url.path, '/api/me/visits/a/extra');
  });
}
