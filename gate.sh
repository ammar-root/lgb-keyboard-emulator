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
# Patch a base we were given (the phone's own Gboard version, kept in the repo) when there is one;
# otherwise fall back to whatever the emulator image ships.
if [ -f gboard-base.apk ]; then
  cp gboard-base.apk work/gboard/base.apk
  echo "base: gboard-base.apk from the repo ($(md5sum gboard-base.apk | cut -d' ' -f1))" > "$OUT/build.txt"
elif [ -f gboard-base.zip ]; then
  # A Play install is a base APK plus splits; the engine takes the whole directory and merges it.
  unzip -o -q gboard-base.zip -d work/gboard
  echo "base: gboard-base.zip from the repo ($(md5sum gboard-base.zip | cut -d' ' -f1))" > "$OUT/build.txt"
  ls -l work/gboard >> "$OUT/build.txt" 2>&1
else
  echo "base: pulled from the emulator ($GAPK)" > "$OUT/build.txt"
  adb pull "$GAPK" work/gboard/base.apk >> "$OUT/build.txt" 2>&1
fi
curl -sSL -o work/APKEditor.jar https://github.com/REAndroid/APKEditor/releases/download/V1.4.5/APKEditor-1.4.5.jar >> "$OUT/build.txt" 2>&1
unzip -o -q engine.zip -d work/engsrc >> "$OUT/build.txt" 2>&1
javac -nowarn -encoding UTF-8 -cp work/APKEditor.jar -d work/engcls work/engsrc/*.java >> "$OUT/build.txt" 2>&1
java -cp "work/engcls:work/APKEditor.jar" com.liquidgboard.engine.Main work/gboard helper.dex work/lgb.apk com.liquidgboard.keyboard >> "$OUT/build.txt" 2>&1
ls -l work/lgb.apk >> "$OUT/build.txt" 2>&1
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
# Gboard's own APK keeps its native libraries stored uncompressed and page aligned (its manifest says
# extractNativeLibs=false). A repack that compresses them makes the installer fail with
# "Failed to extract native libraries", so put them back the way Gboard has them before signing.
# resources.arsc must also be stored, not deflated, or Android 13 refuses the package outright.
mkdir -p work/repack
( cd work/repack && unzip -q -o ../lgb.apk && rm -f ../lgb.apk \
  && zip -q -X -0 ../lgb.apk resources.arsc \
  && zip -q -r -X -0 ../lgb.apk lib \
  && zip -q -r -X -9 ../lgb.apk $(ls -A | grep -v -E '^(lib|META-INF|resources.arsc)$') ) >> "$OUT/build.txt" 2>&1
"$BT/zipalign" -f -p 4 work/lgb.apk work/lgb-z.apk >> "$OUT/build.txt" 2>&1
mv work/lgb-z.apk work/lgb.apk
ls -l work/lgb.apk >> "$OUT/build.txt" 2>&1
unzip -lv work/lgb.apk | grep -E 'lib/|Length' | head -8 >> "$OUT/build.txt" 2>&1
keytool -genkeypair -keystore work/k.jks -storepass lgbpass -keypass lgbpass -alias k -keyalg RSA -keysize 2048 -validity 365 -dname "CN=LiquidGboard Test" >> "$OUT/build.txt" 2>&1
"$BT/apksigner" sign --ks work/k.jks --ks-pass pass:lgbpass --key-pass pass:lgbpass --ks-key-alias k work/lgb.apk >> "$OUT/build.txt" 2>&1
adb install -r --no-streaming work/lgb.apk >> "$OUT/build.txt" 2>&1
adb shell logcat -d | grep -i -E 'PackageManager|installd|extract native' | tail -20 >> "$OUT/build.txt" 2>&1
IME=com.liquidgboard.keyboard/com.android.inputmethod.latin.LatinIME
# The package is not visible to the input method manager until installd has finished dex2oat, which
# takes a few seconds after "Success"; asking too early answers "Unknown input method".
for i in $(seq 1 40); do
  if adb shell ime list -a -s | grep -q com.liquidgboard.keyboard; then
    echo "ime visible after $((i*2))s" >> "$OUT/build.txt"
    break
  fi
  sleep 2
done
adb shell pm list packages | grep -i liquidgboard >> "$OUT/build.txt" 2>&1
adb shell ime enable "$IME" >> "$OUT/build.txt" 2>&1
adb shell ime set "$IME" >> "$OUT/build.txt" 2>&1
adb shell settings put secure default_input_method "$IME" >> "$OUT/build.txt" 2>&1
sleep 3
adb shell ime list -a -s > "$OUT/ime.txt" 2>&1
adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
sleep 8
adb shell input tap $((W/2)) $((H*27/100))
sleep 5
adb exec-out screencap -p > "$OUT/keyboard-empty.png"
adb shell input text "hello"
sleep 4
adb exec-out screencap -p > "$OUT/keyboard.png"
adb shell cmd uimode night yes
sleep 5
adb exec-out screencap -p > "$OUT/keyboard-dark.png"
adb shell cmd uimode night no
sleep 3
adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/state.txt" 2>&1
adb shell logcat -d | grep -i -E 'liquidgboard|AndroidRuntime' | tail -80 > "$OUT/logcat.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
