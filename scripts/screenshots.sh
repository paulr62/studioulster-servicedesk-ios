#!/bin/bash
# Captures every main screen with sample data on a small and a large iPhone simulator,
# in light mode, dark mode and the largest accessibility text size.
set -euo pipefail
APP="$1"; OUT="$2"; BUNDLE=com.studioulster.servicedesk
mkdir -p "$OUT"

pick() {  # $1 = space-separated device name preferences
  python3 - "$1" <<'PY'
import json, subprocess, sys
prefs = sys.argv[1].split('|')
data = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '-j']))
devs = [d for rt, ds in data['devices'].items() if 'iOS' in rt for d in ds]
for p in prefs:
    for d in devs:
        if d['name'] == p:
            print(d['udid'], d['name'], sep='\t'); sys.exit()
for d in devs:
    if d['name'].startswith('iPhone'):
        print(d['udid'], d['name'], sep='\t'); sys.exit()
sys.exit('no iPhone simulator')
PY
}

SMALL=$(pick "iPhone SE (3rd generation)|iPhone 16e|iPhone 17e|iPhone 13 mini")
LARGE=$(pick "iPhone 17 Pro Max|iPhone 16 Pro Max|iPhone 16 Plus|iPhone 17 Plus")
echo "Small: $SMALL"; echo "Large: $LARGE"

SCREENS="signin home tickets ticket new scan asset loans more"

shoot() {  # udid label appearance textsize screens
  local D=$1 L=$2 A=$3 T=$4 S=$5
  xcrun simctl ui "$D" appearance "$A"
  xcrun simctl ui "$D" content_size "$T"
  for s in $S; do
    xcrun simctl terminate "$D" "$BUNDLE" 2>/dev/null || true
    xcrun simctl launch "$D" "$BUNDLE" -screen "$s" >/dev/null
    sleep "${WAIT:-15}"
    xcrun simctl io "$D" screenshot --type=png "$OUT/${L}-${A}-${T}-${s}.png" >/dev/null 2>&1
    echo "shot ${L}-${A}-${T}-${s}"
  done
}

for entry in "small:$SMALL" "large:$LARGE"; do
  L=${entry%%:*}; rest=${entry#*:}; D=${rest%%$'\t'*}
  xcrun simctl boot "$D" 2>/dev/null || true
  xcrun simctl bootstatus "$D" -b >/dev/null
  xcrun simctl status_bar "$D" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
  xcrun simctl install "$D" "$APP"
  # First launch is slow (the simulator compiles and caches the app): warm it up before shooting.
  xcrun simctl launch "$D" "$BUNDLE" -screen home >/dev/null; sleep 45
  xcrun simctl terminate "$D" "$BUNDLE" || true
  shoot "$D" "$L" light large "$SCREENS"
  shoot "$D" "$L" dark large "$SCREENS"
  if [ "$L" = large ]; then
    shoot "$D" "$L" light accessibility-extra-extra-extra-large "home ticket scan asset"
  fi
  xcrun simctl shutdown "$D" || true
done
ls "$OUT" | wc -l
