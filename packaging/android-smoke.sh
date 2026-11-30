#!/usr/bin/env bash
set -euo pipefail
adb shell svc wifi disable
adb shell svc data disable
apk="dist/record-everything-${VERSION:?}-android-x86_64.apk"
adb install "$apk"
adb shell am start -W -n io.github.suyh1.record_everything/.MainActivity
for attempt in {1..15}; do
  if adb shell uiautomator dump /sdcard/window.xml >/dev/null &&
     adb shell cat /sdcard/window.xml | grep -F '我的馆藏' >/dev/null; then
    exit 0
  fi
  sleep 2
done
adb logcat -d -s flutter AndroidRuntime
exit 1
