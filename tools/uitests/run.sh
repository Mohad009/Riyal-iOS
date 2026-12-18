#!/bin/bash
# The UI tests (RiyalUITests) for one language, on the newest iPhone simulator: every
# test whose name ends in that language (testEnglish, testLargestTextArabic…), plus, with
# English, the tests that have no language of their own (the long-history timing).
# Run on a Mac runner from the repo's root after `xcodegen generate`:
#
#   tools/uitests/run.sh <en|ar> <result-bundle>
#
# Each walk keeps a screenshot per step; the result bundle holds them.
set -euo pipefail

lang=$1
result=$2
case $lang in
  en) word=English ;;
  ar) word=Arabic ;;
  *) echo "unknown language $lang"; exit 2 ;;
esac

only=()
for file in RiyalUITests/*.swift; do
  class=$(grep -oE 'final class [A-Za-z]+UITests' "$file" | awk '{print $3}' || true)
  [ -n "$class" ] || continue
  tests=$(grep -oE 'func test[A-Za-z]*\(' "$file" | sed 's/func //; s/(//' || true)
  for t in $tests; do
    if [[ $t == *English || $t == *Arabic ]]; then
      [[ $t == *$word ]] && only+=("-only-testing:RiyalUITests/$class/$t")
    elif [ "$lang" = en ]; then
      only+=("-only-testing:RiyalUITests/$class/$t")
    fi
  done
done
echo "${#only[@]} tests in $lang"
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
  "${only[@]}" test
