# Chat with the LLM providers on jupiter (Open WebUI)

jupiter runs [Open WebUI](https://openwebui.com): a browser chat, on the LAN only,
with every model of DeepSeek, Venice and OpenRouter in one model picker; Venice's
default model is preselected. In a
terminal, `opencode` on jupiter (in a herdr pane, see
[jupiter-herdr.md](jupiter-herdr.md)) uses the same keys.

**URL:** <https://chat.jupiter.vezzalini.org>, through nginx
([jupiter-proxy.md](jupiter-proxy.md)). On jupiter itself: `http://127.0.0.1:8080`.

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.llm-chat`: Open WebUI container + sops env file, as a reusable module | `modules/llm-chat/default.nix` |
| Image pin (tier 2, [adding-software.md](adding-software.md)) | `pins/oci-images.json` → `open-webui` |
| Enabled, with the provider list (URL + secret name) | `services.llm-chat` in `hosts/jupiter/default.nix` |
| API keys + session key | `secrets/jupiter.yaml`, rendered into the env file by the module |
| opencode with the same keys | `modules/opencode`, imported by `home/server` |

All three providers speak the OpenAI API, so Open WebUI talks to them directly;
there is no LiteLLM in between. Add one only if several tools should share one
endpoint with per-key budgets.

It runs the official image, not nixpkgs' `open-webui`: that package is unfree, so
it is not on cache.nixos.org and jupiter had to compile it on every bump. The
image is pinned by tag and digest; `update-pins.yml` proposes newer tags as PRs.
Its data (`/var/lib/open-webui`) carried over from the native service.

## 1. First start (once)

1. Open <https://chat.jupiter.vezzalini.org> (or, before the proxy is set up,
   `ssh -L 8080:127.0.0.1:8080 sv@jupiter.local` and <http://localhost:8080>)
   **right after the first deploy** and create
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

**Default model**: `services.llm-chat.defaultModel` in `hosts/jupiter/default.nix`
(today Venice's own default, `deepseek-v4-1-flash-1017-uncensored`). Like the
connections it only applies while Open WebUI has no saved value: on an existing
install set it in Admin Panel → Settings → Models.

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

## 2b. Provider logos

Every model shows its provider's logo (DeepSeek, Venice, OpenRouter) in the
picker. Open WebUI stores icons per model in its database, so a script sets
them through the API:

```bash
scripts/open-webui-logos.py            # dry run: what would change
scripts/open-webui-logos.py --apply    # re-run when providers add models
```

- Logos: `modules/llm-chat/logos/` (LobeHub icons, MIT, 128 px; provenance and
  how to add one in its README). Provider = the connection a model comes from,
  matched by API hostname.
- Keeps each model's params and any icon set by hand (`--force` replaces those).
- Needs an admin API key in sops: `open-webui-api-key` in `secrets/jupiter.yaml`
  (create it under avatar → Settings → Account → API Keys, then
  `scripts/set-secret.sh jupiter open-webui-api-key`). jupiter does not use it.
- Writing an icon creates a database entry for the model; visibility does not
  change (models without explicit access grants are admin-only either way).

## 3. Maintenance

```bash
systemctl status podman-open-webui    # on jupiter; the health check flags it if failed
journalctl -u podman-open-webui -e
```

Chats, users and settings live in `/var/lib/open-webui` (SQLite). Back it up
with the rest of jupiter once restic is set up
([jupiter-setup.md §6](jupiter-setup.md#6-manual-steps-after-the-install)).
