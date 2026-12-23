#!/usr/bin/env python3
"""Tests for convert.py:  python3 -m unittest discover -s tools/strings"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import convert  # noqa: E402


def xml(body):
    f = tempfile.NamedTemporaryFile("w", suffix=".xml", delete=False, encoding="utf-8")
    f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources xmlns:tools="http://schemas.android.com/tools">\n'
            + body + "\n</resources>\n")
    f.close()
    return f.name


SIX = "".join('<item quantity="%s">%%d رسائل</item>' % q for q in convert.ARABIC_FORMS)


class AaptText(unittest.TestCase):

    def test_escapes_are_read_as_android_reads_them(self):
        self.assertEqual(convert.aapt_text(r"Don\'t say \"hi\"\nnow\? \\ A"), "Don't say \"hi\"\nnow? \\ A")

    def test_whitespace_folds_outside_quotes_and_stays_inside(self):
        self.assertEqual(convert.aapt_text("  a \n   b  "), "a b")
        self.assertEqual(convert.aapt_text('"  a   b  "'), "  a   b  ")

    def test_entities_come_through_the_xml_parser(self):
        path = xml('<string name="x">Fish &amp; chips &lt;3</string>')
        self.assertEqual(convert.read(path), {"x": "Fish & chips <3"})


class Placeholders(unittest.TestCase):

    def test_one_conversion_letter_makes_a_placeholder(self):
        self.assertEqual(convert.placeholders("%1$ss, %2$dms and 50%%"), ["%1$s", "%2$d"])

    def test_android_placeholders_become_ios_ones(self):
        self.assertEqual(convert.ios_format("%1$s spent %2$d%% of %s, %d left, %3$dms"),
                         "%1$@ spent %2$lld%% of %@, %lld left, %3$lldms")


class Convert(unittest.TestCase):

    def test_a_string_and_a_plural_in_both_languages(self):
        en = convert.read(xml('<string name="hello">Hi %1$s</string>'
                              '<plurals name="count"><item quantity="one">%d message</item>'
                              '<item quantity="other">%d messages</item></plurals>'))
        ar = convert.read(xml('<string name="hello">مرحبا %1$s</string><plurals name="count">' + SIX + '</plurals>'))
        out = convert.convert(en, ar)
        self.assertEqual(out["sourceLanguage"], "en")
        hello = out["strings"]["hello"]["localizations"]
        self.assertEqual(hello["en"]["stringUnit"]["value"], "Hi %1$@")
        self.assertEqual(hello["ar"]["stringUnit"]["value"], "مرحبا %1$@")
        plural = out["strings"]["count"]["localizations"]
        self.assertEqual(plural["en"]["variations"]["plural"]["other"]["stringUnit"]["value"], "%lld messages")
        self.assertEqual(sorted(plural["ar"]["variations"]["plural"]), sorted(convert.ARABIC_FORMS))

    def test_a_form_may_leave_the_number_out(self):
        en = {"c": {"one": "%d day", "other": "%d days"}}
        ar = {"c": {f: ("يوم واحد" if f == "one" else "%d يوم") for f in convert.ARABIC_FORMS}}
        convert.convert(en, ar)

    def test_arabic_gets_its_own_quotes_and_its_percent_beside_the_number(self):
        out = convert.convert({"a": 'Leave "%1$s" at %2$d%%', "b": "%d%%"},
                              {"a": 'اترك "%1$s" عند %2$d%%', "b": "%d%%"})["strings"]
        value = lambda key, lang: out[key]["localizations"][lang]["stringUnit"]["value"]
        self.assertEqual(value("a", "ar"), "اترك «%1$@» عند \u2066%2$lld%%\u2069")
        self.assertEqual(value("a", "en"), 'Leave "%1$@" at %2$lld%%')
        # No letter to turn it round, so nothing round it.
        self.assertEqual(value("b", "ar"), "%lld%%")

    def test_differences_between_the_languages_stop_it(self):
        with self.assertRaisesRegex(ValueError, "only in English"):
            convert.convert({"a": "A", "b": "B"}, {"a": "أ"})
        with self.assertRaisesRegex(ValueError, "English"):
            convert.convert({"a": "%1$s and %2$d"}, {"a": "%1$s"})
        with self.assertRaisesRegex(ValueError, "lacks"):
            convert.convert({"c": {"one": "%d", "other": "%d"}}, {"c": {"one": "%d", "other": "%d"}})
        with self.assertRaisesRegex(ValueError, "IOS.xcstrings"):
            convert.convert({"a": "A"}, {"a": "أ"}, ios_keys=["a"])


class RealFiles(unittest.TestCase):
    """Android's own files, when the repo is beside this one."""

    res = os.path.join(os.path.dirname(__file__), "..", "..", "..", "Riyal", "app", "src", "main", "res")

    @unittest.skipUnless(os.path.isdir(res), "../Riyal not checked out")
    def test_androids_strings_convert_cleanly(self):
        out = convert.convert(convert.read(os.path.join(self.res, "values", "strings.xml")),
                              convert.read(os.path.join(self.res, "values-ar", "strings.xml")))
        self.assertGreater(len(out["strings"]), 1000)
        for name, s in out["strings"].items():
            for lang in ("en", "ar"):
                text = str(s["localizations"][lang])
                self.assertNotRegex(text, r"%(\d+\$)?[sd]", name)


if __name__ == "__main__":
    unittest.main()
