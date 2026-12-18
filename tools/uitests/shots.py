#!/usr/bin/env python3
"""Names the walk's exported screenshots by their steps and drops the screen recordings.

xcresulttool exports attachments under random names with a manifest.json; this renames
each PNG to its attachment's name (walk-language-step) and removes everything else but the
log, so the artifact is small and can be browsed by name.
Usage: shots.py <exported folder>
"""
import json
import os
import sys

folder = sys.argv[1]
manifest = os.path.join(folder, "manifest.json")
kept = set()
if os.path.exists(manifest):
    with open(manifest) as f:
        tests = json.load(f)
    for test in tests:
        for a in test.get("attachments", []):
            src = a["exportedFileName"]
            if not src.endswith(".png"):
                continue
            name = a.get("suggestedHumanReadableName", src).split("_0_")[0].replace("/", "-")
            if not name.endswith(".png"):
                name += ".png"
            os.replace(os.path.join(folder, src), os.path.join(folder, name))
            kept.add(name)
for entry in os.listdir(folder):
    if entry not in kept and entry != "ui.log":
        path = os.path.join(folder, entry)
        if os.path.isfile(path):
            os.remove(path)
print(f"{len(kept)} screenshots kept")
