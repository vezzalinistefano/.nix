#!/usr/bin/env python3
"""Remaining credit of each LLM provider, as a web page, as JSON and as a tool.

  GET /              the page
  GET /balances      JSON, also what the chat models call (tool `get_provider_balances`)
  GET /openapi.json  describes /balances, so Open WebUI can register it as a tool server

Configuration (set by modules/ai-credits/default.nix):
  CREDITS_PROVIDERS      JSON list of {"name", "kind", "credential"}
  CREDENTIALS_DIRECTORY  systemd's directory with one file per credential (the API key)
  CREDITS_PORT           port on 127.0.0.1

Standard library only. Keys are read from files at each refresh and never
appear in a response or in the log. Answers are cached for a minute.
"""

import html
import json
import os
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PROVIDERS = json.loads(os.environ["CREDITS_PROVIDERS"])
CREDENTIALS = Path(os.environ["CREDENTIALS_DIRECTORY"])
PORT = int(os.environ.get("CREDITS_PORT", "8091"))
CACHE_SECONDS = 60


class Refused(Exception):
    """The provider answered with an HTTP error."""

    def __init__(self, status: int):
        super().__init__(f"HTTP {status}")
        self.status = status


def get(url: str, key: str) -> dict:
    request = urllib.request.Request(
        url, headers={"Authorization": f"Bearer {key}", "Accept": "application/json",
                      "User-Agent": "ai-credits"})
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return json.load(response)
    except urllib.error.HTTPError as e:
        raise Refused(e.code) from None


def amount(value, currency: str, label: str = "") -> dict:
    return {"amount": float(value), "currency": currency, "label": label}


def deepseek(key: str) -> dict:
    # https://api-docs.deepseek.com/api/get-user-balance
    data = get("https://api.deepseek.com/user/balance", key)
    balances = [amount(b["total_balance"], b["currency"]) for b in data.get("balance_infos", [])]
    return {"balances": balances, "usable": data.get("is_available")}


def venice(key: str) -> dict:
    # https://docs.venice.ai/api-reference/endpoint/billing/balance
    data = get("https://api.venice.ai/api/v1/billing/balance", key)
    names = {"usd": ("USD", ""), "diem": ("DIEM", "this epoch"),
             "bundledCredits": ("USD", "bundled credits"), "earnedCredits": ("USD", "earned credits")}
    balances = [amount(v, *names[k]) for k, v in (data.get("balances") or {}).items()
                if v is not None and k in names]
    return {"balances": balances, "usable": data.get("canConsume")}


def openrouter(key: str) -> dict:
    # The account balance needs a management key; a normal key can only tell
    # what it has spent and, if it has a limit, what is left of it.
    try:
        data = get("https://openrouter.ai/api/v1/credits", key)["data"]
        left = data["total_credits"] - data["total_usage"]
        return {"balances": [amount(left, "USD")], "usable": left > 0,
                "note": f"{data['total_usage']:.2f} of {data['total_credits']:.2f} USD used"}
    except Refused as e:
        if e.status not in (401, 403):
            raise
    data = get("https://openrouter.ai/api/v1/key", key)["data"]
    spent = f"this key has spent {data.get('usage', 0):.2f} USD"
    if data.get("limit_remaining") is not None:
        return {"balances": [amount(data["limit_remaining"], "USD", "left of this key's limit")],
                "usable": data["limit_remaining"] > 0, "note": spent}
    return {"balances": [], "usable": None,
            "note": spent + "; the account balance needs a management key"}


KINDS = {"deepseek": deepseek, "venice": venice, "openrouter": openrouter}


def check(provider: dict) -> dict:
    result = {"name": provider["name"], "balances": [], "usable": None, "note": "", "error": ""}
    try:
        key = (CREDENTIALS / provider["credential"]).read_text().strip()
        result.update(KINDS[provider["kind"]](key))
    except Refused as e:
        result["error"] = f"the provider answered HTTP {e.status}"
    except Exception as e:  # network down, unexpected answer: show it on the page
        result["error"] = f"{type(e).__name__}: {e}"
    return result


