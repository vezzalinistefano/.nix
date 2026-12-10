# Provider credits on jupiter

<https://credits.jupiter.vezzalini.org> shows what is left with DeepSeek, Venice
and OpenRouter, read live from each provider's balance API. The same numbers
are a tool in the chat: ask any model "how much credit do I have left?"
([jupiter-chat.md §3](jupiter-chat.md#3-what-the-models-can-do)).

Private like every web UI on jupiter (the LAN, or your devices through Tailscale:
[jupiter-remote-access.md](jupiter-remote-access.md)) and **without a login**: the
page shows amounts, never keys.

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.ai-credits`: the service, as a reusable module | `modules/ai-credits/default.nix` |
| The program (Python, standard library only) | `modules/ai-credits/credits.py` |
| Enabled, with the list of accounts | `services.ai-credits` in `hosts/jupiter/default.nix` |
| Published as `credits.jupiter.vezzalini.org` | `services.reverse-proxy.hosts.credits` ([jupiter-proxy.md](jupiter-proxy.md)) |
| Registered as a chat tool | `services.llm-chat.toolServers` in `hosts/jupiter/default.nix` |

Tier 1 of [adding-software.md](adding-software.md): our own script, run by
nixpkgs' `python3` as a systemd service with a throwaway user. It uses the API
keys already in `secrets/jupiter.yaml`; systemd hands them over
(`LoadCredential`), nothing new to store.

| URL | Returns |
| --- | --- |
| `/` | the page (refreshes every 5 minutes) |
| `/balances` | the same as JSON |
| `/openapi.json` | description of `/balances`, which is what makes it a tool |

Answers are cached for one minute, so reloading does not hammer the providers.

## 1. What each provider reports

| Provider | API | Shown |
| --- | --- | --- |
| DeepSeek | `GET https://api.deepseek.com/user/balance` | total balance per currency |
| Venice | `GET https://api.venice.ai/api/v1/billing/balance` | USD, DIEM of the current epoch, bundled and earned credits (the ones the account has) |
| OpenRouter | `GET https://openrouter.ai/api/v1/credits`, else `/api/v1/key` | see below |

**Venice needs an Admin key for the balance**: an inference key (the one the
chat uses) gets `HTTP 401`. The page uses `venice-admin-api-key` (Venice →
Settings → API → new key, type Admin), stored with
`scripts/set-secret.sh jupiter venice-admin-api-key`. An Admin key can manage
the account's keys, so only this service gets it; everything else keeps
`venice-api-key`.

**OpenRouter needs a management key for the account balance.** With the normal
API key the page only says what that key has spent (and what is left of its
limit, if it has one). To see the balance:

1. OpenRouter → Settings → Management Keys → create one.
2. Store it: `scripts/set-secret.sh jupiter openrouter-management-key`
3. In `services.ai-credits.providers` (`hosts/jupiter/default.nix`) set the
   OpenRouter entry's `keySecret = "openrouter-management-key";`, commit, deploy.

A management key cannot run models, so the chat and opencode keep the normal
one.

## 2. Adding a provider

Each provider has its own balance API, so a new one needs a few lines of code:
a function in `credits.py` returning `{"balances": [...], "usable": ...}`, its
name in `KINDS`, and the same name in the `kind` enum in `default.nix`. Then one
more entry in `services.ai-credits.providers`.

## 3. Maintenance

```bash
systemctl status ai-credits        # on jupiter; the health check flags it if failed
curl -s http://127.0.0.1:8091/balances | jq
```

A provider that cannot be read shows the reason on the page instead of a
number (`HTTP 401`: the key is wrong or was revoked, or on Venice is not an Admin key; `HTTP 403` on Venice: the
key is restricted to other IP addresses).
