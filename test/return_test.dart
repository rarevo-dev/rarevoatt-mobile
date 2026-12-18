import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rarevoatt/screens/attendance.dart';
import 'package:rarevoatt/services/day_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('sessions of the day, and asking to confirm an automatic return', (t) async {
    FlutterSecureStorage.setMockInitialValues({'token': 'x'});
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1080, 6000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    String at(int h, [int m = 0]) => DateTime(2026, 12, 21, h, m).toUtc().toIso8601String();
    Map s(String type, int a, int? b, {String? verify}) => {'type': type, 'in': at(a), 'out': b == null ? null : at(b), 'minutes': ((b ?? 18) - a) * 60, 'status': b == null ? 'OPEN' : 'CLOSED', 'verify': verify, 'automatic': true};
    final today = {
      'record': {'date': '${DateTime.now().toIso8601String().substring(0, 10)}T00:00:00.000Z', 'checkIn': at(10), 'checkOut': null, 'status': 'WORKING', 'events': []},
      'sessions': [s('NORMAL', 10, 12, verify: 'VERIFIED'), s('VISIT', 12, 14), s('NORMAL', 14, null, verify: 'UNVERIFIED')],
      'returnToConfirm': at(14), 'overtime': {'minutes': 60, 'status': 'PENDING'}, 'rules': {'minWorkMinutes': 480},
      'office': {'name': 'Office', 'latitude': 17.4, 'longitude': 78.4, 'radiusM': 100}, 'shift': {'startTime': '10:00', 'endTime': '18:00'},
    };
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: AttendanceScreen(onChanged: () {})));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('You came back at 02:00 PM'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);
      expect(find.text('Client visit'), findsWidgets);
      expect(find.text('Working · not confirmed'), findsOneWidget);
      expect(find.textContaining('waiting for approval'), findsOneWidget);
    }, () => MockClient((r) async => http.Response(jsonEncode(today), 200)));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  test('hours after midnight of a night shift belong to the day it started', () {
    final night = {'startTime': '22:00', 'endTime': '06:00'}, day = {'startTime': '10:00', 'endTime': '18:00'};
    expect(DayState.workKey(DateTime(2026, 12, 22, 2), night), '2026-12-21');
    expect(DayState.workKey(DateTime(2026, 12, 22, 21), night), '2026-12-22');
    expect(DayState.workKey(DateTime(2026, 12, 22, 2), day), '2026-12-22');
  });
}