_lock = threading.Lock()
_cache = {"at": 0.0, "data": None}


def balances() -> dict:
    with _lock:
        if _cache["data"] is None or time.time() - _cache["at"] > CACHE_SECONDS:
            with ThreadPoolExecutor(max_workers=len(PROVIDERS) or 1) as pool:
                providers = list(pool.map(check, PROVIDERS))
            _cache.update(at=time.time(), data={
                "checked": time.strftime("%Y-%m-%d %H:%M:%S %Z"), "providers": providers})
        return _cache["data"]


OPENAPI = {
    "openapi": "3.1.0",
    "info": {"title": "LLM provider credits", "version": "1.0.0",
             "description": "Remaining prepaid credit of the LLM providers this chat uses."},
    "paths": {"/balances": {"get": {
        "operationId": "get_provider_balances",
        "summary": "Remaining credit (balance) of every LLM provider account",
        "description": "Use when the user asks how much credit, balance or money is left "
                       "with DeepSeek, Venice, OpenRouter or the providers in general.",
        "responses": {"200": {"description": "One entry per provider", "content": {
            "application/json": {"schema": {"type": "object"}}}}},
    }}},
}

PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="300">
<title>Provider credits</title>
<style>
  :root { color-scheme: dark light; --bg:#111; --fg:#f2f2f2; --dim:#b8b8b8; --line:#3a3a3a; --bad:#ff9a8a; }
  @media (prefers-color-scheme: light) { :root { --bg:#fafafa; --fg:#111; --dim:#4a4a4a; --line:#c8c8c8; --bad:#a11200; } }
  body { background:var(--bg); color:var(--fg); font:16px/1.5 system-ui,sans-serif; margin:0; padding:2rem 1rem; }
  main { max-width:40rem; margin:0 auto; }
  h1 { font-size:1.25rem; margin:0 0 1.5rem; }
  section { border-top:1px solid var(--line); padding:1rem 0; display:grid; grid-template-columns:10rem 1fr; gap:.25rem 1rem; }
  h2 { font-size:1rem; margin:0; }
  .amount { font-size:1.5rem; font-variant-numeric:tabular-nums; }
  .amount small, p { font-size:.875rem; color:var(--dim); margin:0; }
  .bad { color:var(--bad); }
  footer { border-top:1px solid var(--line); padding-top:1rem; font-size:.875rem; color:var(--dim); }
</style></head><body><main>
<h1>Provider credits</h1>
%s
<footer>Checked %s. Refreshes every 5 minutes; answers are cached for a minute.</footer>
</main></body></html>"""


def render(data: dict) -> str:
    rows = []
    for p in data["providers"]:
        lines = []
        for b in p["balances"]:
            label = f" <small>{html.escape(b['label'])}</small>" if b["label"] else ""
            lines.append(f'<div class="amount">{b["amount"]:,.2f} {html.escape(b["currency"])}{label}</div>')
        if p["usable"] is False:
            lines.append('<p class="bad">Not enough credit for API calls.</p>')
        if p["note"]:
            lines.append(f"<p>{html.escape(p['note'])}</p>")
        if p["error"]:
            lines.append(f'<p class="bad">Could not read the balance: {html.escape(p["error"])}</p>')
        rows.append(f"<section><h2>{html.escape(p['name'])}</h2><div>{''.join(lines)}</div></section>")
    return PAGE % ("\n".join(rows), html.escape(data["checked"]))


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/":
            body, kind = render(balances()).encode(), "text/html; charset=utf-8"
        elif path == "/balances":
            body, kind = json.dumps(balances()).encode(), "application/json"
        elif path == "/openapi.json":
            body, kind = json.dumps(OPENAPI).encode(), "application/json"
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):  # the journal does not need a line per request
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
