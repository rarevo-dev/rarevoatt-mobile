import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'net_errors.dart';

/// Backend base URL, set at build time: --dart-define=API_URL=https://att.example.com
/// The web app is served from the same site as the API, so it uses that site by default.
const _apiUrl = String.fromEnvironment('API_URL', defaultValue: '');
String get apiUrl => _apiUrl.isNotEmpty ? _apiUrl : kIsWeb ? Uri.base.origin : 'http://10.0.2.2:4000';

class ApiException implements Exception {
  final int status;
  final String message;
  final Map body; // full error body, e.g. code DEVICE_LOCKED with activeDevice
  ApiException(this.status, this.message, [this.body = const {}]);
  String? get code => body['code'] as String?;
  @override
  String toString() => message;
}

/// The server could not be reached (no internet, timeout, server down). Safe to retry later.
class OfflineException implements Exception {
  @override
  String toString() => 'No internet connection';
}

class Api {
  static const _storage = FlutterSecureStorage();

  /// Set when the server ends this device's session (logged out by an admin or on another request).
  static final ValueNotifier<String?> loggedOut = ValueNotifier(null);
  static String? _token;

  static Future<String?> token() async => _token ??= await _storage.read(key: 'token');
  static Future<void> setToken(String? t) async {
    _token = t;
    t == null ? await _storage.delete(key: 'token') : await _storage.write(key: 'token', value: t);
  }

