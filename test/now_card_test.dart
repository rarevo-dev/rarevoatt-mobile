import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarevoatt/screens/widgets.dart';

void main() {
  testWidgets('where they are now: client visit, waiting, out after it, back in the office', (t) async {
    t.view.physicalSize = const Size(1080, 1800);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final from = DateTime.now().subtract(const Duration(minutes: 80)), until = DateTime.now().add(const Duration(hours: 2));
    var loads = 0, asked = 0;
    Future<void> show(Map n, {Map? day}) => t.pumpWidget(MaterialApp(home: Scaffold(body: NowCard({'since': from.toUtc().toIso8601String(), 'until': until.toUtc().toIso8601String(), 'client': null, 'after': null, 'visitNow': null, ...n}, day: day, onRefresh: () => loads++, onVisit: () => asked++))));
    await show({'state': 'VISIT', 'client': 'City Mall'}, day: {'workMinutes': 260, 'visitMinutes': 80});
    expect(find.text('At client: City Mall'), findsOneWidget);
    expect(find.text('1h 20m'), findsOneWidget);
    expect(find.text('Today: office 3h  ·  client visit 1h 20m'), findsOneWidget);
    expect(find.textContaining('No check-out needed'), findsOneWidget);
    await t.pump(const Duration(minutes: 1));
    expect(loads, 1);
    await show({'state': 'VISIT_WAITING', 'client': 'City Mall'});
    expect(find.textContaining('once your admin approves'), findsOneWidget);
    await show({'state': 'OUT', 'after': 'City Mall'});
    expect(find.textContaining('Your visit to City Mall is over'), findsOneWidget);
    await show({'state': 'OUT'});
    await t.tap(find.text('Ask for a client visit'));
    expect(asked, 1);
    await show({'state': 'OFFICE', 'visitNow': 'City Mall'});
    expect(find.textContaining('starts by itself when you leave'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
