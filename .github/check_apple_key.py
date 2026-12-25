"""Checks the App Store Connect key before the long build, and saves it in the
form that Xcode reads: check_apple_key.py OUT.p8, with ASC_KEY_P8, ASC_KEY_ID,
ASC_ISSUER_ID and BUNDLE_ID in the environment.

Repairs a key that was pasted without its first and last line, or that lost its
line breaks. Never prints any part of the key.
"""

import base64
import binascii
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


def stop(message):
    print(f"::error::{message} See docs/release.md.")
    sys.exit(1)


def clean_key(raw):
    body = re.sub(r"-+[^-]*(BEGIN|END)[^-]*-+", "", raw.replace("\\n", "\n"))
    body = re.sub(r"[^A-Za-z0-9+/=]", "", body)
    try:
        size = len(base64.b64decode(body, validate=True))
    except binascii.Error:
        size = 0
    if not 100 <= size <= 200:
        stop("ASC_KEY_P8 is not the whole text of the .p8 file.")
    lines = [body[i : i + 64] for i in range(0, len(body), 64)]
    return "\n".join(
        ["-----BEGIN PRIVATE KEY-----", *lines, "-----END PRIVATE KEY-----", ""]
    )


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def raw_signature(der):
    """The 64 bytes that a web token needs, from what openssl writes."""
    out, at = b"", 2
    for _ in range(2):
        length = der[at + 1]
        out += der[at + 2 : at + 2 + length].lstrip(b"\0").rjust(32, b"\0")
        at += 2 + length
    return out


def token(path, key_id, issuer):
    now = int(time.time())
    head = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": issuer, "iat": now, "exp": now + 300, "aud": "appstoreconnect-v1"}
    text = b".".join(b64url(json.dumps(part).encode()) for part in (head, claims))
    done = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", path], input=text, capture_output=True
    )
    if done.returncode:
        stop("ASC_KEY_P8 could not be read as a private key.")
    return (text + b"." + b64url(raw_signature(done.stdout))).decode()


def main():
    out = sys.argv[1]
    key_id = os.environ["ASC_KEY_ID"].strip()
    issuer = os.environ["ASC_ISSUER_ID"].strip()
    bundle = os.environ["BUNDLE_ID"]
    with open(os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        f.write(clean_key(os.environ["ASC_KEY_P8"]))
    query = urllib.parse.urlencode({"filter[bundleId]": bundle})
    request = urllib.request.Request(
        f"https://api.appstoreconnect.apple.com/v1/apps?{query}",
        headers={"Authorization": f"Bearer {token(out, key_id, issuer)}"},
    )
    try:
        apps = json.load(urllib.request.urlopen(request, timeout=30))["data"]
    except urllib.error.HTTPError as error:
        if error.code == 401:
            stop("Apple refused the key. Check the three ASC_ secrets.")
        stop(f"Apple answered with error {error.code}.")
    if not any(app["attributes"]["bundleId"] == bundle for app in apps):
        stop(f"The key works, but App Store Connect has no app with the id {bundle}.")
    print("The key works, and App Store Connect has the app.")


if __name__ == "__main__":
    main()