  static Future<String> deviceId() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('deviceId') ?? (await p.setString('deviceId', const Uuid().v4()).then((_) => p.getString('deviceId')!));
  }

  static Uri _u(String path, [Map<String, String>? q]) => Uri.parse('$apiUrl/api$path').replace(queryParameters: q);

  static Future<Map<String, String>> _headers({bool json = true}) async {
    final t = await token();
    return {if (json) 'Content-Type': 'application/json', if (t != null) 'Authorization': 'Bearer $t'};
  }

  static dynamic _handle(http.Response r) {
    if (r.statusCode >= 502 && r.statusCode <= 504) throw OfflineException(); // proxy up, server restarting
    final body = r.body.isEmpty ? null : (() { try { return jsonDecode(r.body); } catch (_) { return null; } })();
    if (r.statusCode >= 400) {
      final m = body is Map ? body['message'] : null;
      if (r.statusCode == 401 && m == 'DEVICE_LOGGED_OUT') {
        loggedOut.value = 'You were logged out on this device by your admin or because your ID was logged in elsewhere.';
      }
      throw ApiException(r.statusCode, m is List ? m.join(', ') : (m?.toString() ?? 'Something went wrong'), body is Map ? body : const {});
    }
    return body;
  }

  /// Runs a request, turning every "could not reach the server" failure into [OfflineException].
  static Future<T> _net<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on TimeoutException {
      throw OfflineException();
    } on http.ClientException {
      throw OfflineException();
    } catch (e) {
      if (isPlatformNetworkError(e)) throw OfflineException();
      rethrow;
    }
  }

  static Future<dynamic> get(String path, [Map<String, String>? q]) async =>
      _handle(await _net(() async => http.get(_u(path, q), headers: await _headers()).timeout(const Duration(seconds: 20))));

  static Future<dynamic> post(String path, [Object? body]) async =>
      _handle(await _net(() async => http.post(_u(path), headers: await _headers(), body: jsonEncode(body ?? {})).timeout(const Duration(seconds: 20))));

  static Future<dynamic> put(String path, [Object? body]) async =>
      _handle(await _net(() async => http.put(_u(path), headers: await _headers(), body: jsonEncode(body ?? {})).timeout(const Duration(seconds: 20))));

  static Future<dynamic> delete(String path) async =>
      _handle(await _net(() async => http.delete(_u(path), headers: await _headers()).timeout(const Duration(seconds: 20))));

  /// GET that remembers the last good answer, so screens still show data without internet.
  /// Returns (data, fromCache).
  static Future<(dynamic, bool)> getCached(String path) async {
    final p = await SharedPreferences.getInstance();
    try {
      final d = await get(path);
      await p.setString('cache:$path', jsonEncode(d));
      return (d, false);
    } on OfflineException {
      final c = p.getString('cache:$path');
      if (c == null) rethrow;
      return (jsonDecode(c), true);
    }
  }

  static Future<void> clearCache() async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where((k) => k.startsWith('cache:')).toList()) {
      await p.remove(k);
    }
  }

  /// Multipart attendance punch with an optional selfie.
  /// [capturedAt] is set when the punch was made without internet and is being sent later.
  static Future<dynamic> punch({
    required String type,
    double? lat,
    double? lng,
    Uint8List? photo,
    String source = 'app',
    String? ssid,
    String? bssid,
    String? method,
    String? clientId,
    DateTime? capturedAt,
    String? webauthn,
    double? accuracy,
    bool mocked = false,
  }) =>
      _net(() async {
        final req = http.MultipartRequest('POST', _u('/me/attendance/punch'))
          ..headers.addAll(await _headers(json: false))
          ..fields.addAll({
            'type': type,
            if (lat != null) 'latitude': '$lat',
            if (lng != null) 'longitude': '$lng',
            if (ssid != null) 'ssid': ssid,
            if (bssid != null) 'bssid': bssid,
            if (accuracy != null) 'accuracyM': '$accuracy',
            if (mocked) 'mocked': 'true',
            'source': source,
            'clientId': clientId ?? const Uuid().v4(),
            if (method != null) 'method': method,
            if (webauthn != null) 'webauthn': webauthn,
            if (capturedAt != null) ...{
              'offline': 'true',
              'capturedAt': capturedAt.toUtc().toIso8601String(),
              'deviceNow': DateTime.now().toUtc().toIso8601String(),
            },
          });
        if (photo != null) req.files.add(http.MultipartFile.fromBytes('photo', photo, filename: 'selfie.jpg', contentType: MediaType('image', 'jpeg')));
        final res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 60)));
        return _handle(res);
      });

  /// After check-in: where the phone is. The server turns leaving / coming back into breaks, check-out and extra hours.
  /// Returns e.g. {action: break_start | break_end | checked_out | extra_start | extra_end | none}.
  /// Without [lat] / [lng]: no GPS fix indoors, only the office WiFi says where the phone is.
  static Future<dynamic> zone({double? lat, double? lng, DateTime? at, bool offline = false, String? clientId, String? bssid, double? accuracy, bool mocked = false}) => post('/me/attendance/zone', {
        if (accuracy != null) 'accuracyM': accuracy,
        if (mocked) 'mocked': true, // a fake-location app is on
        if (lat != null && lng != null) ...{'latitude': lat, 'longitude': lng} else 'wifiOnly': true,
        'at': (at ?? DateTime.now()).toUtc().toIso8601String(),
        'deviceNow': DateTime.now().toUtc().toIso8601String(),
        'clientId': clientId ?? const Uuid().v4(),
        if (offline) 'offline': true,
        if (bssid != null) 'bssid': bssid, // office WiFi router: the server keeps the phone "inside" while on it
      });

  /// Confirms "you are back" after an automatic check-in on return.
  static Future<dynamic> verifyReturn({Uint8List? photo, String? webauthn}) => _net(() async {
        final req = http.MultipartRequest('POST', _u('/me/attendance/verify-return'))
          ..headers.addAll(await _headers(json: false))
          ..fields.addAll({if (photo == null) 'method': 'biometric', if (webauthn != null) 'webauthn': webauthn});
        if (photo != null) req.files.add(http.MultipartFile.fromBytes('photo', photo, filename: 'selfie.jpg', contentType: MediaType('image', 'jpeg')));
        return _handle(await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 60))));
      });

  /// Location is off (GPS_OFF) or not allowed all the time (PERMISSION): the admin sees it.
  static Future<dynamic> locationProblem(String issue) => post('/me/attendance/location-problem', {'issue': issue});

  /// Tells the server where the employee is before check-in: ARRIVED, VERIFYING, CANCELLED or LEFT.
  static Future<dynamic> presence(String stage, {DateTime? at, double? lat, double? lng, String? method, bool offline = false}) => post('/me/attendance/presence', {
        'stage': stage,
        'at': (at ?? DateTime.now()).toUtc().toIso8601String(),
        'deviceNow': DateTime.now().toUtc().toIso8601String(),
        if (lat != null) 'latitude': lat,
        if (lng != null) 'longitude': lng,
        if (method != null) 'method': method,
        if (offline) 'offline': true,
      });
}
