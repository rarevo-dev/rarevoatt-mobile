import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Frees the phone's storage when the app opens: install files of earlier updates (about 65 MB each, until 1.26.1 they
/// were never deleted) and selfies that were left in the cache. Attendance waiting to be sent is stored elsewhere.
Future<void> clearOldFiles() async {
  if (!Platform.isAndroid) return;
  try {
    await clearIn(await getApplicationSupportDirectory(), await getTemporaryDirectory());
  } catch (e) {
    debugPrint('Cleanup failed: $e');
  }
}

/// [files]: the app's own folder; the updater saves its APK files in ota_update. [cache]: where the camera saves photos.
@visibleForTesting
Future<void> clearIn(Directory files, Directory cache) async {
  Future<void> remove(Directory d, bool Function(File) old) async {
    if (!await d.exists()) return;
    await for (final f in d.list(recursive: true, followLinks: false)) {
      if (f is File && old(f)) await deleteFile(f.path);
    }
  }
  await remove(Directory('${files.path}/ota_update'), (f) => f.path.endsWith('.apk'));
  final yesterday = DateTime.now().subtract(const Duration(days: 1)); // not one that is being used right now
  await remove(cache, (f) => RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(f.path) && f.lastModifiedSync().isBefore(yesterday));
}

Future<void> deleteFile(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}
