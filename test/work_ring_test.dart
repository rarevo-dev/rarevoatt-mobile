import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarevoatt/screens/widgets.dart';

Map today(int worked, {int late = 0, bool cover = true}) => {
      'day': {'workMinutes': worked, 'targetMinutes': 480},
      'record': {'lateMinutes': late},
      'rules': {'minWorkMinutes': 480, 'lateCoverEvening': cover},
    };

void main() {
  Future<void> show(WidgetTester t, Map data) => t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 300, child: WorkRing.of(data)))));

  testWidgets('full day with one extra hour shows 8/8 +1h', (t) async {
    await show(t, today(540));
    expect(find.text('8/8'), findsOneWidget);
    expect(find.text('+1h'), findsNWidgets(2)); // circle and list
    expect(find.text('Late'), findsNothing);
  });

  testWidgets('late day: hours left for a full Present, then made up', (t) async {
    await show(t, today(390, late: 60));
    expect(find.text('6:30/8'), findsOneWidget);
    expect(find.text('Work 1h 30m more before 12 am for full Present'), findsOneWidget);
    await show(t, today(480, late: 60));
    expect(find.text('8/8'), findsOneWidget);
    expect(find.text('Late time made up: full Present'), findsOneWidget);
  });

  testWidgets('late cannot be made up when the company setting is off', (t) async {
    await show(t, today(480, late: 60, cover: false));
    expect(find.textContaining('full Present'), findsNothing);
  });

  testWidgets('before check-in shows 0 of the needed hours', (t) async {
    await show(t, {'day': null, 'record': null, 'rules': {'minWorkMinutes': 480}});
    expect(find.text('0/8'), findsOneWidget);
    expect(WorkRing.of(null), isNull);
  });
}
