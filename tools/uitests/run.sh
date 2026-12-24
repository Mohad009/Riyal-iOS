#!/bin/bash
# The UI tests (RiyalUITests) for one language, on the newest iPhone simulator: every
# test whose name ends in that language (testEnglish, testLargestTextArabic…), plus, with
# English, the tests that have no language of their own (the long-history timing).
# Run on a Mac runner from the repo's root, on the products of `build-for-testing` if
# build-ui/Build/Products holds them (CI builds them once, with the Xcode of the releases),
# else after `xcodegen generate`:
#
#   tools/uitests/run.sh <en|ar> <result-bundle> [<part> <parts>]
#
# With a part (1 to parts), only that part's test classes run, shared out by their
# measured time: CI runs the parts side by side so each job stays well inside its limit.
#
# TESTS="Design Plans" in the environment runs those classes only (their names, with or
# without Walk and UITests). The simulator's screen is then recorded to ui-screen.mp4 beside
# the result bundle, for what only shows between two pictures (M23); the log says when it began.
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
import os, re, sys
part, parts, files = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3:]
seconds = {"Settings": 650, "Add": 650, "Home": 640, "Plans": 500, "Transactions": 480,
           "RecordSheet": 420, "Accounts": 400, "SettingsPages": 400, "Appearance": 370,
           "Analysis": 340, "Data": 290, "Subscriptions": 170, "Review": 150,
           "AmountEntry": 70, "Setup": 70, "Design": 200, "Picker": 400, "TransactionsTiming": 30, "NeedsCategory": 22}
wanted = {re.sub(r"(Walk)?(UITests)?$", "", t) for t in os.environ.get("TESTS", "").replace(",", " ").split()}
classes = []
for f in files:
    m = re.search(r"final class ([A-Za-z]+)UITests", open(f).read())
    if m:
        name = m.group(1)
        short = name[:-4] if name.endswith("Walk") else name
        if wanted and short not in wanted:
            continue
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
            # Not the folding one: no layout of its own yet.
            if d["name"].startswith("iPhone") and "Duo" not in d["name"]:
                print(d["udid"], runtime.split(".")[-1], d["name"]); sys.exit()
')
echo "Simulator: $udid"
udid=${udid%% *}

built=$(ls build-ui/Build/Products/*.xctestrun 2> /dev/null | head -1 || true)
if [ -n "$built" ]; then
  how=(-xctestrun "$built") action=test-without-building
else
  how=(-project Riyal.xcodeproj -scheme RiyalUITests) action=test
fi
if [ -n "${TESTS:-}" ]; then
  xcrun simctl boot "$udid" 2> /dev/null || true
  xcrun simctl bootstatus "$udid" -b > /dev/null
  xcrun simctl io "$udid" recordVideo --codec=h264 --force "$(dirname "$result")/ui-screen.mp4" 2> recording.log &
  recorder=$!
  for _ in $(seq 30); do grep -q "Recording started" recording.log && break; sleep 0.2; done
  echo "Recording since $(python3 -c 'import time; print(f"{time.time():.3f}")')"
fi
status=0
xcodebuild "${how[@]}" \
  -destination "id=$udid" -derivedDataPath build-ui -resultBundlePath "$result" \
  -retry-tests-on-failure -test-iterations 2 \
  "${only[@]}" "$action" || status=$?
if [ -n "${recorder:-}" ]; then
  # An interrupt, not a kill: it writes the file's end then.
  kill -INT "$recorder" || true
  wait "$recorder" || true
fi
exit $status
