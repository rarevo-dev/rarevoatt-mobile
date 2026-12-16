import 'package:network_info_plus/network_info_plus.dart';
import 'api.dart';
import 'platform.dart';

/// Office WiFi: being on it counts as being at the office, so GPS is not needed then (GPS still works too).
/// Android reads the router ID (needs location permission). The web app cannot read WiFi: the server checks the internet IP instead.
class OfficeWifi {
  /// WiFi name and router ID, or nulls if not on WiFi / not readable (web, permission off).
  static Future<({String? ssid, String? bssid})> read() async {
    if (isWeb) return (ssid: null, bssid: null);
    try {
      final info = NetworkInfo();
      final ssid = (await info.getWifiName())?.replaceAll('"', '');
      final bssid = await info.getWifiBSSID();
      return (ssid: ssid == '<unknown ssid>' ? null : ssid, bssid: bssid == '02:00:00:00:00:00' ? null : bssid);
    } catch (_) {
      return (ssid: null, bssid: null);
    }
  }

  /// Asks the server whether this phone is on the office WiFi now. False when offline or no WiFi is set up.
  /// The GPS position lets the server remember the network for the admin when the phone is inside the office area.
  static Future<bool> atOffice({String? ssid, String? bssid, double? lat, double? lng}) async {
    try {
      final r = await Api.get('/me/attendance/wifi', {
        if (ssid != null) 'ssid': ssid,
        if (bssid != null) 'bssid': bssid,
        if (lat != null) 'latitude': '$lat',
        if (lng != null) 'longitude': '$lng',
      });
      return r['match'] != null;
    } catch (_) {
      return false;
    }
  }
}
