# agentgateway on jupiter (one key for LLMs, MCP and local models)

[agentgateway](https://agentgateway.dev) is the one entry point for agents and
apps on jupiter. It has two faces:

| Address | For | Login |
| --- | --- | --- |
| `https://gateway.jupiter.vezzalini.org` | programs: the API | `Authorization: Bearer <key>` (sops secret `agentgateway-client-key`). A browser gets `401`: that is normal |
| `https://gateway-ui.jupiter.vezzalini.org` | you: the admin UI | Authelia ([jupiter-auth.md](jupiter-auth.md)) |

Both are private like every web UI on jupiter: the LAN, or Tailscale
([jupiter-remote-access.md](jupiter-remote-access.md)). The provider keys stay
on jupiter; clients only ever hold the one gateway key.

What the API serves:

| Path | What |
| --- | --- |
| `/v1/...` | OpenAI-compatible LLM API. Models are `<provider>/<model>`: `local/qwen3-vl-4b` (jupiter's CPU, [jupiter-local-llm.md](jupiter-local-llm.md)), `deepseek/...`, `venice/...`, `openrouter/...` |
| `/mcp` | n8n's MCP and the credits API merged into one MCP server; tools are named `<server>_<tool>` (`n8n_…`, `credits_…`) |
| `/whisper/v1/audio/transcriptions` | local Whisper ([jupiter-dictation.md](jupiter-dictation.md)) |

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.agentgateway`: container, config, settings below | `modules/agentgateway/default.nix` |
| Providers, MCP servers, routes | `services.agentgateway` in `hosts/jupiter/default.nix` |
| Image, tag + digest | `pins/oci-images.json` (`agentgateway`) |
| Proxy host `gateway` (no Authelia: the key is the login) | `services.reverse-proxy.hosts.gateway` |
| Proxy host `gateway-ui` (Authelia) | `services.reverse-proxy.hosts.gateway-ui` |
| Home page tile "Gateway": opens the UI, shows up/down | `hosts/jupiter/homepage.nix` |
| State: request log, session key | `/var/lib/agentgateway` on jupiter |

Tier 2 of [adding-software.md](adding-software.md): not in nixpkgs. The config
holds secrets, so sops renders it at activation
(`/run/secrets/rendered/agentgateway.yaml`); the container uses the host
network and listens on `127.0.0.1` only:

| Port | What |
| --- | --- |
| 3100 | the API (published as `gateway`) |
| 15000 | admin UI, `/ui` (published as `gateway-ui`) |
| 15020 | Prometheus metrics, `/metrics` (not published) |
| 15021 | readiness, `/healthz/ready` (the home page's up/down check) |

## 1. The admin UI

`https://gateway-ui.jupiter.vezzalini.org`, or the "Gateway" tile on the home
page. It shows the loaded configuration (gateways, models, MCP servers,
policies), a playground to try a model or an MCP tool, and the request log.

- **It cannot change anything** (`config.storage.mode = readOnly`): the repo is
  the truth. To change a provider or a setting, edit the Nix files and `nsync`.
- **It shows the configuration, provider keys included.** That is why it sits
  behind Authelia; never set `forwardAuth.enable = false` on `gateway-ui`.
- **Request log**: every LLM call with its model, tokens, timing and cost, kept
  in `/var/lib/agentgateway/agentgateway.db` (SQLite). Prompts and answers are
  not stored (`accessLog.database.llm = metadata`): private documents and
  health data pass through here. Cost is only filled in for models agentgateway
  has prices for. Nothing prunes the file; it grows by one small row per
  request (`du -h /var/lib/agentgateway` now and then).

## 2. Settings, and why

All in `modules/agentgateway/default.nix`, written for one household and a few
clients. Field names are those of the v1.8.1 schema.

| Setting | Value | Why |
| --- | --- | --- |
| `config.adminAddr`, `statsAddr`, `readinessAddr` | `127.0.0.1:<port>` | by default the metrics and readiness servers listen on every interface |
| `config.storage.mode` | `readOnly` | the UI shows, the repo decides |
| `config.database.url` + `accessLog.database.llm` | SQLite, `metadata` | a request log without the content (option `requestLog.enable`) |
| `SESSION_KEY` | made once in `/var/lib/agentgateway/session.env` | MCP session IDs are encrypted; the key is in no repo and survives restarts |
| `llm.discovery` | `disabled` | `/v1/models` lists the four `<provider>/*` patterns instead of 75 OpenAI models per provider that the provider does not have |
| `llm.policies.timeout` | first byte within 10 min, no silence longer than 5 min | a hung provider cannot hold a request forever; long enough for the CPU model |
| `llm.policies.retry` | 2 retries, 1 s apart, on 429/502/503/504 | rides out a provider hiccup |
| `llm.policies.localRateLimit` | 120 requests a minute over all clients (option `requestsPerMinute`, `null` = none) | a runaway agent loop gets `429` instead of burning credits |
| `mcp.failureMode` | `failOpen` | n8n being down does not remove the credits tools, and vice versa (the default takes `/mcp` down whole) |
| `mcp.prefixMode` | `always` | tool names do not change when a server is added or is down |
| `mcp.sseKeepAlive` | `30s` | nginx closes a stream that is silent for 60 s |
| routes (`/whisper/`) timeout | 5 min | bounds a transcription |
| container | `--cap-drop=ALL`, `no-new-privileges`, non-root | it needs no privilege |

## 3. Providers

Declared in `services.agentgateway.providers` (`hosts/jupiter/default.nix`),
nothing to set up in the UI:

| Name | Where it goes | Key (sops, `secrets/jupiter.yaml`) |
| --- | --- | --- |
| `local` | llama.cpp on jupiter, `127.0.0.1:8180` | none |
| `deepseek` | `https://api.deepseek.com/v1` | `deepseek-api-key` |
| `venice` | `https://api.venice.ai/api/v1` | `venice-api-key` |
| `openrouter` | `https://openrouter.ai/api/v1` | `openrouter-api-key` |

A request for `deepseek/deepseek-chat` goes to DeepSeek as `deepseek-chat`: the
prefix picks the provider and is removed. Any model the provider has works;
there is no list to maintain.

**Add a provider** (anything OpenAI-compatible):

```nix
{
  name = "mistral";
  url = "https://api.mistral.ai/v1";
  keySecret = "mistral-api-key";
}
```

then `scripts/set-secret.sh jupiter mistral-api-key`, commit, push, `nsync jupiter`.

MCP servers (`mcpServers`) and plain HTTP services behind the key (`routes`)
are added the same way, in the same block.

## 4. Once

- `scripts/authelia-secrets.sh jupiter sv` creates the client key (and copies it to
  callisto for dictation).
- n8n's MCP token: n8n → Settings → MCP access → copy the token, then
  `scripts/set-secret.sh jupiter n8n-mcp-token`.
- Macs: put the key in the Keychain (dictation and any client read it there):
  `security add-generic-password -a "$USER" -s agentgateway -w`

## 5. Use it

```bash
key=...   # sops -d --extract '["agentgateway-client-key"]' secrets/jupiter.yaml

# which providers are there
curl -s https://gateway.jupiter.vezzalini.org/v1/models -H "Authorization: Bearer $key"

# a chat completion on jupiter's own model
curl -s https://gateway.jupiter.vezzalini.org/v1/chat/completions \
  -H "Authorization: Bearer $key" -H 'Content-Type: application/json' \
  -d '{"model":"local/qwen3-vl-4b","messages":[{"role":"user","content":"ciao"}]}'

# Claude Code: n8n and the credits tools as one MCP server (restart Claude Code after)
claude mcp add --transport http jupiter https://gateway.jupiter.vezzalini.org/mcp \
  --header "Authorization: Bearer $key"
```

Any OpenAI-compatible client works with base URL
`https://gateway.jupiter.vezzalini.org/v1` and the key. Already using it:
dictation ([jupiter-dictation.md](jupiter-dictation.md)) and the chat's microphone
([jupiter-chat.md](jupiter-chat.md)).

## 6. Next steps, not done

- **One key per client, with a budget.** Today every client shares one key, so
  the request log cannot tell them apart. `llm.policies.apiKey.keys[]` takes
  several keys, each with `metadata`, `allowedModels` and `budgets` (a limit in
  `USD` or `Tokens` over a rolling window, `Audit` or `Block` when exceeded).
  It needs one new secret per client, and a USD budget only counts models
  agentgateway has prices for.
- **Failover between providers.** `llm.virtualModels[].routing.failover` serves
  one public model name from several real ones in priority order. It needs a
  decision on which model stands in for which.

## 7. Troubleshooting

- `journalctl -u podman-agentgateway`: a config error names the field. The
  config can be checked before deploying against the release's schema:
  `nix eval --raw '.#nixosConfigurations.jupiter.config.sops.templates."agentgateway.yaml".content' > /tmp/ag.json`,
  then `nix shell nixpkgs#check-jsonschema -c check-jsonschema --schemafile config.json /tmp/ag.json`
  with `config.json` from
  `https://raw.githubusercontent.com/agentgateway/agentgateway/<tag>/schema/config.json`.
- **`401` in the browser on `gateway`**: expected, it is the API. The page is
  `gateway-ui`.
- **`429`**: the rate limit (120 a minute). Raise `requestsPerMinute` if a real
  workload needs more.
- **A request dies after 10 minutes**: the timeout. A non-streaming call to the
  CPU model on a very long document can get there; ask for a streamed answer.
- **An MCP server's tools are missing**: that server is down or refuses the
  token; the others keep working. The log says
  `upstream '<name>' failed … skipping`.
- **The container does not start after a reboot**: `systemctl status
  agentgateway-session-key` must have created
  `/var/lib/agentgateway/session.env`.
- Up or down: `curl -s 127.0.0.1:15021/healthz/ready` on jupiter.
