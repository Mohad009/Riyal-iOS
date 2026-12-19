#!/usr/bin/env python3
"""The SideStore source (`source.json`) of a Riyal release (M19).

SideStore reads AltStore's source format: https://faq.altstore.io/developers/make-a-source
(keys checked against SideStore's own decoder, AltStore/Core/Model/StoreApp.swift,
AppVersion.swift and Source.swift on its `develop` branch, 2026-12-19). SideStore offers an
Update when the first entry of an app's `versions` differs from what is installed, so the
newest release comes first and every published build has a new build number.

Everything about the build is read from the `.ipa` itself (bundle id, version, build, min
iOS, privacy strings), so the source can't disagree with what it points to. Earlier
releases are carried over from the previous release's `source.json`, or, the first time,
read from the previous release's `.ipa` (v1.0.0 was published before there was a source).

    source.py next-build --project project.yml [--previous source.json] [--previous-ipa Riyal.ipa]
    source.py write --ipa Riyal.ipa --tag v1.0.1 --repo owner/name --changelog Changelog.md
              --entitlements app.plist [widget.plist] [--previous source.json]
              [--previous-ipa Riyal.ipa --previous-release release.json] --out source.json
    source.py notes --tag v1.0.1 --changelog Changelog.md [--message tag-message.txt]
    source.py check source.json
"""

import argparse
import hashlib
import json
import plistlib
import re
import sys
import zipfile
from datetime import datetime, timezone

SOURCE_NAME = "Riyal for iPhone"
SUBTITLE = "Your bank messages become records."
DESCRIPTION = (
    "An expense tracker for Oman that builds its records from bank SMS: no bank login, no "
    "typing, nothing uploaded. English and Arabic, light and dark."
)
TINT = "#007AFF"  # the system blue, the app's accent
ICON_PATH = "Riyal/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
IPA_NAME = "Riyal.ipa"

# Signed by the installer's own account, so never listed (AltStore's docs).
NOT_LISTED = {
    "application-identifier",
    "com.apple.developer.team-identifier",
    "get-task-allow",
    "keychain-access-groups",
}

REQUIRED_SOURCE = ["name", "apps"]
REQUIRED_APP = ["name", "bundleIdentifier", "developerName", "localizedDescription", "iconURL", "versions"]
REQUIRED_VERSION = ["version", "buildVersion", "date", "downloadURL", "size"]


# --- reading the build -------------------------------------------------------------------

