import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme.dart';
import 'api.dart';
import 'ota.dart';
import 'platform.dart';

/// Checks the server for a newer build and shows an in-app update popup.
/// Android: downloads the APK inside the app and opens the system installer.
/// Google Play version: Google's own update popup, see tool/play/ota.dart.
/// iOS: opens the TestFlight / App Store link (Apple does not allow in-app installs).
class Updater {
  static bool _shown = false;

  /// Google Play version: the app's page in the Play Store, where "Update" is shown when there is one.
  static Future<void> openStore() async {
    final id = (await PackageInfo.fromPlatform()).packageName;
    await launchUrl(Uri.parse('https://play.google.com/store/apps/details?id=$id'), mode: LaunchMode.externalApplication);
  }

  /// [asked]: the employee tapped "Check for updates".
  static Future<void> check(BuildContext context, {bool asked = false}) async {
    if (isPlayStore) return _checkPlay(context, asked);
    if (_shown || isWeb) return; // the web app always loads the latest version
    try {
      final info = await PackageInfo.fromPlatform();
      final r = await Api.get('/app/latest', {'platform': platformName(), 'build': info.buildNumber});
      if (r['updateAvailable'] != true || r['downloadUrl'] == null || !context.mounted) return;
      _shown = true;
      await showDialog(context: context, barrierDismissible: r['mandatory'] != true, builder: (_) => _UpdateDialog(r: r, current: info.version));
    } catch (_) {}
  }

  static Future<void> _checkPlay(BuildContext context, bool asked) async {
    if (_shown && !asked) return;
    _shown = true;
    var mandatory = false;
    try {
      final build = (await PackageInfo.fromPlatform()).buildNumber;
      mandatory = (await Api.get('/app/latest', {'platform': platformName(), 'build': build}))['mandatory'] == true;
    } catch (_) {}
    if (!context.mounted) return;
    if (!await storeUpdate(context, mandatory: mandatory) && asked) await openStore();
  }
}

class _UpdateDialog extends StatefulWidget {
  final Map r;
  final String current;
  const _UpdateDialog({required this.r, required this.current});
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? progress;
  String? error;

  Future<void> start() async {
    final url = widget.r['downloadUrl'] as String;
    if (platformName() == 'IOS') {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      return;
    }
    setState(() { progress = 0; error = null; });
    try {
      installApk(url, 'rarevoatt-${widget.r['version']}.apk',
          progress: (v) { if (mounted) setState(() => progress = v); },
          failed: (m) { if (mounted) setState(() { progress = null; error = m; }); });
    } catch (e) {
      setState(() { progress = null; error = 'Update failed: $e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mandatory = widget.r['mandatory'] == true;
    return PopScope(
      canPop: !mandatory,
      child: AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: r6),
        title: const Text('Update available', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Version ${widget.r['version']} is ready (you have ${widget.current}).', style: const TextStyle(color: C.muted)),
          if ((widget.r['notes'] ?? '').toString().isNotEmpty) ...[const SizedBox(height: 10), Text(widget.r['notes'])],
          if (progress != null) ...[
            const SizedBox(height: 16),
            ClipRRect(borderRadius: r6, child: LinearProgressIndicator(value: progress, minHeight: 6, color: C.primary, backgroundColor: C.light)),
            const SizedBox(height: 6),
            Text(progress! >= 1 ? 'Opening installer…' : 'Downloading ${(progress! * 100).round()}%', style: const TextStyle(fontSize: 12, color: C.muted)),
          ],
          if (error != null) ...[const SizedBox(height: 10), Text(error!, style: const TextStyle(color: C.danger, fontSize: 13))],
        ]),
        actions: [
          if (!mandatory && progress == null) TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
          if (progress == null) FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(110, 40)), onPressed: start, child: Text(platformName() == 'IOS' ? 'Open' : 'Update now')),
        ],
      ),
    );
  }
}
