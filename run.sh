#!/usr/bin/env bash
# LiquidGboard on a real emulator: install our keyboard, seed Arabic + the Gboard preset,
# open a text field, screenshot the app itself. Results land in results/<label>/.
set +e
L="${1:-run}"; FS="${2:-1.0}"
OUT="results/$L"; mkdir -p "$OUT"
PKG=org.iosclone.keyboard.debug
IME=$PKG/org.iosclone.keyboard.service.IOSInputMethodService
PREFDIR=/data/data/$PKG/shared_prefs
PREFS=$PREFDIR/ios_keyboard_prefs.xml

adb root > /dev/null 2>&1; sleep 3; adb wait-for-device
SIZE=$(adb shell wm size | tr -d '\r' | awk -F': ' '{print $2}' | tail -1)
W=${SIZE%x*}; H=${SIZE#*x}
{
 echo "label=$L font_scale=$FS size=$SIZE"
 adb shell getprop ro.product.cpu.abi
 adb shell getprop ro.build.version.sdk
 adb shell id
} > "$OUT/env.txt" 2>&1
adb shell settings put system font_scale "$FS" > /dev/null 2>&1

APK=$(ls kb*.apk 2>/dev/null | head -1)
echo "apk=$APK" >> "$OUT/env.txt"
adb install -r --no-streaming "$APK" > "$OUT/install.txt" 2>&1
adb shell pm list packages | grep iosclone >> "$OUT/install.txt" 2>&1
adb shell dumpsys package $PKG | grep -E 'versionCode|versionName' | head -2 >> "$OUT/install.txt" 2>&1

seed() { # $1 = extra prefs entries
 adb shell am force-stop $PKG > /dev/null 2>&1
 adb shell "mkdir -p $PREFDIR"
 cat > /tmp/prefs.xml <<EOF
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="enabled_languages">ARABIC</string>
    <string name="active_language">ARABIC</string>
    <string name="appearance_arabic_layout">GBOARD</string>
    <boolean name="keyboard_language_set_up" value="true" />
$1
</map>
EOF
 adb push /tmp/prefs.xml /data/local/tmp/prefs.xml > /dev/null 2>&1
 adb shell "cp /data/local/tmp/prefs.xml $PREFS"
 U=$(adb shell stat -c %u /data/data/$PKG | tr -d '\r')
 adb shell "chown $U:$U $PREFS; chmod 660 $PREFS; restorecon $PREFS" > /dev/null 2>&1
}

open_field() {
 adb shell ime enable "$IME" > /dev/null 2>&1
 adb shell ime set "$IME" > /dev/null 2>&1
 adb shell settings put secure default_input_method "$IME" > /dev/null 2>&1
 adb shell am start -a android.intent.action.SENDTO -d sms:100 > /dev/null 2>&1
 sleep 7
 adb shell input tap $((W/2)) $((H*72/100)) > /dev/null 2>&1
 sleep 5
 if ! adb shell dumpsys input_method | grep -q 'mInputShown=true'; then
   adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
   sleep 6
   adb shell input tap $((W/2)) $((H*27/100)) > /dev/null 2>&1
   sleep 6
 fi
}

shot() { adb exec-out screencap -p > "$OUT/$1"; }

# A: fresh, no saved layout rows -> the preset path
seed ""
open_field
shot "A-fresh-gboard.png"
# type a few keys so the prediction strip has something to show
for i in 1 2 3; do adb shell input tap $(( W*(i+3)/10 )) $(( H*78/100 )) > /dev/null 2>&1; sleep 1; done
sleep 3
shot "A-fresh-typed.png"
adb shell cat $PREFS > "$OUT/A-prefs.xml" 2>&1

# B: saved rows in reading order (what the Layout Editor writes)
seed '    <string name="layout_rows_ARABIC">ضصثقفغعهخح|شسيبلاتنمك|ظطذدزروةءى</string>'
open_field
shot "B-saved-reading-order.png"

# C: saved rows already reversed
seed '    <string name="layout_rows_ARABIC">حخهعغفقثصض|كمنتالبيسش|ىءةورزدذطظ</string>'
open_field
shot "C-saved-reversed.png"

adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/state.txt" 2>&1
adb shell logcat -d | grep -i -E 'iosclone|AndroidRuntime|KSLatency' | tail -60 > "$OUT/logcat.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
