import 'package:flutter/widgets.dart';
import 'package:ota_update/ota_update.dart';

/// True in the Google Play version. tool/play_build.py puts tool/play/ota.dart in place of this file there: Google does not allow an app from the
/// Play Store to install its own updates.
const bool isPlayStore = false;

/// Google's update popup, only in the Google Play version.
Future<bool> storeUpdate(BuildContext context, {required bool mandatory}) async => false;

/// Downloads the APK and opens the system installer. [progress] 0 to 1; [failed] gets the text for the employee.
void installApk(String url, String file, {required void Function(double) progress, required void Function(String) failed}) {
  OtaUpdate().execute(url, destinationFilename: file).listen((e) {
    switch (e.status) {
      case OtaStatus.DOWNLOADING:
        progress((double.tryParse(e.value ?? '') ?? 0) / 100);
      case OtaStatus.INSTALLING:
        progress(1);
      case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
        failed('Allow "Install unknown apps" for RarevoAtt in Settings, then try again.');
      default:
        if (e.status.toString().contains('ERROR')) failed('Update failed. Please try again.');
    }
  });
}
