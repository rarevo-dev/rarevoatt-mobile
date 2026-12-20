import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarevoatt/services/cleanup_native.dart';

void main() {
  test('old update files and old selfies are removed, everything else stays', () async {
    final base = await Directory.systemTemp.createTemp('rva');
    addTearDown(() => base.delete(recursive: true));
    final files = Directory('${base.path}/files'), cache = Directory('${base.path}/cache');
    Future<File> make(String path, {bool old = false}) async {
      final f = await File('${base.path}/$path').create(recursive: true);
      if (old) await f.setLastModified(DateTime.now().subtract(const Duration(days: 3)));
      return f;
    }
    final gone = [await make('files/ota_update/rarevoatt-1.25.0.apk'), await make('files/ota_update/rarevoatt-1.26.1.apk'), await make('cache/a/scaled_1.jpg', old: true)];
    final kept = [await make('files/other.db'), await make('files/photo.jpg', old: true), await make('cache/now.jpg'), await make('cache/font.ttf', old: true)];
    await clearIn(files, cache);
    for (final f in gone) { expect(f.existsSync(), false, reason: f.path); }
    for (final f in kept) { expect(f.existsSync(), true, reason: f.path); }
    await clearIn(Directory('${base.path}/none'), cache); // no folder yet: fine
  });
}