def ipa_plists(path):
    """The Info.plist of the app and of each extension inside it, the app's first."""
    with zipfile.ZipFile(path) as z:
        names = [n for n in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/(PlugIns/[^/]+\.appex/)?Info\.plist", n)]
        names.sort(key=lambda n: ("PlugIns/" in n, n))
        if not names or "PlugIns/" in names[0]:
            raise SystemExit(f"{path}: no Payload/*.app/Info.plist")
        return [plistlib.loads(z.read(n)) for n in names]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def file_size(path):
    with open(path, "rb") as f:
        f.seek(0, 2)
        return f.tell()


def privacy(plists):
    out = {}
    for info in plists:
        for key, value in info.items():
            if key.startswith("NS") and key.endswith("UsageDescription"):
                out.setdefault(key, value)
    return out


def entitlements(paths):
    """Every entitlement the app and its extensions are signed with, in a stable order."""
    keys = set()
    for path in paths:
        with open(path, "rb") as f:
            data = f.read()
        if data.strip():
            keys.update(plistlib.loads(data).keys())
    return sorted(keys - NOT_LISTED)


def project_build(project_yml):
    with open(project_yml, encoding="utf-8") as f:
        m = re.search(r'^\s*CURRENT_PROJECT_VERSION:\s*"?(\d+)"?\s*$', f.read(), re.M)
    if not m:
        raise SystemExit(f"{project_yml}: no CURRENT_PROJECT_VERSION")
    return int(m.group(1))


def project_version(project_yml):
    with open(project_yml, encoding="utf-8") as f:
        m = re.search(r'^\s*MARKETING_VERSION:\s*"?([0-9.]+)"?\s*$', f.read(), re.M)
    if not m:
        raise SystemExit(f"{project_yml}: no MARKETING_VERSION")
    return m.group(1)


def load_previous(path):
    if not path:
        return None
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return None


def last_published_build(previous, previous_ipa):
    """The build number of the newest published release, or None before the first."""
    if previous:
        versions = previous["apps"][0]["versions"]
        if versions:
            return int(versions[0]["buildVersion"])
    if previous_ipa:
        return int(ipa_plists(previous_ipa)[0]["CFBundleVersion"])
    return None


def next_build(project, previous, previous_ipa):
    """project.yml's build, or one past the last published build if that is higher: a
    published build always goes up, even if nobody raised project.yml."""
    last = last_published_build(previous, previous_ipa)
    return max(project, last + 1) if last is not None else project


# --- the changelog -----------------------------------------------------------------------

def changelog_entry(path, version):
    """The English part of the Changelog's entry for this version, as plain text."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    parts = re.split(r"^<!-- release: (\S+) (\S+) -->\s*$", text, flags=re.M)
    # parts: [intro, version, date, body, version, date, body, ...]
    for i in range(1, len(parts), 3):
        if parts[i] == version:
            english = parts[i + 2].split("<!-- lang:ar -->")[0]
            return english.strip()
    return None


def plain(markdown):
    """Markdown as plain text for SideStore, which shows it as it is: headings as their
    own lines, a list item a line each, and lines wrapped in the file joined again."""
    out = []
    joining = False
    for line in markdown.splitlines():
        line = line.strip()
        heading = re.match(r"^#+\s*(.*)$", line)
        if heading:
            if heading.group(1) != "What's Changed":
                if out and out[-1] != "":
                    out.append("")
                out.append(heading.group(1))
            joining = False
        elif not line:
            if out and out[-1] != "":
                out.append("")
            joining = False
        elif line.startswith("- ") or not joining:
            out.append(line)
            joining = True
        else:
            out[-1] += " " + line
    return "\n".join(out).strip()


# --- the source --------------------------------------------------------------------------

def version_entry(plists, tag, repo, size, digest, date, description):
    info = plists[0]
    entry = {
        "version": info["CFBundleShortVersionString"],
        "buildVersion": str(info["CFBundleVersion"]),
        "date": date,
        "localizedDescription": description,
        "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/{IPA_NAME}",
        "size": size,
        "sha256": digest,
    }
    if info.get("MinimumOSVersion"):
        entry["minOSVersion"] = info["MinimumOSVersion"]
    return entry


def iso_now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def build_source(plists, tag, repo, ipa_size, ipa_digest, ents, description, date, earlier):
    info = plists[0]
    newest = version_entry(plists, tag, repo, ipa_size, ipa_digest, date, description)
    versions = [newest] + [v for v in earlier
                           if (v["version"], v["buildVersion"]) != (newest["version"], newest["buildVersion"])]
    icon = f"https://raw.githubusercontent.com/{repo}/{tag}/{ICON_PATH}"
    owner = repo.split("/")[0]
    app = {
        "name": info.get("CFBundleDisplayName") or info["CFBundleName"],
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": owner,
        "subtitle": SUBTITLE,
        "localizedDescription": DESCRIPTION,
        "iconURL": icon,
        "tintColor": TINT,
        "category": "utilities",
        "versions": versions,
        "appPermissions": {"entitlements": ents, "privacy": privacy(plists)},
        # Older AltStore builds read the newest version from the app itself.
        "version": newest["version"],
        "versionDate": newest["date"],
        "versionDescription": newest["localizedDescription"],
        "downloadURL": newest["downloadURL"],
        "size": newest["size"],
    }
    return {
        "name": SOURCE_NAME,
        "identifier": info["CFBundleIdentifier"] + ".source",
        "subtitle": SUBTITLE,
        "description": DESCRIPTION,
        "iconURL": icon,
        "website": f"https://github.com/{repo}",
        "tintColor": TINT,
        "featuredApps": [info["CFBundleIdentifier"]],
        "apps": [app],
        "news": [],
    }


def seed_entry(previous_ipa, release, repo):
    """The entry of a release published before there was a source, from its own .ipa."""
    tag = release["tagName"]
    asset = next((a for a in release.get("assets", []) if a["name"] == IPA_NAME), None)
    if asset is None:
        return None
    date = release.get("publishedAt") or release.get("createdAt") or iso_now()
    return version_entry(ipa_plists(previous_ipa), tag, repo, file_size(previous_ipa),
                         sha256(previous_ipa), date, release.get("name") or tag)


# --- checking ----------------------------------------------------------------------------

DATE = re.compile(r"\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:\d{2}))?")


def check(source):
    """Problems that would stop SideStore reading the source or offering the Update."""
    problems = []

    def need(obj, keys, where):
        for k in keys:
            if k not in obj or obj[k] in (None, ""):
                problems.append(f"{where}: no {k}")

    need(source, REQUIRED_SOURCE, "source")
    apps = source.get("apps") or []
    if not apps:
        problems.append("source: no apps")
    for a, app in enumerate(apps):
        where = f"apps[{a}]"
        need(app, REQUIRED_APP, where)
        versions = app.get("versions") or []
        if not versions:
            problems.append(f"{where}: no versions")
        seen = set()
        last_build = None
        for v, version in enumerate(versions):
            vw = f"{where}.versions[{v}]"
            need(version, REQUIRED_VERSION, vw)
            if not isinstance(version.get("size"), int) or version.get("size", 0) <= 0:
                problems.append(f"{vw}: size is not a positive whole number of bytes")
            if not DATE.fullmatch(str(version.get("date", ""))):
                problems.append(f"{vw}: date is not ISO 8601 without fractions")
            if not str(version.get("downloadURL", "")).startswith("https://"):
                problems.append(f"{vw}: downloadURL is not https")
            key = (version.get("version"), version.get("buildVersion"))
            if key in seen:
                problems.append(f"{vw}: {key} listed twice")
            seen.add(key)
            try:
                build = int(version.get("buildVersion"))
            except (TypeError, ValueError):
                problems.append(f"{vw}: buildVersion is not a number")
                continue
            if last_build is not None and build >= last_build:
                problems.append(f"{vw}: build {build} is not older than the one above it ({last_build}); newest first")
            last_build = build
        perms = app.get("appPermissions", {})
        if not isinstance(perms.get("entitlements", []), list) or not isinstance(perms.get("privacy", {}), dict):
            problems.append(f"{where}: appPermissions needs an entitlements list and a privacy dictionary")
        for k in ("iconURL",):
            if not str(app.get(k, "")).startswith("https://"):
                problems.append(f"{where}: {k} is not https")
    return problems


def urls(source):
    out = []
    for key in ("iconURL", "website"):
        if source.get(key):
            out.append(source[key])
    for app in source.get("apps", []):
        out += [app["iconURL"]] + [v["downloadURL"] for v in app["versions"]]
    return list(dict.fromkeys(out))


# --- commands ----------------------------------------------------------------------------

def cmd_next_build(args):
    print(next_build(project_build(args.project), load_previous(args.previous), args.previous_ipa))


def cmd_write(args):
    plists = ipa_plists(args.ipa)
    info = plists[0]
    version = info["CFBundleShortVersionString"]
    if args.tag != f"v{version}":
        raise SystemExit(f"tag {args.tag} does not match the app's version {version} (expected v{version})")
    entry = changelog_entry(args.changelog, version)
    if entry is None:
        raise SystemExit(f"{args.changelog}: no entry for {version}")
    earlier = []
    previous = load_previous(args.previous)
    if previous:
        earlier = previous["apps"][0]["versions"]
    elif args.previous_ipa and args.previous_release:
        with open(args.previous_release, encoding="utf-8") as f:
            seed = seed_entry(args.previous_ipa, json.load(f), args.repo)
        if seed:
            earlier = [seed]
    source = build_source(plists, args.tag, args.repo, file_size(args.ipa), sha256(args.ipa),
                          entitlements(args.entitlements), plain(entry), args.date or iso_now(), earlier)
    problems = check(source)
    if problems:
        raise SystemExit("source.json would be wrong:\n  " + "\n  ".join(problems))
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(source, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"{args.out}: {source['apps'][0]['bundleIdentifier']} {version} ({info['CFBundleVersion']}), "
          f"{len(source['apps'][0]['versions'])} version(s)")


def cmd_notes(args):
    version = args.tag.lstrip("v")
    parts = []
    if args.message:
        with open(args.message, encoding="utf-8") as f:
            message = f.read().strip()
        if message:
            parts.append(message)
    entry = changelog_entry(args.changelog, version)
    if entry:
        parts.append(re.sub(r"^# What's Changed\s*", "", entry).strip())
    parts.append(
        "**Install or update with SideStore:** add the source "
        "`https://github.com/Mohad009/Riyal-iOS/releases/latest/download/source.json` "
        "(see the README), or download `Riyal.ipa` below."
    )
    print("\n\n".join(parts))


def cmd_check(args):
    with open(args.source, encoding="utf-8") as f:
        source = json.load(f)
    problems = check(source)
    for p in problems:
        print(p)
    if args.urls:
        for u in urls(source):
            print(u)
    sys.exit(1 if problems else 0)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    n = sub.add_parser("next-build")
    n.add_argument("--project", required=True)
    n.add_argument("--previous")
    n.add_argument("--previous-ipa")
    n.set_defaults(func=cmd_next_build)

    w = sub.add_parser("write")
    w.add_argument("--ipa", required=True)
    w.add_argument("--tag", required=True)
    w.add_argument("--repo", required=True)
    w.add_argument("--changelog", required=True)
    w.add_argument("--entitlements", nargs="*", default=[])
    w.add_argument("--previous")
    w.add_argument("--previous-ipa")
    w.add_argument("--previous-release")
    w.add_argument("--date")
    w.add_argument("--out", required=True)
    w.set_defaults(func=cmd_write)

    t = sub.add_parser("notes")
    t.add_argument("--tag", required=True)
    t.add_argument("--changelog", required=True)
    t.add_argument("--message")
    t.set_defaults(func=cmd_notes)

    c = sub.add_parser("check")
    c.add_argument("source")
    c.add_argument("--urls", action="store_true", help="also print every URL in it, one a line")
    c.set_defaults(func=cmd_check)

    args = p.parse_args(argv)
    args.func(args)


if __name__ == "__main__":
    main()
