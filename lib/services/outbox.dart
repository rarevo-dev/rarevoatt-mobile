import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'api.dart';
import 'notify.dart';

/// Attendance saved on the phone while there is no internet. Sent to the server, oldest first,
/// as soon as it can be reached: on app open, when the app comes back to the screen, every 30 s while
/// items are waiting, and when the phone arrives at or leaves the office.
///
/// Each item keeps the moment it happened; the server corrects for a wrong phone clock.
class Outbox {
  static const _key = 'outbox.v1';

  /// Number of items waiting, for banners.
  static final ValueNotifier<int> pending = ValueNotifier(0);

  /// Fires after items were sent, so screens can reload.
  static final ValueNotifier<int> synced = ValueNotifier(0);

  static Future<void>? _running;

  static Future<List<Map<String, dynamic>>> items() async {
    final p = await SharedPreferences.getInstance();
    await p.reload(); // the background geofence isolate may have written to it
    final raw = p.getString(_key);
    final list = raw == null ? <Map<String, dynamic>>[] : (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    pending.value = list.length;
    return list;
  }

  static Future<void> _save(List<Map<String, dynamic>> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(list));
    pending.value = list.length;
  }

  static Future<void> _add(Map<String, dynamic> item) async {
    final list = await items();
    list.add(item);
    await _save(list);
  }

  static Future<void> _remove(String id) async {
    final list = await items();
    list.removeWhere((x) => x['id'] == id);
    await _save(list);
  }

  /// Saves a check-in / check-out / break for later, selfie included (kept in app storage).
  static Future<void> addPunch({required String type, double? lat, double? lng, String? ssid, String? bssid, Uint8List? photo, String? method, String source = 'app', DateTime? at, String? webauthn, double? accuracy, bool mocked = false}) async {
    final id = const Uuid().v4();
    await _add({
      'id': id,
      'kind': 'punch',
      'type': type,
      'lat': lat,
      'lng': lng,
      if (ssid != null) 'ssid': ssid,
      if (bssid != null) 'bssid': bssid,
      'method': method,
      if (accuracy != null) 'acc': accuracy,
      if (mocked) 'mocked': true,
      if (photo != null) 'photo64': base64Encode(photo),
      if (webauthn != null) 'webauthn': webauthn,
      'source': source,
      'at': (at ?? DateTime.now()).toUtc().toIso8601String(),
    });
  }

  /// Saves an arrival / leaving event for later.
  static Future<void> addPresence(String stage, {required DateTime at, double? lat, double? lng}) => _add({
        'id': const Uuid().v4(),
        'kind': 'presence',
        'stage': stage,
        'lat': lat,
        'lng': lng,
        'at': at.toUtc().toIso8601String(),
      });

  /// Saves a location report after check-in (left / back at the office) for later.
  static Future<void> addZone({required DateTime at, required double lat, required double lng, double? accuracy, bool mocked = false}) => _add({
        'id': const Uuid().v4(),
        'kind': 'zone',
        if (accuracy != null) 'acc': accuracy,
        if (mocked) 'mocked': true,
        'lat': lat,
        'lng': lng,
        'at': at.toUtc().toIso8601String(),
      });

  /// Punch types waiting to be sent for today (local date), e.g. ['CHECK_IN'].
  static Future<List<String>> pendingPunchesToday() async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return (await items())
        .where((x) => x['kind'] == 'punch' && DateTime.parse(x['at']).toLocal().toIso8601String().startsWith(today))
        .map((x) => x['type'] as String)
        .toList();
  }

  /// Sends everything that is waiting. Safe to call often; runs once at a time.
  static Future<void> flush() => _running ??= _flush().whenComplete(() => _running = null);

  static Future<void> _flush() async {
    if (await Api.token() == null) return;
    var sent = 0;
    for (final it in await items()) {
      try {
        if (it['kind'] == 'punch') {
          await Api.punch(
            type: it['type'],
            lat: (it['lat'] as num?)?.toDouble(),
            lng: (it['lng'] as num?)?.toDouble(),
            ssid: it['ssid'],
            bssid: it['bssid'],
            photo: it['photo64'] == null ? null : base64Decode(it['photo64']),
            webauthn: it['webauthn'],
            method: it['method'],
            accuracy: (it['acc'] as num?)?.toDouble(),
            mocked: it['mocked'] == true,
            source: (it['source'] as String?) ?? 'app',
            clientId: it['id'], // the server ignores a repeat of the same id
            capturedAt: DateTime.parse(it['at']),
          );
        } else if (it['kind'] == 'zone') {
          await Api.zone(lat: (it['lat'] as num).toDouble(), lng: (it['lng'] as num).toDouble(), at: DateTime.parse(it['at']), offline: true, clientId: it['id'], accuracy: (it['acc'] as num?)?.toDouble(), mocked: it['mocked'] == true);
        } else {
          await Api.presence(it['stage'], at: DateTime.parse(it['at']), lat: (it['lat'] as num?)?.toDouble(), lng: (it['lng'] as num?)?.toDouble(), offline: true);
        }
        sent++;
      } on OfflineException {
        break; // still no internet: keep this and everything after it, in order
      } on ApiException catch (e) {
        if (e.status == 401 || e.status == 403) break; // logged out or password change needed: keep for later
        // 409 = already recorded (e.g. checked in from another phone): nothing lost. Any other refusal is final.
        if (it['kind'] == 'punch' && e.status != 409) {
          await Notify.show(3, 'Offline attendance not saved', '${_label(it['type'])} from ${_time(it['at'])}: ${e.message}');
        }
      } catch (e) {
        debugPrint('Outbox item failed: $e');
        break;
      }
      await _remove(it['id']);
    }
    if (sent > 0) synced.value++;
  }

  /// Removes everything (used on logout).
  static Future<void> clear() => _save([]);

  static String _label(String t) => {'CHECK_IN': 'Check-in', 'CHECK_OUT': 'Check-out', 'BREAK_START': 'Break start', 'BREAK_END': 'Break end'}[t] ?? t;
  static String _time(String iso) {
    final d = DateTime.parse(iso).toLocal();
    return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }
}
