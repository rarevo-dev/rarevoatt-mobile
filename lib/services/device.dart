import 'package:device_info_plus/device_info_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'api.dart';
import 'consent.dart';
import 'platform.dart';
import 'web_bridge.dart';

/// What the server records about this phone/browser at login and logout (shown to admins).
class Device {
  static Map<String, dynamic>? _info;

  static Future<Map<String, dynamic>> info() async {
    if (_info != null) return _info!;
    String? model, os;
    try {
      final d = DeviceInfoPlugin();
      if (isWeb) {
        final w = await d.webBrowserInfo;
        final ua = WebBridge.userAgent;
        final browser = w.browserName.name == 'unknown' ? 'Browser' : '${w.browserName.name[0].toUpperCase()}${w.browserName.name.substring(1)}';
        final ios = RegExp(r'OS (\d+)[_.](\d+)').firstMatch(ua);
        model = WebBridge.isIOS ? (ua.contains('iPad') ? 'iPad $browser' : 'iPhone $browser') : ua.contains('Android') ? 'Android $browser' : '$browser on ${w.platform ?? 'computer'}';
        os = ios != null && WebBridge.isIOS ? 'iOS ${ios[1]}.${ios[2]}' : null;
        if (WebBridge.isStandalone) model = '$model (installed)';
      } else {
        final a = await d.androidInfo;
        model = '${a.manufacturer[0].toUpperCase()}${a.manufacturer.substring(1)} ${a.model}';
        os = 'Android ${a.version.release}';
      }
    } catch (_) {}
    String? version;
    try {
      final p = await PackageInfo.fromPlatform();
      version = '${p.version}+${p.buildNumber}';
    } catch (_) {}
    return _info = {
      'deviceId': await Api.deviceId(),
      'platform': platformName(),
      if (model != null) 'model': model,
      if (os != null) 'os': os,
      if (version != null) 'appVersion': version,
      if (isWeb) 'userAgent': WebBridge.userAgent,
    };
  }

  /// Device details plus the current location, if it can be read within a few seconds.
  static Future<Map<String, dynamic>> withLocation() async {
    final m = {...await info()};
    try {
      if (await Geolocator.isLocationServiceEnabled()) {
        var p = await Geolocator.checkPermission();
        if (p == LocationPermission.denied && await locationDisclosed()) p = await Geolocator.requestPermission();
        if (p == LocationPermission.always || p == LocationPermission.whileInUse) {
          final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
          m['latitude'] = pos.latitude;
          m['longitude'] = pos.longitude;
        }
      }
    } catch (_) {}
    return m;
  }
}
