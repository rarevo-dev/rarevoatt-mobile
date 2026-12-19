import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rarevoatt/screens/profile.dart';
import 'package:rarevoatt/screens/visits.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'token': 'x'});
    SharedPreferences.setMockInitialValues({'cache:/me/attendance/today': jsonEncode({'shift': {'startTime': '10:00', 'endTime': '18:00', 'minWorkMinutes': 480}})});
  });

  Future<List<http.Request>> run(WidgetTester t, Widget w, Object? Function(String path) answer, Future<void> Function() body) async {
    t.view.physicalSize = const Size(1080, 3600);
    t.view.devicePixelRatio = 3; // a normal phone, 360 wide
    addTearDown(t.view.reset);
    final sent = <http.Request>[];
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: w));
      await t.pumpAndSettle();
      await body();
      expect(t.takeException(), isNull);
    }, () => MockClient((r) async {
      if (r.method != 'GET') sent.add(r);
      return http.Response(jsonEncode(answer(r.url.path)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    return sent;
  }

  testWidgets('a leave request with two parts is changed as one; the form starts with what was asked', (t) async {
    Map row(String id, String d, Map more) => {'id': id, 'kind': 'LEAVE', 'groupId': 'g', 'status': 'PENDING', 'leaveTypeId': 't', 'leaveType': {'name': 'Casual'}, 'fromDate': d, 'toDate': d, 'dates': [d], 'reason': 'Exam', 'half': null, 'changedAt': null, ...more};
    final rows = [
      row('a', '2026-12-21T00:00:00.000Z', {'changedAt': '2026-12-18T00:00:00Z', 'changedBy': 'admin', 'changedFrom': '19 Dec'}),
      row('b', '2026-12-22T00:00:00.000Z', {'half': 'HOURS', 'leaveFrom': '10:00', 'leaveTo': '12:00'}),
      row('c', '2026-12-10T00:00:00.000Z', {'groupId': null, 'status': 'REJECTED'}),
    ];
    final sent = await run(t, const LeaveScreen(), (p) => p.endsWith('/requests') ? rows : p.endsWith('/types') ? [{'id': 't', 'name': 'Casual'}] : p.endsWith('/preview') ? {'paid': 0.75, 'lop': 0, 'lopDates': [], 'skipped': 0} : null, () async {
      expect(find.text('Changed by your admin. It was 19 Dec'), findsOneWidget);
      expect(find.text('Edit'), findsNWidgets(2)); // not on the rejected one
      await t.tap(find.text('Edit').first);
      await t.pumpAndSettle();
      expect(find.text('Change leave request'), findsOneWidget);
      expect(find.text('Total: 1.25 days of leave (10h)'), findsOneWidget);
      await t.tap(find.text('Morning').at(1)); // the first date becomes a half day
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save changes'));
      await t.pumpAndSettle();
      expect(find.text('Changes sent to your admin'), findsOneWidget);
    });
    expect(jsonDecode(sent.first.body)['id'], 'a');
    final put = sent.singleWhere((r) => r.method == 'PUT'), b = jsonDecode(put.body);
    expect(put.url.path, '/api/leave/requests/a');
    expect(b['parts'], {'2026-12-21': 'FIRST', '2026-12-22': '10:00-12:00'});
    expect(b['reason'], 'Exam');
  });

  testWidgets('client visits: edit and cancel until it starts, change waiting extra time', (t) async {
    Map v(String id, String status, DateTime from, [Map more = const {}]) => {'id': id, 'client': 'Client $id', 'purpose': 'Demo', 'status': status, 'fromAt': from.toUtc().toIso8601String(), 'toAt': from.add(const Duration(hours: 2)).toUtc().toIso8601String(), ...more};
    final now = DateTime.now(), old = DateTime(now.year, now.month, now.day - 20, 14), soon = DateTime(now.year, now.month, now.day + 2, 11);
    final list = [
      v('a', 'PENDING', old, {'changedAt': 'x', 'changedBy': 'employee', 'changedFrom': '1 Dec, 1:00 pm – 2:00 pm'}),
      v('b', 'APPROVED', soon),
      v('c', 'APPROVED', old, {'extraStatus': 'PENDING', 'extraTo': old.add(const Duration(hours: 4)).toUtc().toIso8601String(), 'extraReason': 'Long talk'}),
      v('d', 'CANCELLED', old),
    ];
    final sent = await run(t, const VisitsScreen(), (p) => p.endsWith('/visits') ? list : {'ok': true}, () async {
      expect(find.text('Edit'), findsNWidgets(2)); // a and b
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.textContaining('Changed by you. It was 1 Dec'), findsOneWidget);
      await t.tap(find.text('Edit').first); // 20 days ago: the form still opens
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Client name / place'), 'New place');
      await t.tap(find.text('Save changes'));
      await t.pumpAndSettle();
      await t.tap(find.text('Edit').at(1));
      await t.pumpAndSettle();
      expect(find.textContaining('approve it again'), findsOneWidget);
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      await t.tap(find.text('Edit extra'));
      await t.pumpAndSettle();
      expect(find.text('Ended at 6:00 PM'), findsOneWidget);
      expect(find.text('Long talk'), findsOneWidget);
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel').at(1));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel visit'));
      await t.pumpAndSettle();
    });
    expect(sent.map((r) => '${r.method} ${r.url.path}'), ['PUT /api/me/visits/a', 'POST /api/me/visits/c/extra', 'DELETE /api/me/visits/b']);
    final b = jsonDecode(sent.first.body);
    expect([b['from'], b['to'], b['client'], b['purpose']], ['14:00', '16:00', 'New place', 'Demo']);
  });
}
