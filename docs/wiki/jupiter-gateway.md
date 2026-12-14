# agentgateway on jupiter (one key for LLMs, MCP and local models)

[agentgateway](https://agentgateway.dev) at `https://gateway.jupiter.vezzalini.org`
is the one entry point for agents and apps. Every request needs
`Authorization: Bearer <key>` (sops secret `agentgateway-client-key`); the
provider keys stay on jupiter.

| Path | What |
| --- | --- |
| `/v1/...` | OpenAI-compatible LLM API. Models are `<provider>/<model>`: `local/qwen3-vl-4b` (jupiter's CPU, [jupiter-local-llm.md](jupiter-local-llm.md)), `deepseek/...`, `venice/...`, `openrouter/...` |
| `/mcp` | n8n's MCP and the credits API merged into one MCP server |
| `/whisper/v1/audio/transcriptions` | local Whisper ([jupiter-dictation.md](jupiter-dictation.md)) |

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.agentgateway`: container, config, secrets | `modules/agentgateway/default.nix` |
| Providers, MCP servers, routes | `services.agentgateway` in `hosts/jupiter/default.nix` |
| Image, tag + digest | `pins/oci-images.json` (`agentgateway`) |
| Proxy host `gateway` (no Authelia: the key is the login) | `services.reverse-proxy.hosts.gateway` |

Tier 2 of [adding-software.md](adding-software.md): not in nixpkgs. The config
holds secrets, so sops renders it at activation (`/run/secrets/rendered/agentgateway.yaml`);
the container uses the host network and listens on `127.0.0.1:3100`.

## 1. Once

- `scripts/authelia-secrets.sh jupiter sv` creates the client key (and copies it to
  callisto for dictation).
- n8n's MCP token: n8n → Settings → MCP access → copy the token, then
  `scripts/set-secret.sh jupiter n8n-mcp-token`.
- Macs: put the key in the Keychain (dictation and any client read it there):
  `security add-generic-password -a "$USER" -s agentgateway -w`

## 2. Use it

```bash
key=...   # sops -d --extract '["agentgateway-client-key"]' secrets/jupiter.yaml
curl -s https://gateway.jupiter.vezzalini.org/v1/models -H "Authorization: Bearer $key"
claude mcp add --transport http jupiter https://gateway.jupiter.vezzalini.org/mcp \
  --header "Authorization: Bearer $key"
```

## 3. Troubleshooting

- `journalctl -u podman-agentgateway`: a config error names the field.
- The config was written from the v1.8.1 reference without running the binary;
  if a field is rejected on first start, compare with
  `https://raw.githubusercontent.com/agentgateway/agentgateway/v1.8.1/schema/config.md`.
