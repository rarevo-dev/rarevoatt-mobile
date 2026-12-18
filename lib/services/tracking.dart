// Android foreground tracking while checked in; nothing on the web app.
export 'tracking_stub.dart' if (dart.library.io) 'tracking_native.dart';
