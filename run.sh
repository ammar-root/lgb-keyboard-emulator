#!/usr/bin/env bash
# Keyboard check on a real Android emulator (GitHub runner, KVM). Everything lands in results/<label>/.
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
adb shell pm list packages > "$OUT/all-packages.txt" 2>&1
adb shell pm list packages | grep -i -E 'inputmethod|latin' > "$OUT/packages.txt" 2>&1
adb shell dumpsys package com.google.android.inputmethod.latin | grep -E 'versionName|versionCode' | head -3 > "$OUT/gboard-version.txt" 2>&1
adb shell ime list -a -s > "$OUT/ime-before.txt" 2>&1
adb shell ime enable com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME > "$OUT/ime-enable.txt" 2>&1
adb shell ime set com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME > "$OUT/ime-set.txt" 2>&1

SIZE=$(adb shell wm size | tr -d '\r' | awk -F': ' '{print $2}' | tail -1)
W=${SIZE%x*}; H=${SIZE#*x}
echo "size=$SIZE W=$W H=$H" > "$OUT/tap.txt"

centre_of() {   # $1 = ui xml, $2 = keyword
python3 - "$1" "$2" <<'PY'
import re,sys
try: x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
except Exception: sys.exit(0)
k=sys.argv[2].lower()
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0)
    if k in t.lower():
        b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
        if b:
            a,c,d,e=map(int,b.groups())
            if d>a and e>c: print((a+d)//2,(c+e)//2); break
PY
}

shown() { adb shell dumpsys input_method | grep -q 'mInputShown=true'; }

try_ime() {
  echo "--- attempt: $1" >> "$OUT/ime-state.txt"
  adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown|mCurId' >> "$OUT/ime-state.txt" 2>&1
  shown && echo "shown by $1" >> "$OUT/ime-state.txt" && return 0
  return 1
}

# 1) messaging compose: a text field that takes focus on open
adb shell am start -a android.intent.action.SENDTO -d sms:100 > /dev/null 2>&1
sleep 7
adb exec-out screencap -p > "$OUT/00-attempt-sms-$L.png"
if try_ime "sms compose"; then OK=sms; fi

# 2) chrome address bar
if [ -z "$OK" ]; then
  adb shell am start -a android.intent.action.VIEW -d 'https://example.com' > /dev/null 2>&1
  sleep 10
  adb shell input tap $((W/2)) $((H*7/100))
  sleep 4
  adb exec-out screencap -p > "$OUT/00-attempt-chrome-$L.png"
  if try_ime "chrome url bar"; then OK=chrome; fi
fi

# 3) settings search, located from the UI dump
if [ -z "$OK" ]; then
  adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
  sleep 6
  adb shell uiautomator dump /sdcard/settings.xml > /dev/null 2>&1
  adb shell cat /sdcard/settings.xml > "$OUT/settings-ui.xml" 2>/dev/null
  C=$(centre_of "$OUT/settings-ui.xml" 'Search settings')
  [ -z "$C" ] && C="$((W/2)) $((H*27/100))"
  echo "settings tap=$C" >> "$OUT/tap.txt"
  set -- $C
  adb shell input tap "$1" "$2"
  sleep 5
  adb shell input text "hello"
  sleep 3
  adb exec-out screencap -p > "$OUT/00-attempt-settings-$L.png"
  if try_ime "settings search"; then OK=settings; fi
fi

if [ -z "$OK" ]; then
  adb shell ime set com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME > /dev/null 2>&1
  adb shell input text "abc"
  sleep 3
  adb shell logcat -d | grep -i -E 'inputmethod|latin|ime ' | tail -60 > "$OUT/logcat-ime.txt" 2>&1
  adb shell settings get secure default_input_method > "$OUT/default-ime.txt" 2>&1
  adb shell dumpsys window | grep -i -E 'InputMethod|mCurrentFocus' | head -20 > "$OUT/window.txt" 2>&1
fi

adb shell dumpsys input_method | grep -E 'mInputShown|mCurMethodId|mShowRequested' > "$OUT/ime-state.txt" 2>&1
adb exec-out screencap -p > "$OUT/01-gboard-light-$L.png"
adb shell cmd uimode night yes
sleep 5
adb exec-out screencap -p > "$OUT/02-gboard-dark-$L.png"
adb shell cmd uimode night no
sleep 3

APK=$(ls ./*.apk 2>/dev/null | head -1)
if [ -n "$APK" ]; then
  {
    echo "installing $APK"
    adb install -r "$APK"
    adb shell am start -n com.liquidgboard.installer/.MainActivity
  } > "$OUT/installer.txt" 2>&1
  sleep 12
  adb exec-out screencap -p > "$OUT/03-installer-top-$L.png"

  # scroll down until a build/patch button shows up, dumping the UI at each step
  tap_button() {
    adb shell uiautomator dump /sdcard/inst.xml > /dev/null 2>&1
    adb shell cat /sdcard/inst.xml > "$OUT/installer-ui-$1.xml" 2>/dev/null
    python3 - "$OUT/installer-ui-$1.xml" >> "$OUT/installer-buttons.txt" 2>&1 <<'PY2'
import re,sys
try: x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
except Exception: sys.exit(0)
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0)
    if 'clickable="true"' not in t: continue
    tx=re.search(r'text="([^"]*)"',t); b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if b: print('clickable', repr(tx.group(1) if tx else ''), b.groups())
PY2
    python3 - "$OUT/installer-ui-$1.xml" <<'PY3'
import re,sys
x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
kw=['build','patch','start','install','liquidgboard','continue','create','apply']
best=None
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0)
    if 'clickable="true"' not in t: continue
    tx=re.search(r'text="([^"]*)"',t)
    txt=(tx.group(1) if tx else '').strip().lower()
    b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if not b or not txt: continue
    if any(k in txt for k in kw):
        a,c,d,e=map(int,b.groups())
        if e-c<400 and d-a>200:
            print((a+d)//2,(c+e)//2); sys.exit(0)
PY3
  }

  for step in 1 2 3 4; do
    C=$(tap_button "$step")
    if [ -n "$C" ]; then echo "step $step tap=$C" >> "$OUT/tap.txt"; break; fi
    adb shell input swipe $((W/2)) $((H*7/10)) $((W/2)) $((H*3/10)) 400
    sleep 2
  done
  if [ -n "$C" ]; then
    set -- $C
    adb shell input tap "$1" "$2"
    sleep 20
    adb exec-out screencap -p > "$OUT/04-installer-after-tap-$L.png"
  fi
  sleep 200
  adb exec-out screencap -p > "$OUT/05-installer-done-$L.png"
  adb shell uiautomator dump /sdcard/inst2.xml > /dev/null 2>&1
  adb shell cat /sdcard/inst2.xml > "$OUT/installer-ui-final-$L.xml" 2>&1
  adb shell ime list -a -s > "$OUT/ime-after.txt" 2>&1
  adb shell pm list packages | grep -i liquidgboard >> "$OUT/ime-after.txt" 2>&1
  adb shell dumpsys package com.liquidgboard.keyboard | grep -E 'versionName|codePath' >> "$OUT/ime-after.txt" 2>&1
fi
adb shell ime list -a -s > "$OUT/ime-final.txt" 2>&1
adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/ime-final-state.txt" 2>&1
echo done > "$OUT/done.txt"
