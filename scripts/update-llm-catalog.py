#!/usr/bin/env python3
"""Refresh pins/llm-catalog.json: the models and prices of the LLM providers that
agentgateway's built-in catalog does not know (Venice, OpenRouter).

agentgateway (modules/agentgateway) uses the file for two things: /v1/models
lists these models as <provider>/<model>, and every request gets its cost in
the request log. Both providers publish their models with prices on a public
endpoint, so no key is needed.

Usage: scripts/update-llm-catalog.py          rewrite the file
       scripts/update-llm-catalog.py --check  exit 1 if the file would change

Prices are USD per million tokens, as agentgateway's catalog wants them.
See docs/wiki/jupiter-gateway.md.
"""

import json
import sys
import urllib.request
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "pins" / "llm-catalog.json"
MILLION = Decimal(1_000_000)


def get(url):
    req = urllib.request.Request(
        url, headers={"User-Agent": "llm-catalog-updater", "Accept": "application/json"}
    )
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)["data"]


def money(value):
    """A price as a plain decimal string, or None when unknown or not a price."""
    if value is None:
        return None
    d = Decimal(str(value))
    if d < 0:  # OpenRouter marks "depends on the model picked" with -1
        return None
    # agentgateway rejects the whole catalog for a price with more than 6 decimals
    d = d.quantize(Decimal("0.000001"), rounding=ROUND_HALF_UP)
    return format(d.normalize(), "f") if d else "0"


def entry(name, rates, context=None, output=None):
    model = {}
    if name:
        model["name"] = name
    rates = {k: v for k, v in rates.items() if v is not None}
    if "input" in rates or "output" in rates:
        model["rates"] = rates
    limits = {k: v for k, v in (("context", context), ("output", output)) if v}
    if limits:
        model["limits"] = limits
    return model


def per_million(value):
    """OpenRouter prices are per token."""
    if value in (None, ""):
        return None
    return money(Decimal(str(value)) * MILLION)


def openrouter():
    models = {}
    for m in get("https://openrouter.ai/api/v1/models"):
        p = m.get("pricing") or {}
        top = m.get("top_provider") or {}
        models[m["id"]] = entry(
            m.get("name"),
            {
                "input": per_million(p.get("prompt")),
                "output": per_million(p.get("completion")),
                "cacheRead": per_million(p.get("input_cache_read")),
                "cacheWrite": per_million(p.get("input_cache_write")),
                "reasoning": per_million(p.get("internal_reasoning")),
            },
            m.get("context_length"),
            top.get("max_completion_tokens"),
        )
    return models


def venice():
    models = {}
    for m in get("https://api.venice.ai/api/v1/models"):  # text models only
        spec = m.get("model_spec") or {}
        p = spec.get("pricing") or {}

        def usd(key):
            return money((p.get(key) or {}).get("usd"))

        models[m["id"]] = entry(
            spec.get("name"),
            {"input": usd("input"), "output": usd("output"), "cacheRead": usd("cache_input")},
            spec.get("availableContextTokens") or m.get("context_length"),
            spec.get("maxCompletionTokens"),
        )
    return models


def main():
    catalog = {
        "providers": {
            "openrouter": {"models": dict(sorted(openrouter().items()))},
            "venice": {"models": dict(sorted(venice().items()))},
        }
    }
    text = json.dumps(catalog, indent=1, ensure_ascii=False) + "\n"
    old = OUT.read_text() if OUT.exists() else ""
    counts = ", ".join(f"{k}: {len(v['models'])}" for k, v in catalog["providers"].items())
    if "--check" in sys.argv[1:]:
        print(f"{OUT.name}: {'up to date' if text == old else 'would change'} ({counts})")
        return 0 if text == old else 1
    OUT.write_text(text)
    print(f"{OUT.name}: {'unchanged' if text == old else 'written'} ({counts})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
