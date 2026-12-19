"""Turns this checkout into the Google Play version (run before patch_platforms.py, only in CI or a copy).

Google Play does not allow an app to install its own updates, so the updater is taken out completely, with its
permissions. patch_platforms.py reads PLAY=1 and leaves out the permissions Play allows only for other kinds of apps.
"""
import pathlib, re
p = pathlib.Path('pubspec.yaml')
s, n = re.subn(r'\n  ota_update:[^\n]*', '', p.read_text(encoding='utf-8'))
assert n == 1, 'ota_update not found in pubspec.yaml'
p.write_text(s, encoding='utf-8')
pathlib.Path('lib/services/ota.dart').write_text('''/// Google Play version: updates come from the Play Store.
const bool isPlayStore = true;

void installApk(String url, String file, {required void Function(double) progress, required void Function(String) failed}) => failed('Update the app in the Play Store.');
''', encoding='utf-8')
print('play version')
