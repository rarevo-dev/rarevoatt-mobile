import 'package:flutter_test/flutter_test.dart';
import 'package:rarevoatt/services/day_state.dart';
import 'package:rarevoatt/services/zone.dart';

void main() {
  const circle = {'latitude': 17.4, 'longitude': 78.4, 'radiusM': 100};
  const box = {'latitude': 17.4, 'longitude': 78.4, 'radiusM': 150, 'shape': 'SQUARE', 'northM': 20, 'southM': 20, 'eastM': 40, 'westM': 40, 'rotationDeg': 0};
  double north(double m) => 17.4 + m / 111320;

  test('circle: inside, at the edge, left', () {
    expect(insideOffice(circle, north(90), 78.4, 10), true);
    expect(insideOffice(circle, north(110), 78.4, 10), true); // GPS drift at the edge
    expect(insideOffice(circle, north(125), 78.4, 10), null);
    expect(insideOffice(circle, north(140), 78.4, 10), false);
  });

  test('drawn office boundary is used, not the circle around it', () {
    expect(insideOffice(box, north(30), 78.4, 10), true);
    expect(insideOffice(box, north(60), 78.4, 10), false); // inside the 150 m circle, outside the drawn area
  });

  test('a bad fix does not count as leaving', () {
    expect(insideOffice(circle, north(180), 78.4, 120), null); // 80 m out, but the fix is only good to 120 m
    expect(insideOffice(circle, north(600), 78.4, 120), false); // far away: left, even with a rough fix
  });

  test('a missed arrival is looked for only before check-in, around working hours', () {
    DayState st({bool checkedIn = false, String start = '10:00', String end = '18:00'}) =>
        DayState(circle, {'startTime': start, 'endTime': end, 'weeklyOffDays': [0]}, checkedIn, false);
    final fri = DateTime(2026, 12, 18);
    DateTime at(int h, [int m = 0]) => DateTime(fri.year, fri.month, fri.day, h, m);
    expect(st().mayArrive(at(7, 59)), false);
    expect(st().mayArrive(at(8)), true);
    expect(st().mayArrive(at(17, 59)), true);
    expect(st().mayArrive(at(18)), false);
    expect(st(checkedIn: true).mayArrive(at(10)), false);
    expect(st().mayArrive(DateTime(2026, 12, 20, 10)), false); // Sunday
    expect(st(start: '22:00', end: '06:00').mayArrive(at(21)), true); // night shift
  });
}
