#!/usr/bin/env python3
import json
import os
from pathlib import Path
import re
import sys
import urllib.parse
import urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


try:
    unit, = sys.argv[1:]
    if not re.fullmatch(r"index-logistics-(?:backup|retention)\.service", unit):
        raise ValueError("Invalid unit")
    path = Path(os.environ["CREDENTIALS_DIRECTORY"]) / "webhook"
    url = path.read_text().strip()
    endpoint = urllib.parse.urlsplit(url)
    if endpoint.scheme != "https" or not endpoint.hostname or endpoint.username or endpoint.password:
        raise ValueError("Invalid webhook")
    request = urllib.request.Request(url, data=json.dumps({
        "text": f"Index Logistics: {unit} failed. Check the VPS journal.",
    }).encode(), headers={"Content-Type": "application/json"})
    opener = urllib.request.build_opener(NoRedirect())
    with opener.open(request, timeout=10) as response:
        if not 200 <= response.status < 300:
            raise ValueError("Webhook not acknowledged")
except (OSError, ValueError, KeyError):
    raise SystemExit("Backup failure alert could not be delivered.") from None
