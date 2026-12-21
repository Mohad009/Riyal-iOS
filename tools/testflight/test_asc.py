"""Tests for asc.py (python3 -m unittest discover -s tools/testflight). Made-up ids only."""

import base64
import json
import os
import shutil
import subprocess
import tempfile
import unittest

import asc


def raw_to_der(raw):
    def integer(value):
        value = value.lstrip(b"\x00") or b"\x00"
        if value[0] & 0x80:
            value = b"\x00" + value
        return b"\x02" + bytes([len(value)]) + value
    body = integer(raw[:32]) + integer(raw[32:])
    return b"\x30" + bytes([len(body)]) + body


def unb64(text):
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


class DerTests(unittest.TestCase):
    def test_short_and_padded_integers(self):
        r = b"\x00" * 3 + b"\x7f" * 29  # leading zeros dropped in DER
        s = b"\x80" + b"\x01" * 31       # high bit set: DER adds a zero byte
        self.assertEqual(asc.der_to_raw(raw_to_der(r + s)), r + s)

    def test_rejects_other_shapes(self):
        with self.assertRaises(ValueError):
            asc.der_to_raw(b"\x31\x00")


class TokenTests(unittest.TestCase):
    def test_header_and_claims(self):
        header, claims = asc.signing_input("ABC123DEFG", "00000000-1111-2222-3333-444444444444", 1000).split(".")
        self.assertEqual(json.loads(unb64(header)), {"alg": "ES256", "kid": "ABC123DEFG", "typ": "JWT"})
        body = json.loads(unb64(claims))
        self.assertEqual(body["aud"], "appstoreconnect-v1")
        self.assertEqual(body["iat"], 1000)
        self.assertLessEqual(body["exp"] - body["iat"], 20 * 60)

    @unittest.skipUnless(shutil.which("openssl"), "no openssl")
    def test_signature_verifies(self):
        with tempfile.TemporaryDirectory() as tmp:
            key = os.path.join(tmp, "AuthKey_TEST.p8")
            pub = os.path.join(tmp, "pub.pem")
            subprocess.run(["openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256",
                            "-out", key], check=True, capture_output=True)
            subprocess.run(["openssl", "pkey", "-in", key, "-pubout", "-out", pub], check=True, capture_output=True)
            jwt = asc.token(key, "ABC123DEFG", "issuer", now=1000)
            message, signature = jwt.rsplit(".", 1)
            raw = unb64(signature)
            self.assertEqual(len(raw), 64)
            sig = os.path.join(tmp, "sig.der")
            with open(sig, "wb") as f:
                f.write(raw_to_der(raw))
            check = subprocess.run(["openssl", "dgst", "-sha256", "-verify", pub, "-signature", sig],
                                   input=message.encode(), capture_output=True)
            self.assertEqual(check.returncode, 0, check.stdout + check.stderr)


def answer(processing, internal):
    return {
        "data": [{"type": "builds", "id": "b1", "attributes": {"version": "7", "processingState": processing},
                  "relationships": {"buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d1"}}}}],
        "included": [{"type": "buildBetaDetails", "id": "d1", "attributes": {"internalBuildState": internal}}],
    }


class StateTests(unittest.TestCase):
    def test_reads_both_states(self):
        self.assertEqual(asc.build_state(answer("VALID", "READY_FOR_BETA_TESTING")), ("VALID", "READY_FOR_BETA_TESTING"))
        self.assertIsNone(asc.build_state({"data": []}))

    def test_verdicts(self):
        self.assertEqual(asc.verdict(None), "wait")
        self.assertEqual(asc.verdict(("PROCESSING", "PROCESSING")), "wait")
        self.assertEqual(asc.verdict(("VALID", None)), "wait")
        self.assertEqual(asc.verdict(("VALID", "READY_FOR_BETA_TESTING")), "ready")
        self.assertEqual(asc.verdict(("VALID", "IN_BETA_TESTING")), "ready")
        for bad in [("INVALID", None), ("FAILED", None), ("VALID", "MISSING_EXPORT_COMPLIANCE"),
                    ("VALID", "PROCESSING_EXCEPTION")]:
            with self.assertRaises(asc.Stop):
                asc.verdict(bad)

    def test_errors_never_echo_the_request(self):
        body = json.dumps({"errors": [{"title": "Forbidden", "detail": "role"}]})
        self.assertEqual(asc.errors(body), "Forbidden: role")

    def test_missing_environment(self):
        saved = {n: os.environ.pop(n, None) for n in ("ASC_KEY_PATH", "ASC_KEY_ID", "ASC_ISSUER_ID")}
        try:
            with self.assertRaises(asc.Stop):
                asc.credentials()
        finally:
            for name, value in saved.items():
                if value is not None:
                    os.environ[name] = value


if __name__ == "__main__":
    unittest.main()
