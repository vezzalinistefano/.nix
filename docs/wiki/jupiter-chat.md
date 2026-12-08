# Chat with the LLM providers on jupiter (Open WebUI)

jupiter runs [Open WebUI](https://openwebui.com): a browser chat, on the LAN only,
with every model of DeepSeek, Venice and OpenRouter in one model picker. In a
terminal, `opencode` on jupiter (in a herdr pane, see
[jupiter-herdr.md](jupiter-herdr.md)) uses the same keys.

**URL:** <http://jupiter.local:8080>

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.llm-chat`: Open WebUI + sops env file, as a reusable module | `modules/llm-chat/default.nix` |
| Enabled, with the provider list (URL + secret name) | `services.llm-chat` in `hosts/jupiter/default.nix` |
| API keys + session key | `secrets/jupiter.yaml`, rendered into the env file by the module |
| opencode with the same keys | `modules/opencode`, imported by `home/server` |

All three providers speak the OpenAI API, so Open WebUI talks to them directly;
there is no LiteLLM in between. Add one only if several tools should share one
endpoint with per-key budgets.

The package is **unfree**, so it is not on cache.nixos.org: jupiter builds it
itself, the first time and on every Open WebUI version bump (~10-20 min of the
nightly auto-upgrade).

## 1. First start (once)

1. Open <http://jupiter.local:8080> **right after the first deploy** and create
   your account: the first account becomes **admin**. Later sign-ups land as
   *pending* and cannot chat until the admin approves them.
2. Optional, to close sign-ups completely: Admin Panel → Settings → General →
   *Enable New Sign Ups* off.
3. Admin Panel → Settings → Connections should list the three OpenAI
   connections; the model picker then shows all their models. Hide the ones
   you never use in Admin Panel → Settings → Models.

## 2. Keys and providers

The keys are the same as callisto's. To change one:

```bash
scripts/set-secret.sh jupiter openrouter-api-key   # or deepseek-/venice-api-key
git commit secrets/jupiter.yaml && git push         # or nrs jupiter right away
```

The service restarts by itself when the rendered env file changes.

**Open WebUI keeps its connection settings in its own database** after the
first start (`/var/lib/open-webui`): environment changes to URLs or keys only
apply to a fresh database. On a running install, edit them in Admin Panel →
Settings → Connections instead (or reset the connections there).

To add a provider: store its key (`scripts/set-secret.sh jupiter <name>-api-key`),
append `{ url = "<OpenAI-compatible base URL>"; keySecret = "<name>-api-key"; }`
to `services.llm-chat.providers` in `hosts/jupiter/default.nix` (the module
declares the secret and builds the env file), deploy, then add it by hand in
Connections on the running install.

Another host can get the same chat: import `modules/llm-chat` and sops-nix,
set `services.llm-chat`.

## 3. Maintenance

```bash
systemctl status open-webui           # on jupiter; the health check flags it if failed
journalctl -u open-webui -e
```

Chats, users and settings live in `/var/lib/open-webui` (SQLite). Back it up
with the rest of jupiter once restic is set up
([jupiter-setup.md §6](jupiter-setup.md#6-manual-steps-after-the-install)).
