#!/usr/bin/env bash
# LiquidGboard on a real emulator: install our keyboard, put it on the Arabic Gboard preset,
# open a text field and photograph the app itself. Results land in results/<label>/.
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
{ echo "label=$L font_scale=$FS size=$SIZE"; adb shell getprop ro.product.cpu.abi; adb shell getprop ro.build.version.sdk; } > "$OUT/env.txt" 2>&1
adb shell settings put system font_scale "$FS" > /dev/null 2>&1

install_apk() { # $1 = file
 [ -f "$1" ] || { echo "--- missing $1" >> "$OUT/install.txt"; return 0; }
 echo "--- install $1" >> "$OUT/install.txt"
 adb install -r --no-streaming "$1" >> "$OUT/install.txt" 2>&1
 adb shell dumpsys package $PKG | grep -E 'versionCode|versionName' | head -2 >> "$OUT/install.txt" 2>&1
}

seed() { # $1 = active language, $2 = arabic arrangement, $3 = extra prefs entries
 adb shell am force-stop $PKG > /dev/null 2>&1
 adb shell "mkdir -p $PREFDIR"
 cat > /tmp/prefs.xml <<EOF
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="enabled_languages">$1</string>
    <string name="active_language">$1</string>
    <string name="appearance_arabic_layout">$2</string>
    <boolean name="keyboard_language_set_up" value="true" />
    <boolean name="dict_restored" value="true" />
    <string name="setup_v160">upgrade</string>
$3
</map>
EOF
 adb push /tmp/prefs.xml /data/local/tmp/prefs.xml > /dev/null 2>&1
 adb shell "cp /data/local/tmp/prefs.xml $PREFS"
 U=$(adb shell stat -c %u /data/data/$PKG | tr -d '\r')
 adb shell "chown $U:$U $PREFS; chmod 660 $PREFS; restorecon $PREFS" > /dev/null 2>&1
}

open_field() {
 # The IME process keeps the language it started with, so it is killed outright: disabling the
 # input method, stopping the package and killing its pid is the only thing that made it re-read
 # the seeded preferences instead of drawing the English board it already had in memory.
 adb shell ime disable "$IME" > /dev/null 2>&1
 adb shell am force-stop $PKG > /dev/null 2>&1
 P=$(adb shell pidof $PKG | tr -d '\r')
 [ -n "$P" ] && adb shell kill -9 $P > /dev/null 2>&1
 sleep 2
 adb shell ime enable "$IME" > /dev/null 2>&1
 adb shell ime set "$IME" > /dev/null 2>&1
 adb shell settings put secure default_input_method "$IME" > /dev/null 2>&1
 adb shell am force-stop com.android.settings > /dev/null 2>&1
 adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
 sleep 6
 adb shell input tap $((W/2)) $((H*27/100)) > /dev/null 2>&1
 sleep 6
}

shot() { adb exec-out screencap -p > "$OUT/$1"; }

install_apk kb33.apk
seed ARABIC GBOARD ""
open_field
shot "0-setup.png"

# build 33: Arabic, Gboard preset, no saved rows
seed ARABIC GBOARD ""
open_field
shot "1-33-arabic-gboard.png"
for i in 1 2 3; do adb shell input tap $(( W*(i+2)/10 )) $(( H*79/100 )) > /dev/null 2>&1; sleep 1; done
sleep 3
shot "2-33-arabic-typed.png"
adb shell cat $PREFS > "$OUT/1-prefs.xml" 2>&1

# build 33 with saved rows in reading order (what the Layout Editor writes)
seed ARABIC GBOARD '    <string name="layout_rows_ARABIC">ضصثقفغعهخح|شسيبلاتنمك|ظطذدزروةءى</string>'
open_field
shot "3-33-saved-rows.png"

# build 34 (the fixes) on the same device: whatever kb*.apk is not the first one
# Pick the APK with the highest versionCode, whatever it is called: GitHub's upload page
# renames a file that already exists, so names cannot be trusted.
AAPT=$(ls -d "$ANDROID_HOME"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)
SECOND=""; BEST=0
for c in kb*.apk; do
 [ -f "$c" ] || continue
 [ "$c" = "kb33.apk" ] && continue
 V=$("$AAPT" dump badging "$c" 2>/dev/null | head -1 | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p")
 [ -z "$V" ] && V=0
 if [ "$V" -gt "$BEST" ]; then BEST=$V; SECOND=$c; fi
done
echo "second=$SECOND versionCode=$BEST" >> "$OUT/install.txt"
echo "second=$SECOND" >> "$OUT/install.txt"
install_apk "$SECOND"
seed ARABIC GBOARD ""
open_field
shot "4-34-arabic-gboard.png"
for i in 1 2 3; do adb shell input tap $(( W*(i+2)/10 )) $(( H*79/100 )) > /dev/null 2>&1; sleep 1; done
sleep 3
shot "5-34-arabic-typed.png"

# build 34 on the iOS preset
seed ARABIC IOS ""
open_field
shot "6-34-arabic-ios.png"

adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/state.txt" 2>&1
adb shell logcat -d | grep -i -E 'iosclone|AndroidRuntime|KSLatency' | tail -60 > "$OUT/logcat.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
