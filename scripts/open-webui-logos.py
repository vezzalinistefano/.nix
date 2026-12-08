#!/usr/bin/env python3
"""Give every Open WebUI model its provider's logo (DeepSeek, Venice, OpenRouter).

Open WebUI keeps model icons in its database, per model, so this talks to its
API: it reads the connections (to know which provider each model comes from)
and the model list, then writes `meta.profile_image_url` as a PNG data URI from
modules/llm-chat/logos/. Re-run it when new models appear; it is idempotent.

It keeps what is already set by hand: a model's params, other metadata, and any
icon that is not one of these logos (unless --force).

The admin API key is read from sops (secrets/jupiter.yaml: open-webui-api-key)
and never printed. Create one in Open WebUI: avatar → Settings → Account → API
Keys (Admin Panel → Settings → General → Enable API Keys, if hidden), then
`scripts/set-secret.sh jupiter open-webui-api-key`.

Usage:
  scripts/open-webui-logos.py [--url https://chat.jupiter.vezzalini.org]   # dry run
  scripts/open-webui-logos.py --apply [--force] [--limit N]
"""

import argparse
import base64
import json
import subprocess
import sys
import urllib.request
from collections import Counter
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
LOGO_DIR = ROOT / "modules" / "llm-chat" / "logos"
# API hostname of the connection → logo file
LOGOS = {
    "api.deepseek.com": "deepseek.png",
    "api.venice.ai": "venice.png",
    "openrouter.ai": "openrouter.png",
}
BATCH = 100


def api_key() -> str:
    return subprocess.run(
        ["sops", "-d", "--extract", '["open-webui-api-key"]', str(ROOT / "secrets" / "jupiter.yaml")],
        check=True, capture_output=True, text=True,
    ).stdout.strip()


class Api:
    def __init__(self, base: str, key: str):
        self.base, self.key = base.rstrip("/"), key

    def call(self, path: str, body=None):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(
            self.base + path, data=data, method="POST" if body is not None else "GET",
            headers={"Authorization": f"Bearer {self.key}", "Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=120) as r:
            return json.load(r)


def data_uri(name: str) -> str:
    return "data:image/png;base64," + base64.b64encode((LOGO_DIR / name).read_bytes()).decode()


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--url", default="https://chat.jupiter.vezzalini.org")
    ap.add_argument("--apply", action="store_true", help="write the changes (default: dry run)")
    ap.add_argument("--force", action="store_true", help="also replace icons set by hand")
    ap.add_argument("--limit", type=int, help="change at most this many models (to try it out)")
    args = ap.parse_args()

    api = Api(args.url, api_key())
    ours = {f: data_uri(f) for f in set(LOGOS.values())}

    # Connection index → logo, from the live config (only the URLs are used)
    urls = api.call("/openai/config").get("OPENAI_API_BASE_URLS", [])
    by_idx = {}
    for i, u in enumerate(urls):
        host = urlparse(u).hostname or ""
        logo = next((f for h, f in LOGOS.items() if host == h or host.endswith("." + h)), None)
        print(f"connection {i}: {host} → {logo or 'no logo (skipped)'}")
        if logo:
            by_idx[i] = logo

    models = api.call("/api/models")
    models = models["data"] if isinstance(models, dict) else models
    existing = {m["id"]: m for m in api.call("/api/v1/models/base")}

    todo, stats = [], Counter()
    for m in models:
        logo = by_idx.get(m.get("urlIdx"))
        if not logo:
            stats["no provider logo"] += 1
            continue
        prev = existing.get(m["id"])
        meta = dict((prev or {}).get("meta") or {})
        current = meta.get("profile_image_url")
        if current == ours[logo]:
            stats["already set"] += 1
            continue
        if current and current not in ours.values() and not current.startswith("/static/") and not args.force:
            stats["custom icon kept"] += 1
            continue
        meta["profile_image_url"] = ours[logo]
        todo.append({
            "id": m["id"],
            "base_model_id": None,
            "name": (prev or {}).get("name") or m.get("name") or m["id"],
            "meta": meta,
            "params": (prev or {}).get("params") or {},
            "is_active": (prev or {}).get("is_active", True),
        })
        stats[f"set {logo}"] += 1

    if args.limit is not None:
        todo = todo[: args.limit]
    for k, v in sorted(stats.items()):
        print(f"{v:5}  {k}")
    if not args.apply:
        print(f"dry run: {len(todo)} models would change; add --apply to write them")
        return
    for i in range(0, len(todo), BATCH):
        if api.call("/api/v1/models/import", {"models": todo[i:i + BATCH]}) is not True:
            sys.exit(f"import failed at batch starting {i}")
    print(f"updated {len(todo)} models")


if __name__ == "__main__":
    main()
