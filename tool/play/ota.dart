import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';

/// Google Play version of lib/services/ota.dart (put in its place by tool/play_build.py): updates come from the Play
/// Store, with Google's own update popup inside the app.
const bool isPlayStore = true;

void installApk(String url, String file, {required void Function(double) progress, required void Function(String) failed}) => failed('Update the app in the Play Store.');

/// Asks Google Play for a newer version and shows its update popup. [mandatory]: the admin marked a newer version as
/// needed, so the app waits for the update. False = nothing to show (no update, or not installed from the Play Store).
Future<bool> storeUpdate(BuildContext context, {required bool mandatory}) async {
  AppUpdateInfo i;
  try {
    i = await InAppUpdate.checkForUpdate();
  } catch (_) {
    return false; // not from the Play Store, no Play Store on this phone, or no internet
  }
  if (!context.mounted) return false;
  if (i.installStatus == InstallStatus.downloaded) { // downloaded last time, not installed yet
    await _restart(context);
    return true;
  }
  final running = i.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress;
  if (!running && i.updateAvailability != UpdateAvailability.updateAvailable) return false;
  try {
    if ((mandatory || running) && i.immediateUpdateAllowed) {
      // Full screen: Google downloads, installs and opens the app again.
      while (await InAppUpdate.performImmediateUpdate() == AppUpdateResult.userDeniedUpdate) {
        if (!mandatory || !context.mounted) return true;
        await _needed(context);
        if (!context.mounted) return true;
        await InAppUpdate.checkForUpdate(); // Google wants a fresh check before asking again
      }
      return true;
    }
    if (!i.flexibleUpdateAllowed) return false;
    // Downloads while the employee goes on working; this returns when the download is done.
    if (await InAppUpdate.startFlexibleUpdate() == AppUpdateResult.success && context.mounted) await _restart(context);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _needed(BuildContext context) => showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Update needed'),
          content: const Text('Please update RarevoAtt to go on. Your check-in stays as it is.'),
          actions: [FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(110, 40)), onPressed: () => Navigator.pop(c), child: const Text('Update'))],
        ),
      ),
    );

Future<void> _restart(BuildContext context) async {
  final now = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Update is ready'),
      content: const Text('The app closes for a moment and opens again with the new version. Your check-in stays as it is.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Later')), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(110, 40)), onPressed: () => Navigator.pop(c, true), child: const Text('Restart now'))],
    ),
  );
  if (now == true) await InAppUpdate.completeFlexibleUpdate();
}
