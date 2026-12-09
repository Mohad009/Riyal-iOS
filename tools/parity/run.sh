#!/usr/bin/env bash
# Regenerates the parity corpus from Android's own engine.
#
#   tools/parity/run.sh            # ../Riyal next to this repo
#   RIYAL=/path/to/Riyal tools/parity/run.sh
#
# Needs a JDK (JAVA_HOME, 17+) and kotlinc on PATH or in KOTLINC. Compiles the engine's
# pure Kotlin files from the Android repo with a few stand-ins (stubs/, and an R class
# made from its resources), runs Corpus.kt over messages.txt, and writes
# RiyalEngine/Tests/RiyalEngineTests/Parity/expected.json. Nothing in the Android repo
# is changed.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
riyal="${RIYAL:-$repo/../Riyal}"
src="$riyal/app/src/main/java/com/alyaqdhan/riyal"
kotlinc="${KOTLINC:-kotlinc}"
build="$here/build"
out="$repo/RiyalEngine/Tests/RiyalEngineTests/Parity"

rm -rf "$build" && mkdir -p "$build/classes" "$out"
python3 "$here/make_r.py" "$riyal/app/src/main/res" "$build/R.kt"
python3 "$here/make_defaults.py" "$src/core/Prefs.kt" "$build/Defaults.kt"

"$kotlinc" -nowarn -include-runtime -d "$build/corpus.jar" \
    "$src"/core/{Money,Numerals,Currencies,Dates}.kt \
    "$src"/data/{SmsParser,Learning,AccountDiscovery,TemplateFields,WordLearner,Categorizer,Model,TransferMatcher,MoneySenders,Reversals,ReviewReason}.kt \
    "$here"/stubs/*.kt "$build/R.kt" "$build/Defaults.kt" "$here/Corpus.kt"

cp "$here/messages.txt" "$out/messages.txt"
"${JAVA_HOME:+$JAVA_HOME/bin/}java" -cp "$build/corpus.jar" CorpusKt "$out/messages.txt" "$out/expected.json"
echo "Android engine at $(git -C "$riyal" describe --tags --always 2>/dev/null || echo '?')"
