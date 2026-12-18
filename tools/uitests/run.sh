#!/bin/bash
# The UI tests (RiyalUITests) for one language, on the newest iPhone simulator: every
# test whose name ends in that language (testEnglish, testLargestTextArabic…), plus, with
# English, the tests that have no language of their own (the long-history timing).
# Run on a Mac runner from the repo's root after `xcodegen generate`:
#
#   tools/uitests/run.sh <en|ar> <result-bundle> [<part> <parts>]
#
# With a part (1 to parts), only that part's test classes run, shared out by their
# measured time: CI runs the parts side by side so each job stays well inside its limit.
#
# Each walk keeps a screenshot per step; the result bundle holds them. A failed test runs
# once more (the simulator sometimes loses the app or a screenshot); it fails only twice.
set -euo pipefail

lang=$1
result=$2
part=${3:-1}
parts=${4:-1}
case $lang in
  en) word=English ;;
  ar) word=Arabic ;;
  *) echo "unknown language $lang"; exit 2 ;;
esac

# Each class's measured time in seconds (one language, CI's simulator); one not yet
# measured counts as 150. Parts are filled longest first, each class going to the part
# with the least so far, so the parts end close together.
mine=$(python3 - "$part" "$parts" RiyalUITests/*.swift <<'PY'
import re, sys
part, parts, files = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3:]
seconds = {"Settings": 650, "Home": 640, "Transactions": 480, "Plans": 380, "Accounts": 370,
           "Appearance": 370, "Analysis": 340, "Add": 300, "RecordSheet": 300,
           "SettingsPages": 300, "Data": 200, "Review": 150, "Subscriptions": 110,
           "AmountEntry": 70, "Setup": 65, "TransactionsTiming": 25, "NeedsCategory": 22}
classes = []
for f in files:
    m = re.search(r"final class ([A-Za-z]+)UITests", open(f).read())
    if m:
        name = m.group(1)
        short = name[:-4] if name.endswith("Walk") else name
        classes.append((seconds.get(short, 150), name + "UITests", f))
load = [0] * parts
for s, c, f in sorted(classes, key=lambda x: (-x[0], x[1])):
    i = load.index(min(load))
    load[i] += s
    if i == part - 1:
        print(c, f)
PY
)

only=()
while read -r class file; do
  [ -n "$class" ] || continue
  tests=$(grep -oE 'func test[A-Za-z]*\(' "$file" | sed 's/func //; s/(//' || true)
  for t in $tests; do
    if [[ $t == *English || $t == *Arabic ]]; then
      [[ $t == *$word ]] && only+=("-only-testing:RiyalUITests/$class/$t")
    elif [ "$lang" = en ]; then
      only+=("-only-testing:RiyalUITests/$class/$t")
    fi
  done
done <<< "$mine"
echo "${#only[@]} tests in $lang, part $part of $parts"
printf '  %s\n' "${only[@]#-only-testing:}"

# The on-screen keyboard, so a test taps the decimal pad's own keys.
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
udid=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted(devices, reverse=True):
    if ".iOS-" in runtime:
        for d in devices[runtime]:
            if d["name"].startswith("iPhone"):
                print(d["udid"]); sys.exit()
')
echo "Simulator: $udid"

xcodebuild -project Riyal.xcodeproj -scheme RiyalUITests \
  -destination "id=$udid" -derivedDataPath build-ui -resultBundlePath "$result" \
  -retry-tests-on-failure -test-iterations 2 \
  "${only[@]}" test
