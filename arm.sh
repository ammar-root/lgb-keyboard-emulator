#!/usr/bin/env bash
# Crash capture for the arm64 keyboard APK: join the parts, install, launch, dump the crash.
set +e
OUT=results/crash
mkdir -p "$OUT"
cat k[0-9][0-9] > app.apk
{ echo "size=$(stat -c%s app.apk)"; sha256sum app.apk; } > "$OUT/apk.txt" 2>&1
{ adb shell getprop ro.product.cpu.abi; adb shell getprop ro.build.version.sdk; } >> "$OUT/apk.txt" 2>&1
adb install -r --no-streaming app.apk > "$OUT/install.txt" 2>&1
adb shell pm list packages | grep -i liquidgboard >> "$OUT/install.txt" 2>&1
adb shell dumpsys package com.liquidgboard.kb | grep -E 'versionCode|versionName|primaryCpuAbi' >> "$OUT/install.txt" 2>&1
adb logcat -c > /dev/null 2>&1
adb shell am start -n com.liquidgboard.kb/com.google.android.libraries.inputmethod.launcher.LauncherActivity > "$OUT/launch.txt" 2>&1
sleep 10
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p com.liquidgboard.kb >> "$OUT/launch.txt" 2>&1
sleep 8
adb logcat -b crash -d > "$OUT/crash.txt" 2>&1
adb logcat -d > "$OUT/logcat-full.txt" 2>&1
grep -i -E 'liquidgboard|AndroidRuntime|FATAL|libc' "$OUT/logcat-full.txt" | tail -200 > "$OUT/filtered.txt" 2>&1
adb shell dumpsys activity processes | grep -i liquidgboard > "$OUT/process.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
