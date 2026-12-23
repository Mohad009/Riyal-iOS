#!/bin/bash
# Screenshots of every tab on the made-up demo store (M16), for checking the layout on
# iPhones nobody here owns. Run on a Mac runner after building the app for the simulator:
#
#   tools/screenshots/shoot.sh <slot> <Riyal.app> <out-dir>
#
# PAGES in the environment names the only pictures wanted ("record addExpense"), to look
# again at one thing in a few minutes; empty takes them all.
#
# <slot> is se, mid or max: the smallest iPhone, a 6.1" with Dynamic Island, a Pro Max;
# with -en or -ar after it, in that language alone, so two jobs share an iPhone's pictures.
# The Pro Max is shot at the standard text size only: the largest one breaks sooner on the others.
# The first device type the runtime has from the slot's list is used. Each tab, and the
# pages and sheets -RiyalOpen names, is shot in
# light and dark, English and Arabic, at the standard text size and the largest. The app
# opens with -RiyalDemo, its own throwaway store: no real data can reach a screenshot.
# The empty store (-RiyalEmpty) is shot too: every tab and the setup, as a new user has them.
set -euo pipefail

slot=${1%-*}
langs="en ar"
case $1 in *-en | *-ar) langs=${1#*-} ;; esac
sizes="large accessibility-extra-extra-extra-large"
[ "$slot" != max ] || sizes=large
app=$2
out=$3
mkdir -p "$out"

case $slot in
  se)  wanted=("iPhone SE (3rd generation)" "iPhone SE (2nd generation)" "iPhone 17e" "iPhone 16e") ;;
  mid) wanted=("iPhone 16" "iPhone 15" "iPhone 17") ;;
  max) wanted=("iPhone 17 Pro Max" "iPhone 16 Pro Max" "iPhone 18 Pro Max") ;;
  *) echo "unknown slot $slot"; exit 2 ;;
esac

# Newest first. A runner can have two of one version: iOS 27.2 came once for the folding
# iPhone alone, which takes none of these.
runtimes=$(xcrun simctl list runtimes available --json | python3 -c '
import json, sys
rts = [r for r in json.load(sys.stdin)["runtimes"] if "iOS" in r["identifier"]]
for r in sorted(rts, key=lambda r: [int(x) for x in r["version"].split(".")], reverse=True):
    print(r["identifier"])')
types=$(xcrun simctl list devicetypes --json)
udid=""
for name in "${wanted[@]}"; do
  id=$(echo "$types" | python3 -c '
import json, sys
name = sys.argv[1]
for t in json.load(sys.stdin)["devicetypes"]:
    if t["name"] == name:
        print(t["identifier"])' "$name")
  [ -n "$id" ] || continue
  # A device type a runtime doesn't support fails here; try the next.
  for runtime in $runtimes; do
    if udid=$(xcrun simctl create "shots-$slot" "$id" "$runtime" 2> /dev/null); then
      device_name=$name
      break 2
    fi
    udid=""
  done
done
[ -n "$udid" ] || { echo "none of ${wanted[*]} on this runner, which has:" $runtimes; exit 1; }
echo "Slot $slot: $device_name on $runtime"

xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b > /dev/null
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$udid" "$app"
bundle=com.mohad009.riyal
tag=$(echo "$device_name" | tr -cd '[:alnum:]')

# One shot: the app launched afresh with these arguments, given time for the splash, the
# figures rolling in and whatever it opens, then written under this name.
shoot() { # name, seconds, arguments…
  local name=$1 wait=$2
  shift 2
  if [ -n "${PAGES:-}" ]; then
    case " $PAGES " in *" $name "*) ;; *) return 0 ;; esac
  fi
  xcrun simctl terminate "$udid" "$bundle" 2> /dev/null || true
  xcrun simctl launch "$udid" "$bundle" -RiyalDemo "$@" \
    -AppleLanguages "($lang)" -AppleLocale "$locale" > /dev/null
  sleep "$wait"
  local picture=$out/$tag-$appearance-$short-$lang-$name.png
  for again in 1 2 3; do
    xcrun simctl io "$udid" screenshot --type=png "$picture" > /dev/null
    blank "$picture" || break
    echo "$name ($appearance $short $lang): still the launch screen, shot again"
    sleep 6
  done
}

# Nothing but the launch screen's one colour: a runner slow enough to be still opening the
# app. Such a picture packs into far fewer bytes a pixel than any page does.
blank() {
  python3 -c '
import os, struct, sys
with open(sys.argv[1], "rb") as f:
    width, height = struct.unpack(">II", f.read(24)[16:])
sys.exit(0 if os.path.getsize(sys.argv[1]) < 0.032 * width * height else 1)' "$1"
}

for appearance in light dark; do
  xcrun simctl ui "$udid" appearance "$appearance"
  for size in $sizes; do
    xcrun simctl ui "$udid" content_size "$size"
    short=$([ "$size" = large ] && echo std || echo ax5)
    for lang in $langs; do
      locale=$([ "$lang" = en ] && echo en_OM || echo ar_OM)
      for tab in home transactions analysis accounts settings; do
        shoot "$tab" 8 -RiyalTab "$tab"
      done
      # Pages and sheets opened from Home (M17): Review, Needs a category, Add; and
      # Subscriptions, where the colours of a notice are (M22).
      for page in review needsCategory add subscriptions; do
        shoot "$page" 9 -RiyalTab home -RiyalOpen "$page"
      done
      # A sender Riyal doesn't know, asked about on Home; Add in its kinds' colours, and a
      # record's sheet, where the category picker opens on the chosen one (M22).
      for page in newSender addExpense addIncome; do
        shoot "$page" 9 -RiyalTab home -RiyalOpen "$page"
      done
      shoot record 10 -RiyalTab transactions -RiyalOpen record
      # Past Analysis's first screen, and the setup's first question on the made-up messages.
      shoot insights 11 -RiyalTab analysis -RiyalOpen insights
      shoot question 12 -RiyalFresh -RiyalSetup questions
      [ "$short" = ax5 ] || shoot welcome 7 -RiyalFresh
      # Nothing in the store, as on a phone Riyal was just installed on (M21): every tab,
      # and the setup's steps with nothing brought in. In one appearance per text size:
      # the colours are the full store's.
      if { [ "$appearance" = dark ] && [ "$short" = std ]; } || { [ "$appearance" = light ] && [ "$short" = ax5 ]; }; then
        for tab in home transactions analysis accounts settings; do
          shoot "empty-$tab" 7 -RiyalEmpty -RiyalTab "$tab"
        done
        for step in history capture done; do
          shoot "empty-setup-$step" 7 -RiyalEmpty -RiyalSetup "$step"
        done
        shoot setup-newSender 8 -RiyalEmpty -RiyalSetup accounts -RiyalOpen newSender
        shoot empty-newSender 8 -RiyalEmpty -RiyalTab home -RiyalOpen newSender
        shoot addTransfer 9 -RiyalTab home -RiyalOpen addTransfer
        # The plans' sheets, live capture's guide and what it handed over; the pages under
        # Settings and a category's; the filter on, and a notice over the tabs.
        for page in budget goal liveCapture captured lists categories deleted category filtered; do
          shoot "$page" 9 -RiyalTab home -RiyalOpen "$page"
        done
        shoot notice 6 -RiyalTab transactions -RiyalOpen notice
        for part in places stats; do
          shoot "$part" 11 -RiyalTab analysis -RiyalOpen "$part"
        done
      fi
    done
  done
done

xcrun simctl shutdown "$udid"
xcrun simctl delete "$udid"
ls "$out" | wc -l
