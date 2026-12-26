#!/bin/bash
# What Gboard does each Google system image ship? Writes results/gbver/<label>.txt
set +e
L="$1"
OUT="results/gbver"
mkdir -p "$OUT"
adb root; sleep 3; adb wait-for-device
{
  echo "label=$L"
  adb shell getprop ro.build.version.sdk
  adb shell getprop ro.product.cpu.abi
  adb shell dumpsys package com.google.android.inputmethod.latin | grep -E 'versionName|versionCode' | head -3
  echo "-- paths"
  adb shell pm path com.google.android.inputmethod.latin
  echo "-- sizes"
  for p in $(adb shell pm path com.google.android.inputmethod.latin | tr -d '\r' | sed 's/package://'); do
    adb shell ls -l "$p"
  done
} > "$OUT/$L.txt" 2>&1
cat "$OUT/$L.txt"
echo done > "$OUT/$L.done"
exit 0
