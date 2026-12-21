#!/usr/bin/env python3
"""App Store Connect checks for a Riyal release's TestFlight build (M20).

The tag build signs the archive's app with the team's certificate and profiles and uploads
it (`xcrun altool --upload-app`, ios.yml); this script then asks App Store Connect, with the same API key, whether the build arrived and
finished processing. It never prints the key, the token, or anything read from either.

Apple's documentation (read 2026-12-20):
- tokens: https://developer.apple.com/documentation/appstoreconnectapi/generating-tokens-for-api-requests
  (ES256, header kid + typ JWT, claims iss, iat, exp at most 20 minutes on, aud appstoreconnect-v1)
- builds: https://developer.apple.com/documentation/appstoreconnectapi/get-v1-builds
  (filter[app], filter[version] = the build number, filter[preReleaseVersion.version] = the
  version; processingState PROCESSING, FAILED, INVALID or VALID)
- the TestFlight state: https://developer.apple.com/documentation/appstoreconnectapi/internalbetastate
  (MISSING_EXPORT_COMPLIANCE means the encryption question is still open)

    asc.py app --bundle-id com.mohad009.riyal
        the app record's id, or a stop with what to make in App Store Connect
    asc.py state --bundle-id … --version 1.0.3 --build 7
        NONE (not uploaded yet), or the build's processing and TestFlight states
    asc.py wait --bundle-id … --version 1.0.3 --build 7 [--minutes 45]
        until the build is processed and ready for TestFlight; a non-zero exit otherwise

The key comes from the environment: ASC_KEY_PATH (the .p8 file), ASC_KEY_ID, ASC_ISSUER_ID.
"""

import argparse
import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com"
AUDIENCE = "appstoreconnect-v1"
LIFETIME = 600  # seconds; Apple refuses more than 20 minutes

# Where a build stands once processing is done (InternalBetaState).
READY = {"READY_FOR_BETA_TESTING", "IN_BETA_TESTING"}
STOPPED = {"MISSING_EXPORT_COMPLIANCE", "PROCESSING_EXCEPTION", "EXPIRED"}


class Stop(Exception):
    """A problem the owner must fix; its message says what to do."""


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw(der, size=32):
    """An ECDSA signature from `openssl dgst` (DER: SEQUENCE of two INTEGERs) as JWT's r||s."""
    def read_length(pos):
        first = der[pos]
        if first < 0x80:
            return first, pos + 1
        count = first & 0x7F
        return int.from_bytes(der[pos + 1:pos + 1 + count], "big"), pos + 1 + count

    if not der or der[0] != 0x30:
        raise ValueError("not a DER sequence")
    _, pos = read_length(1)
    parts = []
    for _ in range(2):
        if der[pos] != 0x02:
            raise ValueError("not a DER integer")
        length, pos = read_length(pos + 1)
        value = der[pos:pos + length].lstrip(b"\x00")
        if len(value) > size:
            raise ValueError("integer too long")
        parts.append(value.rjust(size, b"\x00"))
        pos += length
    return parts[0] + parts[1]


def signing_input(key_id, issuer, now):
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": issuer, "iat": int(now), "exp": int(now) + LIFETIME, "aud": AUDIENCE}
    compact = lambda o: json.dumps(o, separators=(",", ":")).encode()
    return b64url(compact(header)) + "." + b64url(compact(claims))


def token(key_path, key_id, issuer, now=None):
    """A signed JWT. openssl signs, so nothing outside the standard library is needed."""
    message = signing_input(key_id, issuer, time.time() if now is None else now)
    der = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=message.encode(), capture_output=True, check=True,
    ).stdout
    return message + "." + b64url(der_to_raw(der))


def credentials():
    names = ("ASC_KEY_PATH", "ASC_KEY_ID", "ASC_ISSUER_ID")
    missing = [n for n in names if not os.environ.get(n)]
    if missing:
        raise Stop("missing in the environment: " + ", ".join(missing))
    return tuple(os.environ[n] for n in names)


def get(path, params):
    url = API + path + "?" + urllib.parse.urlencode(params, safe="[],.")
    request = urllib.request.Request(url, headers={"Authorization": "Bearer " + token(*credentials())})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            body = error.read().decode("utf-8", "replace")
            if error.code in (401, 403):
                raise Stop(
                    f"App Store Connect refused the key ({error.code}): check ASC_KEY_ID, "
                    f"ASC_ISSUER_ID and ASC_KEY_P8, and that the key is active. {errors(body)}"
                )
            if error.code < 500 or attempt == 3:
                raise Stop(f"App Store Connect answered {error.code} for {path}: {errors(body)}")
        except urllib.error.URLError as error:
            if attempt == 3:
                raise Stop(f"no answer from App Store Connect: {error.reason}")
        time.sleep(10 * (attempt + 1))


