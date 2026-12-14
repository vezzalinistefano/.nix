"""TrainerDay → intervals.icu → Garmin Connect.

Garmin lets only selected partners push finished activities, and TrainerDay is
not one of them. TrainerDay does upload every ride to intervals.icu, which has
a public API, so this job lists new intervals.icu activities, downloads each
original file and uploads it to Garmin Connect with the account's own tokens.

Usage: td_bridge.py [--since YYYY-MM-DD] [--dry-run]

Environment (set by modules/health-hub):
  BRIDGE_ATHLETE_ID   intervals.icu athlete id ("0" = the API key's owner)
  BRIDGE_SOURCES      comma-separated intervals.icu sources to copy
                      (TrainerDay uploads arrive as OAUTH_CLIENT)
  BRIDGE_LOOKBACK     days to look back on each run
  GARMINTOKENS        Garmin token directory (written by health-hub-login)
  STATE_DIRECTORY     where the list of copied activities is kept (systemd)
  CREDENTIALS_DIRECTORY/intervals-icu-api-key
"""

import argparse
import base64
import datetime as dt
import gzip
import json
import os
import sys
import tempfile
import urllib.request
from pathlib import Path

from garminconnect import Garmin

API = "https://intervals.icu/api/v1"


def secret(name: str) -> str:
    return (Path(os.environ["CREDENTIALS_DIRECTORY"]) / name).read_text().strip()


def intervals(path: str, key: str) -> bytes:
    auth = base64.b64encode(f"API_KEY:{key}".encode()).decode()
    req = urllib.request.Request(f"{API}{path}", headers={"Authorization": f"Basic {auth}"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def file_kind(data: bytes) -> str | None:
    """Garmin needs the right extension: tell FIT, TCX and GPX apart by content."""
    if len(data) > 12 and data[8:12] == b".FIT":
        return "fit"
    head = data[:2048].lower()
    if b"trainingcenterdatabase" in head:
        return "tcx"
    if b"<gpx" in head:
        return "gpx"
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", help="first day to copy (YYYY-MM-DD), for a backfill")
    ap.add_argument("--dry-run", action="store_true", help="list, do not upload")
    args = ap.parse_args()

    athlete = os.environ.get("BRIDGE_ATHLETE_ID", "0")
    sources = {s.strip() for s in os.environ.get("BRIDGE_SOURCES", "OAUTH_CLIENT").split(",") if s.strip()}
    lookback = int(os.environ.get("BRIDGE_LOOKBACK", "7"))
    state_file = Path(os.environ.get("STATE_DIRECTORY", ".")) / "td-bridge.json"
    state = json.loads(state_file.read_text()) if state_file.exists() else {"copied": {}}

    oldest = args.since or (dt.date.today() - dt.timedelta(days=lookback)).isoformat()
    key = secret("intervals-icu-api-key")
    activities = json.loads(intervals(f"/athlete/{athlete}/activities?oldest={oldest}", key))

    todo = []
    for a in activities:
        aid, src = str(a.get("id")), a.get("source")
        label = f"{aid} {a.get('start_date_local')} {a.get('name')!r} source={src} client={a.get('oauth_client_name')}"
        if aid in state["copied"]:
            continue
        if src not in sources:
            print(f"skip (source) {label}")
            continue
        todo.append((aid, label))

    if not todo:
        print(f"nothing new since {oldest}")
        return 0

    garmin = None
    failed = 0
    for aid, label in reversed(todo):  # oldest first
        if args.dry_run:
            print(f"would copy {label}")
            continue
        try:
            data = intervals(f"/activity/{aid}/file", key)
            if data[:2] == b"\x1f\x8b":
                data = gzip.decompress(data)
            kind = file_kind(data)
            if kind is None:
                print(f"skip (unknown file format) {label}")
                state["copied"][aid] = "unknown-format"
                continue
            if garmin is None:
                garmin = Garmin()
                garmin.login(tokenstore=os.environ["GARMINTOKENS"])
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp) / f"intervals-{aid}.{kind}"
                path.write_bytes(data)
                try:
                    res = garmin.upload_activity(str(path))
                    status = getattr(res, "status_code", "ok")
                except Exception as e:  # Garmin answers 409 for an activity it already has
                    if "409" in str(e) or "uplicate" in str(e):
                        status = "duplicate"
                    else:
                        raise
            state["copied"][aid] = str(status)
            print(f"copied ({status}) {label}")
        except Exception as e:
            failed += 1
            print(f"FAILED {label}: {e}", file=sys.stderr)

    if not args.dry_run:
        tmp = state_file.with_suffix(".tmp")
        tmp.write_text(json.dumps(state, indent=1))
        tmp.replace(state_file)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
