#!/bin/bash
# Drive Aurora Store on the emulator: welcome -> anonymous session -> search Gboard -> open the app page.
set +e
OUT=results/aurora2
mkdir -p "$OUT"
adb root; sleep 3; adb wait-for-device
SIZE=$(adb shell wm size | tr -d '\r' | awk -F': ' '{print $2}' | tail -1)
echo "size=$SIZE" > "$OUT/env.txt"
adb shell getprop ro.product.cpu.abi >> "$OUT/env.txt"

dump() {
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1
  adb shell cat /sdcard/u.xml > "$OUT/$1.xml" 2>/dev/null
  adb exec-out screencap -p > "$OUT/$1.png"
}

pick() {
  python3 - "$@" <<'PY'
import sys, re
import xml.etree.ElementTree as ET
path = sys.argv[1]; wants = [w.lower() for w in sys.argv[2:]]
try:
    root = ET.parse(path).getroot()
except Exception as e:
    print('none parse:' + str(e)); sys.exit(0)
best = None
for n in root.iter('node'):
    txt = ((n.get('text') or '') + ' ' + (n.get('content-desc') or '')).strip()
    low = txt.lower()
    if not low: continue
    for i, w in enumerate(wants):
        if w in low:
            b = re.findall(r'\d+', n.get('bounds', ''))
            if len(b) == 4:
                x = (int(b[0]) + int(b[2])) // 2
                y = (int(b[1]) + int(b[3])) // 2
                if best is None or i < best[0]:
                    best = (i, x, y, txt[:40])
if best:
    print('%d %d %s' % (best[1], best[2], best[3]))
else:
    print('none')
PY
}

tap_if() {
  local tag="$1"; shift
  dump "$tag"
  local r
  r=$(pick "$OUT/$tag.xml" "$@")
  case "$r" in
    none*) echo "$tag: none of $*" >> "$OUT/steps.txt"; return 1;;
  esac
  local x y label
  x=$(echo "$r" | awk '{print $1}'); y=$(echo "$r" | awk '{print $2}'); label=$(echo "$r" | cut -d' ' -f3-)
  echo "$tag: tap $x,$y ($label)" >> "$OUT/steps.txt"
  adb shell input tap "$x" "$y"
  sleep 3
  return 0
}

adb install -r aurora.apk >> "$OUT/env.txt" 2>&1
ACT=$(adb shell cmd package resolve-activity --brief com.aurora.store | tr -d '\r' | tail -1)
echo "activity=$ACT" >> "$OUT/env.txt"
adb shell am start -n "$ACT" > "$OUT/launch.txt" 2>&1
sleep 18
dump 01-welcome
tap_if 02-skip "skip" "next"
sleep 8
dump 03-login
tap_if 04-anon "anonymous"
for i in 1 2 3 4 5 6; do
  sleep 5
  dump "05-session-$i"
done
tap_if 06-continue "continue" "got it" "allow" "ok"
sleep 5
dump 07-home
tap_if 08-search "search"
sleep 4
adb shell input text "gboard"
sleep 4
adb shell input keyevent 66
sleep 12
dump 09-results
tap_if 10-open "gboard - the google keyboard" "gboard"
sleep 12
dump 11-app
adb shell logcat -d | grep -i -E 'aurora|FATAL|error' | tail -40 > "$OUT/logcat.txt" 2>&1
echo done > "$OUT/done.txt"
exit 0
