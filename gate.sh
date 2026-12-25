#!/bin/bash
# Emulator gate: build our patched keyboard from the device's own Gboard, install it, set it as the IME,
# type, and screenshot. Everything lands in results/gate/.
set +e
OUT=results/gate
mkdir -p "$OUT"
adb root
sleep 3
adb wait-for-device
SIZE=$(adb shell wm size | tr -d '\r' | awk -F': ' '{print $2}' | tail -1)
W=${SIZE%x*}
H=${SIZE#*x}
{
  echo "head=$(git rev-parse HEAD)"
  echo "size=$SIZE W=$W H=$H"
  md5sum run.sh engine.zip helper.dex
  pwd
  ls -l engine.zip helper.dex
  adb shell id
  adb shell getprop ro.build.version.sdk
  adb shell pm path com.google.android.inputmethod.latin
} > "$OUT/env.txt" 2>&1
adb shell settings put system font_scale 1.0
GAPK=$(adb shell pm path com.google.android.inputmethod.latin | tr -d '\r' | sed 's/package://' | head -1)
echo "gapk=$GAPK" >> "$OUT/env.txt"
mkdir -p work/gboard work/engsrc work/engcls
adb pull "$GAPK" work/gboard/base.apk > "$OUT/build.txt" 2>&1
curl -sSL -o work/APKEditor.jar https://github.com/REAndroid/APKEditor/releases/download/V1.4.5/APKEditor-1.4.5.jar >> "$OUT/build.txt" 2>&1
unzip -o -q engine.zip -d work/engsrc >> "$OUT/build.txt" 2>&1
javac -nowarn -encoding UTF-8 -cp work/APKEditor.jar -d work/engcls work/engsrc/*.java >> "$OUT/build.txt" 2>&1
java -cp "work/engcls:work/APKEditor.jar" com.liquidgboard.engine.Main work/gboard helper.dex work/lgb.apk com.liquidgboard.keyboard >> "$OUT/build.txt" 2>&1
ls -l work/lgb.apk >> "$OUT/build.txt" 2>&1
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
keytool -genkeypair -keystore work/k.jks -storepass lgbpass -keypass lgbpass -alias k -keyalg RSA -keysize 2048 -validity 365 -dname "CN=LiquidGboard Test" >> "$OUT/build.txt" 2>&1
"$BT/apksigner" sign --ks work/k.jks --ks-pass pass:lgbpass --key-pass pass:lgbpass --ks-key-alias k work/lgb.apk >> "$OUT/build.txt" 2>&1
adb install -r work/lgb.apk >> "$OUT/build.txt" 2>&1
adb shell ime enable com.liquidgboard.keyboard/com.android.inputmethod.latin.LatinIME >> "$OUT/build.txt" 2>&1
adb shell ime set com.liquidgboard.keyboard/com.android.inputmethod.latin.LatinIME >> "$OUT/build.txt" 2>&1
adb shell ime list -a -s > "$OUT/ime.txt" 2>&1
adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
sleep 8
adb shell input tap $((W/2)) $((H*27/100))
sleep 5
adb exec-out screencap -p > "$OUT/keyboard-empty.png"
adb shell input text "hello"
sleep 4
adb exec-out screencap -p > "$OUT/keyboard.png"
adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/state.txt" 2>&1
adb shell logcat -d | grep -i -E 'liquidgboard|AndroidRuntime' | tail -80 > "$OUT/logcat.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
