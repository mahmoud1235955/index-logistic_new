#!/usr/bin/env python3
"""Run the disabled-by-default startup publication CLI in the live production API container."""
import argparse
import getpass
import json
from pathlib import Path
import re
import subprocess
import sys
import urllib.error
import urllib.request
import warnings

ROOT = "http://127.0.0.1:18880/api/v1/"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def auth(opener, route, body):
    request = urllib.request.Request(
        ROOT + "auth/" + route,
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with opener.open(request, timeout=12) as response:
        return json.load(response) if response.status != 204 else None


def main():
    warnings.simplefilter("error", getpass.GetPassWarning)
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    for action in ("preview", "publish"):
        commands.add_parser(action).add_argument("manifest", type=Path)
    commands.add_parser("withdraw").add_argument("approval_id")
    args = parser.parse_args()
    if not sys.stdin.isatty():
        raise SystemExit("Run in a trusted interactive VPS terminal.")
    payload = {"action": args.action}
    if args.action == "withdraw":
        payload["approvalId"] = args.approval_id
        payload["reason"] = input("Withdrawal reason: ").strip()
    else:
        with args.manifest.open(encoding="utf-8-sig") as file:
            payload["manifest"] = json.loads(file.read(64_001))
    if args.action == "publish":
        checksum = input("Paste the exact payload SHA256 you reviewed: ").strip()
        if not re.fullmatch(r"[a-f0-9]{64}", checksum):
            raise SystemExit("Invalid payload SHA256.")
        payload["approvalHash"] = checksum

    containers = subprocess.check_output([
        "docker", "ps", "-q", "--filter", "label=com.docker.compose.project=index-logistics-production",
        "--filter", "label=com.docker.compose.service=api",
    ], text=True).splitlines()
    if len(containers) != 1 or not re.fullmatch(r"[0-9a-f]{12,64}", containers[0]):
        raise SystemExit("Expected exactly one running production API container.")
    opener = urllib.request.build_opener(NoRedirect(), urllib.request.ProxyHandler({}))
    credentials = {
        "email": input("Owner email: ").strip(),
        "password": getpass.getpass("Owner password (hidden): "),
        "staffCode": getpass.getpass("Fresh owner authenticator code (hidden): "),
    }
    try:
        session = auth(opener, "login", credentials)
    except (urllib.error.URLError, TimeoutError, ValueError):
        raise SystemExit("Owner sign-in failed.") from None
    finally:
        credentials.clear()
    try:
        payload["accessToken"] = session["accessToken"]
        result = subprocess.run([
            "docker", "exec", "-i", containers[0], "node", "dist/imports/startup-publication-cli.js",
        ], input=json.dumps(payload), text=True)
    finally:
        try:
            auth(opener, "logout", {"refreshToken": session["refreshToken"]})
        except (urllib.error.URLError, TimeoutError, ValueError):
            print("Owner sign-out was not confirmed.", file=sys.stderr)
            raise SystemExit(1) from None
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
