#!/bin/bash
# Install Aurora Store on the emulator and open it, so we can see whether its anonymous session works.
set +e
OUT=results/aurora
mkdir -p "$OUT"
adb root
sleep 3
adb wait-for-device
SIZE=$(adb shell wm size | tr -d '\r' | awk -F': ' '{print $2}' | tail -1)
W=${SIZE%x*}; H=${SIZE#*x}
{
  echo "size=$SIZE"
  adb shell getprop ro.product.cpu.abi
  adb shell getprop ro.build.version.sdk
  ls -l aurora.apk
  adb install -r aurora.apk
  adb shell dumpsys package com.aurora.store | grep -E 'versionName|versionCode' | head -2
} > "$OUT/install.txt" 2>&1
adb shell monkey -p com.aurora.store -c android.intent.category.LAUNCHER 1 > "$OUT/launch.txt" 2>&1
sleep 20
adb exec-out screencap -p > "$OUT/01-first.png"
adb shell uiautomator dump /sdcard/u.xml > /dev/null 2>&1
adb shell cat /sdcard/u.xml > "$OUT/01-first.xml" 2>&1
sleep 10
adb exec-out screencap -p > "$OUT/02-second.png"
adb shell uiautomator dump /sdcard/u2.xml > /dev/null 2>&1
adb shell cat /sdcard/u2.xml > "$OUT/02-second.xml" 2>&1
adb shell logcat -d | grep -i -E 'aurora|okhttp|SSL|Cloudflare' | tail -40 > "$OUT/logcat.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
