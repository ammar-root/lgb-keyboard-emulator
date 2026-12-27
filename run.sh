#!/usr/bin/env bash
# LiquidGboard on a real emulator: install the newest keyboard APK in the repo, put it on the
# Arabic Gboard preset, open a text field and photograph the app itself.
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

# The newest APK by the number in its name (kb35b.apk -> 35). GitHub renames a file whose
# name already exists, so the version in the name is the only thing that can be trusted.
NEW=""; BEST=-1
for c in kb*.apk; do
 [ -f "$c" ] || continue
 N=$(echo "$c" | sed -n 's/^kb\([0-9][0-9]*\).*/\1/p')
 [ -z "$N" ] && continue
 if [ "$N" -ge "$BEST" ]; then BEST="$N"; NEW="$c"; fi
done
echo "apk=$NEW version=$BEST" >> "$OUT/env.txt"
if [ -n "$NEW" ]; then
 adb install -r --no-streaming "$NEW" >> "$OUT/install.txt" 2>&1
 adb shell dumpsys package $PKG | grep -E 'versionCode|versionName' | head -2 >> "$OUT/install.txt" 2>&1
fi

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

dismiss_dialogs() { # ANR dialogs ("isn't responding") cover the keyboard in screenshots
 adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
 adb shell cat /sdcard/ui.xml > /tmp/ui.xml 2>/dev/null
 C=$(python3 - /tmp/ui.xml <<'PY2'
import re,sys
try: x=open(sys.argv[1],encoding='utf-8',errors='ignore').read()
except Exception: sys.exit(0)
if "isn't responding" not in x and "responding" not in x: sys.exit(0)
for m in re.finditer(r'<node[^>]*>', x):
    t=m.group(0)
    if 'Close app' in t or 'Wait' in t:
        b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', t)
        if b:
            a,c,d,e=map(int,b.groups()); print((a+d)//2,(c+e)//2); break
PY2
 )
 if [ -n "$C" ]; then set -- $C; adb shell input tap "$1" "$2" > /dev/null 2>&1; sleep 2; fi
}

open_field() {
 adb shell settings put global window_animation_scale 0 > /dev/null 2>&1
 adb shell settings put global transition_animation_scale 0 > /dev/null 2>&1
 adb shell settings put global animator_duration_scale 0 > /dev/null 2>&1
 adb shell am force-stop com.google.android.apps.nexuslauncher > /dev/null 2>&1
 adb shell ime disable "$IME" > /dev/null 2>&1
 adb shell am force-stop $PKG > /dev/null 2>&1
 P=$(adb shell pidof $PKG | tr -d '\r')
 [ -n "$P" ] && adb shell kill -9 $P > /dev/null 2>&1
 sleep 2
 adb shell ime enable "$IME" > /dev/null 2>&1
 adb shell ime set "$IME" > /dev/null 2>&1
 adb shell settings put secure default_input_method "$IME" > /dev/null 2>&1
 adb shell am force-stop com.android.settings > /dev/null 2>&1
 for try in 1 2 3; do
   adb shell am start -n com.android.settings/.Settings > /dev/null 2>&1
   sleep 5
   dismiss_dialogs
   adb shell input tap $((W/2)) $((H*27/100)) > /dev/null 2>&1
   sleep 5
   dismiss_dialogs
   adb shell dumpsys input_method | grep -q 'mInputShown=true' && break
   adb shell am start -a android.intent.action.SENDTO -d sms:100 > /dev/null 2>&1
   sleep 6
   adb shell input tap $((W/2)) $((H*72/100)) > /dev/null 2>&1
   sleep 5
   dismiss_dialogs
   adb shell dumpsys input_method | grep -q 'mInputShown=true' && break
   sleep 3
 done
}

shot() { adb exec-out screencap -p > "$OUT/$1"; }

# Warm-up: the app writes its own defaults the first time it runs (English), so it is started
# once, then the seeded settings are written and the input method is restarted onto them.
open_field
shot "0-first-launch.png"

# 1) the Gboard preset, no saved rows and no custom page
seed ARABIC GBOARD ""
open_field
open_field   # the first Arabic switch after the app's own first run can land on English
shot "1-preset-gboard.png"
adb shell cat $PREFS > "$OUT/prefs-1.xml" 2>&1

# 2) the same letters saved by the Layout Editor
seed ARABIC GBOARD '    <string name="layout_rows_ARABIC">ضصثقفغعهخحجد|شسيبلاتنمكط|ذئءؤرىةوزظ</string>'
open_field
shot "2-saved-rows.png"
adb shell cat $PREFS > "$OUT/prefs-2.xml" 2>&1

# 3) a Custom Layouts letters page (newline separated rows)
seed ARABIC GBOARD '    <string name="custom_page_letters_ARABIC">ظ ط ذ د ز ر و ة ء ى&#10;ش س ي ب ل ا ت ن م ك&#10;ض ص ث ق ف غ ع ه خ ح</string>'
open_field
shot "3-custom-letters.png"
adb shell cat $PREFS > "$OUT/prefs-3.xml" 2>&1

# 4) the iOS preset, for comparison with the rows he knows
seed ARABIC IOS ""
open_field
shot "4-preset-ios.png"

adb shell dumpsys input_method | grep -E 'mCurMethodId|mInputShown' > "$OUT/state.txt" 2>&1
adb shell logcat -d | grep -i -E 'iosclone|AndroidRuntime|KSLatency' | tail -60 > "$OUT/logcat.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0

# run 36 pass
