import 'dart:math' as math;

/// Office area check, the same as the server's (common/zone.ts): a circle, or a rectangle drawn on the building
/// (metres from the centre to each side, turned by rotationDeg). Returns metres outside the area (0 = inside).
double outsideBy(Map office, double lat, double lng) {
  final cLat = (office['latitude'] as num).toDouble(), cLng = (office['longitude'] as num).toDouble();
  final y = (lat - cLat) * 111320;
  final x = (lng - cLng) * 111320 * math.cos(cLat * math.pi / 180);
  if (office['shape'] == 'SQUARE' && office['northM'] != null) {
    final r = -((office['rotationDeg'] as num?)?.toDouble() ?? 0) * math.pi / 180;
    final px = x * math.cos(r) - y * math.sin(r), py = x * math.sin(r) + y * math.cos(r);
    final n = (office['northM'] as num).toDouble(), s = (office['southM'] as num).toDouble();
    final e = (office['eastM'] as num).toDouble(), w = (office['westM'] as num).toDouble();
    final dx = px > e ? px - e : px < -w ? -w - px : 0.0;
    final dy = py > n ? py - n : py < -s ? -s - py : 0.0;
    return math.sqrt(dx * dx + dy * dy);
  }
  final d = math.sqrt(x * x + y * y);
  return math.max(0, d - ((office['radiusM'] as num?)?.toDouble() ?? 150));
}

/// What one GPS fix says about the office area, same limits as the server: inside = within 15 m, left = more than 30 m
/// out. Null = can't tell: between the two, or outside by less than the fix's own error ([accuracyM]), as happens indoors.
bool? insideOffice(Map office, double lat, double lng, double accuracyM) {
  final out = outsideBy(office, lat, lng);
  if (out <= 15) return true;
  if (out <= 30 || (accuracyM > 50 && out <= accuracyM)) return null;
  return false;
}

bool hasZone(Map? office) => office != null && office['latitude'] != null && office['longitude'] != null;
