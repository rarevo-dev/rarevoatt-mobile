"""Turns this checkout into the Google Play version (run before patch_platforms.py, only in CI or a copy).

Google Play does not allow an app to install its own updates, so the updater is taken out completely, with its
permissions, and Google's update popup is put in its place (tool/play/ota.dart). patch_platforms.py reads PLAY=1 and
leaves out the permissions Play allows only for other kinds of apps.
"""
import pathlib, re, shutil
p = pathlib.Path('pubspec.yaml')
s, n = re.subn(r'\n  ota_update:[^\n]*', '\n  in_app_update: ^5.0.0', p.read_text(encoding='utf-8'))
assert n == 1, 'ota_update not found in pubspec.yaml'
p.write_text(s, encoding='utf-8')
shutil.copy('tool/play/ota.dart', 'lib/services/ota.dart')
print('play version')
