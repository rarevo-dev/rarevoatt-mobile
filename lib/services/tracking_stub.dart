/// Web app: no background tracking (the browser can't run it); the server closes the day at the shift end.
class Tracking {
  static bool get running => false;
  static Future<void> sync() async {}
  static Future<void> stop() async {}
}
