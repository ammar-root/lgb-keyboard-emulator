#!/bin/bash
# Can an arm64 runner boot an arm64 emulator and draw Gboard? Writes results/arm/.
set +e
OUT=results/arm
mkdir -p "$OUT"
adb root
sleep 3
adb wait-for-device
SIZE=$(adb shell wm size | tr -d '\r' | awk -F': ' '{print $2}' | tail -1)
W=${SIZE%x*}; H=${SIZE#*x}
{
  uname -m
  nproc
  echo "size=$SIZE W=$W H=$H"
  adb shell getprop ro.product.cpu.abi
  adb shell getprop ro.build.version.sdk
  adb shell pm path com.google.android.inputmethod.latin
  adb shell dumpsys package com.google.android.inputmethod.latin | grep -E 'versionName|versionCode' | head -3
  adb shell ime list -a -s
} > "$OUT/env.txt" 2>&1
adb shell settings put system font_scale 1.0
adb shell ime enable com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME > "$OUT/ime.txt" 2>&1
adb shell ime set com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME >> "$OUT/ime.txt" 2>&1
adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
sleep 8
adb shell input tap $((W/2)) $((H*27/100))
sleep 5
adb exec-out screencap -p > "$OUT/gboard-arm.png"
adb shell input text "hello"
sleep 4
adb exec-out screencap -p > "$OUT/gboard-arm-typed.png"
adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/state.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
