"""Tests for source.py (python3 -m unittest discover -s tools/release)."""

import json
import os
import plistlib
import tempfile
import unittest
import zipfile

import source

CHANGELOG = """Intro line.

<!-- release: 1.0.1 2026-12-19 -->
# What's Changed

## Updates through SideStore
Add the source once.

<!-- lang:ar -->
# ما الجديد

## تحديثات
نص.

<!-- release: 0.1.0 2026-12-10 -->
# What's Changed

## First
Old.

<!-- lang:ar -->
# ما الجديد
قديم.
"""


def make_ipa(path, version, build, widget=True, privacy=None):
    app = {
        "CFBundleIdentifier": "com.example.riyal",
        "CFBundleDisplayName": "Riyal",
        "CFBundleName": "Riyal",
        "CFBundleShortVersionString": version,
        "CFBundleVersion": str(build),
        "MinimumOSVersion": "17.0",
    }
    app.update(privacy or {})
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("Payload/Riyal.app/Info.plist", plistlib.dumps(app, fmt=plistlib.FMT_BINARY))
        z.writestr("Payload/Riyal.app/Riyal", b"binary")
        if widget:
            ext = {"CFBundleIdentifier": "com.example.riyal.widget", "CFBundleShortVersionString": version,
                   "CFBundleVersion": str(build), "NSWidgetUsageDescription": "From the widget."}
            z.writestr("Payload/Riyal.app/PlugIns/RiyalWidget.appex/Info.plist", plistlib.dumps(ext))


class SourceTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.d = self.dir.name
        self.changelog = self.path("Changelog.md", CHANGELOG)
        self.project = self.path("project.yml", '    MARKETING_VERSION: "1.0.1"\n    CURRENT_PROJECT_VERSION: "5"\n')
        self.ent = self.path("app.plist", plistlib.dumps({
            "com.apple.security.application-groups": ["group.com.example.riyal"],
            "application-identifier": "ABC.com.example.riyal",
        }).decode())

    def tearDown(self):
        self.dir.cleanup()

    def path(self, name, text=None):
        p = os.path.join(self.d, name)
        if text is not None:
            with open(p, "w", encoding="utf-8") as f:
                f.write(text)
        return p

    def write(self, ipa, tag, **extra):
        out = self.path("source.json")
        argv = ["write", "--ipa", ipa, "--tag", tag, "--repo", "owner/Riyal-iOS",
                "--changelog", self.changelog, "--entitlements", self.ent,
                "--date", "2026-12-19T12:00:00Z", "--out", out]
        for k, v in extra.items():
            argv += ["--" + k.replace("_", "-"), v]
        source.main(argv)
        with open(out, encoding="utf-8") as f:
            return json.load(f)

    def test_first_source_seeds_the_release_before_it(self):
        old = self.path("old.ipa"); make_ipa(old, "0.1.0", 4)
        new = self.path("new.ipa"); make_ipa(new, "1.0.1", 5)
        release = self.path("release.json", json.dumps({
            "tagName": "v1.0.0", "name": "Riyal for iPhone 1.0.0", "publishedAt": "2026-12-19T15:21:45Z",
            "assets": [{"name": "Riyal.ipa"}]}))
        s = self.write(new, "v1.0.1", previous_ipa=old, previous_release=release)
        app = s["apps"][0]
        self.assertEqual(app["bundleIdentifier"], "com.example.riyal")
        self.assertEqual([(v["version"], v["buildVersion"]) for v in app["versions"]], [("1.0.1", "5"), ("0.1.0", "4")])
        newest, seeded = app["versions"]
        self.assertEqual(newest["downloadURL"], "https://github.com/owner/Riyal-iOS/releases/download/v1.0.1/Riyal.ipa")
        self.assertEqual(seeded["downloadURL"], "https://github.com/owner/Riyal-iOS/releases/download/v1.0.0/Riyal.ipa")
        self.assertEqual(newest["minOSVersion"], "17.0")
        self.assertEqual(newest["size"], os.path.getsize(new))
        self.assertEqual(len(newest["sha256"]), 64)
        self.assertIn("Updates through SideStore", newest["localizedDescription"])
        self.assertNotIn("#", newest["localizedDescription"])
        self.assertEqual(source.plain("# What's Changed\n\n## Title\nOne line\nwrapped.\n\n## More\n- a\n  b\n- c\n"),
                         "Title\nOne line wrapped.\n\nMore\n- a b\n- c")
        self.assertNotIn("نص", newest["localizedDescription"])
        self.assertEqual(app["appPermissions"]["entitlements"], ["com.apple.security.application-groups"])
        self.assertEqual(app["appPermissions"]["privacy"], {"NSWidgetUsageDescription": "From the widget."})
        self.assertEqual(app["iconURL"], "https://raw.githubusercontent.com/owner/Riyal-iOS/v1.0.1/" + source.ICON_PATH)
        self.assertEqual(app["version"], "1.0.1")
        self.assertEqual(source.check(s), [])

    def test_later_source_carries_the_earlier_versions(self):
        first = self.path("first.ipa"); make_ipa(first, "1.0.1", 5)
        prev = self.write(first, "v1.0.1")
        prev_path = self.path("prev.json", json.dumps(prev))
        second = self.path("second.ipa"); make_ipa(second, "1.0.2", 6)
        with open(self.changelog, "a", encoding="utf-8") as f:
            f.write("\n<!-- release: 1.0.2 2026-12-20 -->\n# What's Changed\nMore.\n<!-- lang:ar -->\nالمزيد.\n")
        s = self.write(second, "v1.0.2", previous=prev_path)
        self.assertEqual([v["buildVersion"] for v in s["apps"][0]["versions"]], ["6", "5"])

    def test_tag_must_match_the_apps_version(self):
        ipa = self.path("a.ipa"); make_ipa(ipa, "1.0.1", 5)
        with self.assertRaises(SystemExit) as e:
            self.write(ipa, "v1.0.2")
        self.assertIn("does not match", str(e.exception))

    def test_a_version_without_a_changelog_entry_stops(self):
        ipa = self.path("a.ipa"); make_ipa(ipa, "2.0.0", 9)
        with self.assertRaises(SystemExit) as e:
            self.write(ipa, "v2.0.0")
        self.assertIn("no entry", str(e.exception))

    def test_a_build_number_that_does_not_go_up_stops(self):
        first = self.path("first.ipa"); make_ipa(first, "1.0.1", 5)
        prev_path = self.path("prev.json", json.dumps(self.write(first, "v1.0.1")))
        again = self.path("again.ipa"); make_ipa(again, "0.1.0", 5)
        with self.assertRaises(SystemExit) as e:
            self.write(again, "v0.1.0", previous=prev_path)
        self.assertIn("newest first", str(e.exception))

    def test_next_build(self):
        self.assertEqual(source.next_build(5, None, None), 5)
        old = self.path("old.ipa"); make_ipa(old, "0.1.0", 4)
        self.assertEqual(source.next_build(5, None, old), 5)
        self.assertEqual(source.next_build(3, None, old), 5)
        prev = {"apps": [{"versions": [{"buildVersion": "9"}]}]}
        self.assertEqual(source.next_build(5, prev, old), 10)
        self.assertEqual(source.project_build(self.project), 5)
        self.assertEqual(source.project_version(self.project), "1.0.1")

    def test_check_finds_what_sidestore_would_refuse(self):
        bad = {"name": "x", "apps": [{"name": "R", "bundleIdentifier": "b", "developerName": "d",
                                      "localizedDescription": "l", "iconURL": "http://x",
                                      "versions": [{"version": "1", "buildVersion": "2", "date": "2026-12-19T12:00:00.5Z",
                                                    "downloadURL": "https://x", "size": "3"}]}]}
        problems = source.check(bad)
        self.assertTrue(any("size" in p for p in problems))
        self.assertTrue(any("date" in p for p in problems))
        self.assertTrue(any("iconURL" in p for p in problems))

    def test_notes(self):
        msg = self.path("msg.txt", "M19: check the Update.\n")
        import io, contextlib
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            source.main(["notes", "--tag", "v1.0.1", "--changelog", self.changelog, "--message", msg])
        text = out.getvalue()
        self.assertTrue(text.startswith("M19: check the Update."))
        self.assertIn("## Updates through SideStore", text)
        self.assertNotIn("What's Changed", text)
        self.assertIn("source.json", text)


if __name__ == "__main__":
    unittest.main()
