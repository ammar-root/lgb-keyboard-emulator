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

# one-off: pull Gboard's own APK splits off the device, so the patch can be built here
if [ -f pull-gboard.flag ]; then
  mkdir -p "$OUT/gboard"
  adb shell pm path com.google.android.inputmethod.latin | tr -d '\r' | sed 's/package://' > "$OUT/gboard-paths.txt"
  for gpath in $(cat "$OUT/gboard-paths.txt"); do adb pull "$gpath" "$OUT/gboard/" >> "$OUT/gboard-pull.txt" 2>&1; done
  adb shell 'ls -la /system/app /system/priv-app /product/app /product/priv-app 2>/dev/null' | grep -i -E 'inputmethod|latin' >> "$OUT/gboard-pull.txt" 2>&1
  ( cd "$OUT/gboard" && zip -q -r "../gboard-base-$L.zip" . ) >> "$OUT/gboard-pull.txt" 2>&1
  ls -l "$OUT/gboard" >> "$OUT/gboard-pull.txt" 2>&1
fi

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

# ---- build our patched keyboard from the device's own Gboard, right here on the runner
if [ -f engine.zip ] && [ -f helper.dex ]; then
  mkdir -p work/gboard
  : > "$OUT/build.txt"
  adb shell pm path com.google.android.inputmethod.latin | tr -d '\r' | sed 's/package://' | head -1 > "$OUT/gboard-path.txt"
  GAPK=$(cat "$OUT/gboard-path.txt")
  echo "gboard apk: $GAPK" >> "$OUT/build.txt"
  adb pull "$GAPK" work/gboard/base.apk >> "$OUT/build.txt" 2>&1
  curl -sSL -o work/APKEditor.jar https://github.com/REAndroid/APKEditor/releases/download/V1.4.5/APKEditor-1.4.5.jar >> "$OUT/build.txt" 2>&1
  ls -l work/APKEditor.jar >> "$OUT/build.txt" 2>&1
  mkdir -p work/engsrc && unzip -o -q engine.zip -d work/engsrc
  javac -nowarn -encoding UTF-8 -cp work/APKEditor.jar -d work/engcls work/engsrc/*.java >> "$OUT/build.txt" 2>&1
  java -cp "work/engcls:work/APKEditor.jar" com.liquidgboard.engine.Main work/gboard helper.dex work/lgb.apk com.liquidgboard.keyboard >> "$OUT/build.txt" 2>&1
  ls -l work/lgb.apk >> "$OUT/build.txt" 2>&1
  BT=$(ls -d "$ANDROID_HOME"/build-tools/* 2>/dev/null | sort -V | tail -1)
  echo "build-tools: $BT" >> "$OUT/build.txt"
  keytool -genkeypair -keystore work/k.jks -storepass lgbpass -keypass lgbpass -alias k -keyalg RSA -keysize 2048 -validity 365 -dname "CN=LiquidGboard Test" >> "$OUT/build.txt" 2>&1
  "$BT/apksigner" sign --ks work/k.jks --ks-pass pass:lgbpass --key-pass pass:lgbpass --ks-key-alias k work/lgb.apk >> "$OUT/build.txt" 2>&1
  "$BT/apksigner" verify --print-certs work/lgb.apk >> "$OUT/build.txt" 2>&1
  adb install -r work/lgb.apk >> "$OUT/build.txt" 2>&1
  adb shell ime enable com.liquidgboard.keyboard/com.android.inputmethod.latin.LatinIME >> "$OUT/build.txt" 2>&1
  adb shell ime set com.liquidgboard.keyboard/com.android.inputmethod.latin.LatinIME >> "$OUT/build.txt" 2>&1
  adb shell ime list -a -s > "$OUT/ime-built.txt" 2>&1
  adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
  sleep 6
  adb shell input tap $((W/2)) $((H*27/100))
  sleep 4
  adb shell input text "hello"
  sleep 3
  adb exec-out screencap -p > "$OUT/06-our-keyboard-$L.png"
  adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/ime-built-state.txt" 2>&1
  adb shell dumpsys package com.liquidgboard.keyboard | grep -E 'versionName|codePath' >> "$OUT/ime-built.txt" 2>&1
fi

APK=$(ls ./*.apk 2>/dev/null | head -1)
if [ -n "$APK" ]; then
  {
    echo "installing $APK"
    adb install -r "$APK"
    adb shell appops set com.liquidgboard.installer REQUEST_INSTALL_PACKAGES allow
    adb shell am start -n com.liquidgboard.installer/.MainActivity
  } > "$OUT/installer.txt" 2>&1
  sleep 10
  adb exec-out screencap -p > "$OUT/03-installer-top-$L.png"

  find_tap() {   # $1 = keyword, $2 = dump name ; prints nothing, taps if found, returns 0
    adb shell uiautomator dump /sdcard/i.xml > /dev/null 2>&1
    adb shell cat /sdcard/i.xml > "$OUT/installer-ui-$2.xml" 2>/dev/null
    python3 - "$OUT/installer-ui-$2.xml" "$1" >> "$OUT/installer-buttons.txt" 2>&1 <<'PY4'
import re,sys
try: x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
except Exception: sys.exit(1)
k=sys.argv[2].lower()
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0)
    if 'clickable="true"' not in t: continue
    tx=re.search(r'text="([^"]*)"',t)
    txt=(tx.group(1) if tx else '').strip()
    b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if not b: continue
    print('clickable',repr(txt),b.groups())
    if k and k in txt.lower():
        a,c,d,e=map(int,b.groups()); print('TAP',(a+d)//2,(c+e)//2); sys.exit(0)
sys.exit(1)
PY4
    C=$(tail -1 "$OUT/installer-ui-$2.xml" 2>/dev/null | grep -o 'TAP [0-9]* [0-9]*' | head -1)
  }

  # the real build button on our installer is "Install LiquidGboard"
  T=""
  for step in 1 2 3 4 5 6; do
    adb shell uiautomator dump /sdcard/i.xml > /dev/null 2>&1
    adb shell cat /sdcard/i.xml > "$OUT/installer-ui-$step.xml" 2>/dev/null
    python3 - "$OUT/installer-ui-$step.xml" >> "$OUT/installer-buttons.txt" 2>&1 <<'PY5'
import re,sys
try: x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
except Exception: sys.exit(0)
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0)
    if 'clickable="true"' not in t: continue
    tx=re.search(r'text="([^"]*)"',t); b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if b: print('clickable',repr((tx.group(1) if tx else '')),b.groups())
PY5
    T=$(python3 - "$OUT/installer-ui-$step.xml" <<'PY6'
import re,sys
try: x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
except Exception: sys.exit(0)
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0)
    if 'clickable="true"' not in t: continue
    tx=re.search(r'text="([^"]*)"',t); b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if not b or not tx: continue
    txt=tx.group(1).strip().lower()
    if ('install liquidgboard' in txt) or txt in ('install','build','patch','start'):
        a,c,d,e=map(int,b.groups()); print((a+d)//2,(c+e)//2); break
PY6
)
    if [ -n "$T" ]; then echo "build button step $step tap=$T" >> "$OUT/tap.txt"; break; fi
    adb shell input swipe $((W/2)) $((H*7/10)) $((W/2)) $((H*3/10)) 400
    sleep 2
  done
  if [ -n "$T" ]; then
    set -- $T
    adb shell input tap "$1" "$2"
    sleep 25
    adb exec-out screencap -p > "$OUT/04-after-build-tap-$L.png"
    # the system installer may ask once more
    for step in 1 2 3; do
      adb shell uiautomator dump /sdcard/p.xml > /dev/null 2>&1
      adb shell cat /sdcard/p.xml > "$OUT/installer-ui-p$step.xml" 2>/dev/null
      P=$(python3 - "$OUT/installer-ui-p$step.xml" <<'PY7'
import re,sys
try: x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
except Exception: sys.exit(0)
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0)
    if 'clickable="true"' not in t: continue
    tx=re.search(r'text="([^"]*)"',t); b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if not b or not tx: continue
    txt=tx.group(1).strip().lower()
    if txt in ('install','update','continue','allow'):
        a,c,d,e=map(int,b.groups()); print((a+d)//2,(c+e)//2); break
PY7
)
      if [ -n "$P" ]; then echo "system dialog tap=$P" >> "$OUT/tap.txt"; set -- $P; adb shell input tap "$1" "$2"; sleep 12; fi
    done
  fi
  sleep 180
  adb exec-out screencap -p > "$OUT/05-installer-done-$L.png"
  adb shell uiautomator dump /sdcard/i2.xml > /dev/null 2>&1
  adb shell cat /sdcard/i2.xml > "$OUT/installer-ui-final-$L.xml" 2>&1
  adb shell 'ls -la /data/data/com.liquidgboard.installer/files /data/data/com.liquidgboard.installer/cache 2>/dev/null' > "$OUT/installer-files.txt" 2>&1
  adb shell 'for f in /data/data/com.liquidgboard.installer/files/* /data/data/com.liquidgboard.installer/cache/*/*; do echo "== $f"; cat "$f" 2>/dev/null | tail -400; done' > "$OUT/installer-log.txt" 2>&1
  adb shell input swipe $((W/2)) $((H/4)) $((W/2)) $((H*9/10)) 300
  sleep 2
  adb shell uiautomator dump /sdcard/i3.xml > /dev/null 2>&1
  adb shell cat /sdcard/i3.xml > "$OUT/installer-ui-verdict-$L.xml" 2>&1
  adb shell ime list -a -s > "$OUT/ime-after.txt" 2>&1
  adb shell pm list packages | grep -i liquidgboard >> "$OUT/ime-after.txt" 2>&1
  adb shell dumpsys package com.liquidgboard.keyboard | grep -E 'versionName|codePath' >> "$OUT/ime-after.txt" 2>&1
fi
adb shell ime list -a -s > "$OUT/ime-final.txt" 2>&1
adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/ime-final-state.txt" 2>&1
echo done > "$OUT/done.txt"