def errors(body):
    """Apple's error titles and details, never the request (it holds the token)."""
    try:
        return "; ".join(f"{e.get('title', '')}: {e.get('detail', '')}" for e in json.loads(body)["errors"])
    except (ValueError, KeyError, TypeError):
        return body[:300]


def app_id(bundle_id):
    found = get("/v1/apps", {"filter[bundleId]": bundle_id, "fields[apps]": "bundleId,name"})
    for app in found.get("data", []):
        if app["attributes"].get("bundleId") == bundle_id:
            return app["id"]
    raise Stop(
        f"no app record for {bundle_id} in App Store Connect: make it (Apps, the + button, "
        f"New App, Bundle ID {bundle_id}), then run the tag build again"
    )


def build_state(found):
    """(processingState, internalBuildState) of the first build in a /v1/builds answer, or None."""
    builds = found.get("data", [])
    if not builds:
        return None
    build = builds[0]
    detail_ref = (build.get("relationships", {}).get("buildBetaDetail", {}) or {}).get("data") or {}
    internal = None
    for item in found.get("included", []):
        if item.get("type") == "buildBetaDetails" and item.get("id") == detail_ref.get("id"):
            internal = item["attributes"].get("internalBuildState")
    return build["attributes"].get("processingState"), internal


def lookup(app, version, build):
    return build_state(get("/v1/builds", {
        "filter[app]": app,
        "filter[version]": build,
        "filter[preReleaseVersion.version]": version,
        "include": "buildBetaDetail",
        "fields[builds]": "version,processingState,buildBetaDetail",
        "fields[buildBetaDetails]": "internalBuildState",
        "limit": "1",
    }))


def verdict(state):
    """'wait', 'ready', or a Stop for a build that will never reach TestFlight."""
    if state is None:
        return "wait"
    processing, internal = state
    if processing in ("FAILED", "INVALID"):
        raise Stop(f"App Store Connect rejected the build (processing {processing}); "
                   "Apple's e-mail to the account holder says why")
    if processing != "VALID":
        return "wait"
    if internal in READY:
        return "ready"
    if internal == "MISSING_EXPORT_COMPLIANCE":
        raise Stop("the build waits for the encryption question (Missing Compliance): "
                   "ITSAppUsesNonExemptEncryption didn't reach the Info.plist")
    if internal in STOPPED:
        raise Stop(f"the build can't be tested: TestFlight state {internal}")
    return "wait"  # VALID, TestFlight state still being set


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("app", "state", "wait"):
        p = sub.add_parser(name)
        p.add_argument("--bundle-id", required=True)
        if name != "app":
            p.add_argument("--version", required=True)
            p.add_argument("--build", required=True)
        if name == "wait":
            p.add_argument("--minutes", type=int, default=45)
            p.add_argument("--every", type=int, default=30, help="seconds between looks")
    args = parser.parse_args(argv)
    try:
        app = app_id(args.bundle_id)
        if args.command == "app":
            print(app)
            return 0
        if args.command == "state":
            state = lookup(app, args.version, args.build)
            print("NONE" if state is None else f"{state[0]} {state[1] or '-'}")
            return 0
        deadline = time.time() + args.minutes * 60
        last = "unset"
        while True:
            state = lookup(app, args.version, args.build)
            if state != last:
                shown = "not in App Store Connect yet" if state is None else f"processing {state[0]}, TestFlight {state[1] or '-'}"
                print(f"{args.version} ({args.build}): {shown}", flush=True)
                last = state
            if verdict(state) == "ready":
                print(f"https://appstoreconnect.apple.com/apps/{app}/testflight/ios")
                return 0
            if time.time() > deadline:
                raise Stop(f"{args.version} ({args.build}) not processed after {args.minutes} minutes; "
                           "look in App Store Connect › TestFlight, then re-run the job")
            time.sleep(args.every)
    except Stop as stop:
        print(f"::error::{stop}", flush=True)
        return 1


if __name__ == "__main__":
    sys.exit(main())
