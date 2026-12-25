#!/usr/bin/env bash
# Keyboard check on a real Android emulator. Everything lands in results/<label>/.
set +e
L="${1:-run}"; FS="${2:-1.0}"
OUT="results/$L"; mkdir -p "$OUT"
{
  echo "label=$L font_scale=$FS"
  adb shell getprop ro.build.version.sdk
  adb shell getprop ro.build.version.release
  adb shell getprop ro.product.cpu.abi
  adb shell wm size
  adb shell wm density
  adb root
  sleep 4
  adb wait-for-device
  adb shell id
} > "$OUT/device.txt" 2>&1

adb shell settings put system font_scale "$FS"
adb shell settings get system font_scale > "$OUT/font-scale.txt" 2>&1
adb shell pm list packages | grep -i -E 'inputmethod|latin' > "$OUT/packages.txt" 2>&1
adb shell dumpsys package com.google.android.inputmethod.latin | grep -E 'versionName|versionCode' | head -3 > "$OUT/gboard-version.txt" 2>&1
adb shell ime list -a -s > "$OUT/ime-before.txt" 2>&1
adb shell ime enable com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME > "$OUT/ime-enable.txt" 2>&1
adb shell ime set com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME > "$OUT/ime-set.txt" 2>&1

SIZE=$(adb shell wm size | tr -d '\r' | awk -F': ' '{print $2}' | tail -1)
W=${SIZE%x*}; H=${SIZE#*x}
echo "size=$SIZE W=$W H=$H" > "$OUT/tap.txt"

adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
sleep 5
adb shell input tap $((W/2)) $((H/10))
sleep 4
adb shell dumpsys input_method | grep -E 'mInputShown|mCurMethodId' > "$OUT/ime-state.txt" 2>&1
adb exec-out screencap -p > "$OUT/01-gboard-light-$L.png"
adb shell cmd uimode night yes
sleep 4
adb exec-out screencap -p > "$OUT/02-gboard-dark-$L.png"
adb shell cmd uimode night no
sleep 2

APK=$(ls ./*.apk 2>/dev/null | head -1)
if [ -n "$APK" ]; then
  {
    echo "installing $APK"
    adb install -r "$APK"
    adb shell am start -n com.liquidgboard.installer/.MainActivity
  } > "$OUT/installer.txt" 2>&1
  sleep 10
  adb exec-out screencap -p > "$OUT/03-installer-ui-$L.png"
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
  adb shell cat /sdcard/ui.xml > "$OUT/installer-ui.xml" 2>&1
  adb shell input tap $((W/2)) $((H*58/100))
  sleep 240
  adb exec-out screencap -p > "$OUT/04-installer-after-$L.png"
  adb shell ime list -a -s > "$OUT/ime-after.txt" 2>&1
fi
adb shell ime list -a -s > "$OUT/ime-final.txt" 2>&1
adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/ime-final-state.txt" 2>&1
echo done > "$OUT/done.txt"
