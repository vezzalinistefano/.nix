# Chat with the LLM providers on jupiter (Open WebUI)

jupiter runs [Open WebUI](https://openwebui.com): a browser chat, private (the LAN, or
your devices through Tailscale: [jupiter-remote-access.md](jupiter-remote-access.md)),
with every model of DeepSeek, Venice and OpenRouter in one model picker; Venice's
default model is preselected. The models can search the web, run code in a
sandbox, make images, remember things about you and tell how much credit is
left ([§3](#3-what-the-models-can-do)). In a
terminal, `opencode` on jupiter (in a herdr pane, see
[jupiter-herdr.md](jupiter-herdr.md)) uses the same keys.

**URL:** <https://chat.jupiter.vezzalini.org>, through nginx
([jupiter-proxy.md](jupiter-proxy.md)). On jupiter itself: `http://127.0.0.1:8080`.

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.llm-chat`: Open WebUI container + sops env file, as a reusable module | `modules/llm-chat/default.nix` |
| Image pins (tier 2, [adding-software.md](adding-software.md)) | `pins/oci-images.json` → `open-webui`, `searxng`, `open-terminal` |
| Web search (SearXNG) and code sandbox (Open Terminal): two more containers on a private podman network `llm-chat` | same module, `webSearch.enable` and `terminal.enable` |
| Keys the containers share among themselves, generated on jupiter | `/var/lib/llm-chat-keys` (unit `llm-chat-keys`), not in sops |
| Enabled, with the provider list (URL + secret name) | `services.llm-chat` in `hosts/jupiter/default.nix` |
| API keys + session key | `secrets/jupiter.yaml`, rendered into the env file by the module |
| opencode, also behind the gateway | `modules/opencode`, imported by `home/server` ([jupiter-opencode.md](jupiter-opencode.md)) |

Open WebUI has **one provider: agentgateway**
(`https://gateway.jupiter.vezzalini.org/v1`, [jupiter-gateway.md](jupiter-gateway.md)).
The gateway holds the DeepSeek, Venice and OpenRouter keys and jupiter's own
model, lists every model as `<provider>/<model>` and logs what each request
cost (<https://gateway-ui.jupiter.vezzalini.org> → request log). Image
generation is the exception: it still calls Venice directly, the gateway does
not forward image requests.

**The repo decides the settings.** Open WebUI's saved configuration is switched
off (`ENABLE_PERSISTENT_CONFIG=False`): connections, default and task model,
web search, images, microphone and tool servers always come from
`services.llm-chat`. Admin Panel → Settings still opens and a change there
works, but only until the next restart. Chats, users, and per-model settings
(Admin Panel → Settings → Models: hide a model, default features) are data,
not configuration, and are kept.

It runs the official image, not nixpkgs' `open-webui`: that package is unfree, so
it is not on cache.nixos.org and jupiter had to compile it on every bump. The
image is pinned by tag and digest; `update-pins.yml` proposes newer tags as PRs.
Its data (`/var/lib/open-webui`) carried over from the native service.

## 1. First start (once)

1. Open <https://chat.jupiter.vezzalini.org> (or, before the proxy is set up,
   `ssh -L 8080:127.0.0.1:8080 sv@jupiter.vezzalini.org` and <http://localhost:8080>)
   **right after the first deploy** and create
   your account: the first account becomes **admin**. Later sign-ups land as
   *pending* and cannot chat until the admin approves them.
2. Optional, to close sign-ups completely: Admin Panel → Settings → General →
   *Enable New Sign Ups* off.
3. Admin Panel → Settings → Connections lists one OpenAI connection, the
   gateway; the model picker shows every model of every provider (some 600).
   Hide the ones you never use in Admin Panel → Settings → Models.

## 2. Keys and providers

The chat holds one key, the gateway's (`agentgateway-client-key`). The provider
keys belong to the gateway; to change one:

```bash
scripts/set-secret.sh jupiter openrouter-api-key   # or deepseek-/venice-api-key
git commit secrets/jupiter.yaml && git push         # then nsync jupiter
```

**Default model**: `services.llm-chat.defaultModel` in `hosts/jupiter/default.nix`
(today Venice's own default, `venice/deepseek-v4-1-flash-1017-uncensored`), and
`taskModel` for titles and tags. Model names carry the gateway's prefix.

To add a provider, add it to the gateway
([jupiter-gateway.md](jupiter-gateway.md#3-providers)); the chat needs nothing.

**What a chat cost**: the gateway's request log has one row per request with
tokens and cost. A single message is several requests: the answer, plus the
title, tags and follow-up suggestions (the task model), plus a search query
when web search is on.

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

## 3. What the models can do

| Capability | How | Turned on by |
| --- | --- | --- |
| Call tools by themselves | Open WebUI's native tool calling, its default | nothing to set |
| Web search and reading pages | SearXNG container, a self-hosted meta search (no API key, no cost) | `webSearch.enable` |
| Run code and shell commands, keep files | Open Terminal container, a Linux sandbox | `terminal.enable` |
| Make images | Venice's images API, model `venice-sd35` | `imageGeneration` |
| Remember facts about you across chats | Open WebUI memories, on by default | nothing to set |
| Say how much credit is left | the credits page as a tool ([jupiter-credits.md](jupiter-credits.md)) | `toolServers` |
| Cheap model for titles, tags, search queries | Venice's default model, whatever the chat uses | `taskModel` |

All of it is `services.llm-chat` in `hosts/jupiter/default.nix`.

**In a chat**: the buttons under the message box switch web search, image
generation and the sandbox ("Sandbox", under the terminal icon) on for that
chat; the credits tool is under the tools icon. To have one always on, set it
as a default for the model: Admin Panel → Settings → Models → the model (or the
global defaults) → Default Features / Tools. A model without tool support
ignores all of this: pick one that has it.

**What the repo sets** (nothing to fill in by hand; a value changed in the
Admin Panel returns to this at the next restart):

| Setting | Value |
| --- | --- |
| Web search engine / SearXNG query URL | `searxng` / `http://searxng:8080/search` |
| Terminal connection | URL `http://open-terminal:8000`, Bearer key: `sudo sed -n 's/^OPEN_TERMINAL_API_KEY=//p' /var/lib/llm-chat-keys/open-terminal.env` on jupiter |
| Tool server | `https://credits.jupiter.vezzalini.org`, path `openapi.json`, no auth |
| Images | engine OpenAI, base URL `https://api.venice.ai/api/v1`, the Venice key, model `venice-sd35` |

**The sandbox** is a container of its own: it does not see jupiter's files or
secrets, and it is limited to 4 CPUs and 4 GiB (`terminal.cpus`,
`terminal.memory`). It does have network access, to install packages and fetch
data, so code a model runs there can reach the internet and whatever the LAN
lets jupiter reach. Its home (`/home/user`) is the podman volume
`open-terminal-home` and survives restarts; wipe it with
`sudo systemctl stop podman-open-terminal && sudo podman volume rm open-terminal-home`.

**SearXNG** is not published: only the chat reaches it, as `searxng` on the
private network. Its settings (JSON output on, bot detection off) are generated
by the module.

## 4. Maintenance

```bash
systemctl status podman-open-webui podman-searxng podman-open-terminal   # on jupiter
journalctl -u podman-open-webui -e
sudo podman exec open-webui curl -s 'http://searxng:8080/search?q=nixos&format=json' | head -c 300
```

The health check flags any of them if failed. Search that returns nothing:
look at `journalctl -u podman-searxng -e` (an upstream engine blocking the IP
shows there).

Chats, users and settings live in `/var/lib/open-webui` (SQLite). Back it up
with the rest of jupiter once restic is set up
([jupiter-setup.md §6](jupiter-setup.md#6-manual-steps-after-the-install)).
