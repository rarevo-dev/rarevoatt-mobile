#!/usr/bin/env bash
# Installs the APK on the emulator, opens it, and fails if the app crashes or closes.
set -u
APK="$1"; PKG=com.rarevo.rarevoatt
adb install -r "$APK" || exit 1
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 25
adb logcat -d > logcat.txt
if grep -q "FATAL EXCEPTION" logcat.txt || ! adb shell pidof $PKG >/dev/null; then
  echo "::error::App crashed or closed on launch"
  grep -A40 "FATAL EXCEPTION" logcat.txt | head -60
  grep -iE "flutter|E/AndroidRuntime" logcat.txt | tail -40
  exit 1
fi
adb shell screencap -p /sdcard/s.png && adb pull /sdcard/s.png screenshot.png >/dev/null
echo "App launched and is still running."
