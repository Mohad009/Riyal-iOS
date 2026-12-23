#!/usr/bin/env python3
"""Android strings.xml (English and Arabic) -> Localizable.xcstrings, the app's string
catalogue. Generated, never edited by hand: run again when Android's strings change.

    tools/strings/convert.py [--riyal ../Riyal] [--out Riyal/Resources/Localizable.xcstrings]

- Keys are Android's resource names; English is the source language.
- Text is read as aapt reads it: XML entities, then \\' \\" \\n \\t \\\\ \\@ \\? \\uXXXX,
  unescaped double quotes dropped (whitespace kept inside them), and outside them runs of
  whitespace folded to one space and the ends trimmed.
- Placeholders: %s and %1$s become %@ and %1$@; %d and %1$d become %lld and %1$lld
  (a Swift Int is 64-bit). %% stays.
- Arabic is set as Arabic is: straight quotes become «», and a percent sign stays on the
  right of its number, as iOS writes it (after an Arabic letter it lands on the left).
- <plurals> become plural variations: one/other in English, all six forms in Arabic.
- Fails if the two languages do not hold the same names, if a string's placeholders
  differ between them, if an Arabic plural lacks a form, or if a key is also in the
  hand-written IOS.xcstrings.
"""
import argparse
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

ARABIC_FORMS = ["zero", "one", "two", "few", "many", "other"]
PLACEHOLDER = re.compile(r"%(\d+\$)?([sd])")
# A Java format specifier: one conversion letter ("%1$ss" is %1$s and an "s").
ANY_PLACEHOLDER = re.compile(r"%(\d+\$)?[-#+ 0,(]*\d*(?:\.\d+)?[a-zA-Z@]|%%")


def aapt_text(raw):
    """A resource's text as Android shows it."""
    out = []
    quoted = False
    space = False  # a run of whitespace outside quotes, not yet written
    i = 0
    while i < len(raw):
        c = raw[i]
        if c == "\\" and i + 1 < len(raw):
            n = raw[i + 1]
            if n == "u" and re.match(r"[0-9a-fA-F]{4}", raw[i + 2:i + 6]):
                ch, i = chr(int(raw[i + 2:i + 6], 16)), i + 6
            else:
                ch, i = {"n": "\n", "t": "\t"}.get(n, n), i + 2
            if space:
                out.append(" ")
                space = False
            out.append(ch)
            continue
        if c == '"':
            quoted = not quoted
        elif not quoted and c.isspace():
            space = bool(out)
        else:
            if space:
                out.append(" ")
                space = False
            out.append(c)
        i += 1
    return "".join(out)


def ios_format(text):
    return PLACEHOLDER.sub(lambda m: "%" + (m.group(1) or "") + ("@" if m.group(2) == "s" else "lld"), text)


ARABIC_LETTER = re.compile("[\u0621-\u064A]")
QUOTED = re.compile('"([^"]*)"')
PERCENTAGE = re.compile(r"%(?:\d+\$)?(?:lld|d)%%")


def arabic_type(text):
    """Arabic text with Arabic's own quotes, and each percentage read left to right on its own.
    An isolate, not a mark on either side: iOS isolates what is put into a sentence, so in
    "%1$@ · 5% of..." a mark was the line's first letter and turned the whole line round."""
    text = QUOTED.sub("«\\1»", text)
    if not ARABIC_LETTER.search(text):
        return text
    return PERCENTAGE.sub(lambda m: "\u2066" + m.group(0) + "\u2069", text)


def placeholders(text):
    return sorted(m.group(0) for m in ANY_PLACEHOLDER.finditer(text) if m.group(0) != "%%")


def read(path):
    """name -> str, or name -> {quantity: str} for plurals; in file order."""
    root = ET.parse(path).getroot()
    out = {}
    for el in root:
        name = el.get("name")
        if el.tag == "string":
            out[name] = aapt_text("".join(el.itertext()))
        elif el.tag == "plurals":
            out[name] = {item.get("quantity"): aapt_text("".join(item.itertext())) for item in el if item.tag == "item"}
    return out


def unit(value):
    return {"stringUnit": {"state": "translated", "value": ios_format(value)}}


def localization(value, typeset=lambda text: text):
    if isinstance(value, dict):
        return {"variations": {"plural": {q: unit(typeset(v)) for q, v in value.items()}}}
    return unit(typeset(value))


def convert(en, ar, ios_keys=()):
    problems = []
    if set(en) != set(ar):
        problems.append("only in English: %s" % sorted(set(en) - set(ar)))
        problems.append("only in Arabic: %s" % sorted(set(ar) - set(en)))
    for name in sorted(set(en) & set(ios_keys)):
        problems.append("%s is in both Localizable and IOS.xcstrings" % name)
    for name in sorted(set(en) & set(ar)):
        e, a = en[name], ar[name]
        if isinstance(e, dict) != isinstance(a, dict):
            problems.append("%s: a plural in one language only" % name)
            continue
        if isinstance(a, dict):
            missing = [f for f in ARABIC_FORMS if f not in a]
            if missing:
                problems.append("%s: Arabic plural lacks %s" % (name, missing))
            want = placeholders(e["other"])
            for q, v in list(e.items()) + list(a.items()):
                # A form may leave the number out ("one" written as a word), never add one.
                if not set(placeholders(v)) <= set(want):
                    problems.append("%s/%s: placeholders %s, English other has %s" % (name, q, placeholders(v), want))
        elif placeholders(e) != placeholders(a):
            problems.append("%s: English %s, Arabic %s" % (name, placeholders(e), placeholders(a)))
    if problems:
        raise ValueError("\n".join(problems))
    strings = {}
    for name in sorted(en):
        strings[name] = {
            "extractionState": "manual",
            "localizations": {"ar": localization(ar[name], arabic_type), "en": localization(en[name])},
        }
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    repo = os.path.dirname(os.path.dirname(here))
    p = argparse.ArgumentParser()
    p.add_argument("--riyal", default=os.path.join(repo, "..", "Riyal"))
    p.add_argument("--out", default=os.path.join(repo, "Riyal", "Resources", "Localizable.xcstrings"))
    args = p.parse_args()
    res = os.path.join(args.riyal, "app", "src", "main", "res")
    ios_path = os.path.join(os.path.dirname(args.out), "IOS.xcstrings")
    ios_keys = json.load(open(ios_path, encoding="utf-8"))["strings"].keys() if os.path.exists(ios_path) else ()
    try:
        catalogue = convert(read(os.path.join(res, "values", "strings.xml")),
                            read(os.path.join(res, "values-ar", "strings.xml")), ios_keys)
    except ValueError as e:
        sys.exit("not converted:\n" + str(e))
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(catalogue, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    print("%d strings -> %s" % (len(catalogue["strings"]), args.out))


if __name__ == "__main__":
    main()
