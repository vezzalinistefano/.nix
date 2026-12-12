# n8n on jupiter

Workflow automation at **<https://n8n.jupiter.vezzalini.org>** (through nginx:
[jupiter-proxy.md](jupiter-proxy.md); on the LAN, or from your devices through
Tailscale: [jupiter-remote-access.md](jupiter-remote-access.md)).

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.n8n-container`: official image on `127.0.0.1:5678` | `modules/n8n/default.nix` |
| Image pin, tracking the `stable` channel | `pins/oci-images.json` → `n8n` |
| Enabled, public URL | `hosts/jupiter/default.nix` |
| `n8n.jupiter.vezzalini.org` → `127.0.0.1:5678` | `services.reverse-proxy.hosts.n8n` |
| Credential encryption key | `n8n-encryption-key` in `secrets/jupiter.yaml` |
| Workflows, credentials, executions (SQLite) | `/var/lib/n8n` |
| n8n Assistant's code sandbox (API + privileged runner) | `services.n8n-container.sandbox` |
| Sandbox images (api, runner, sandbox: one version) | `pins/oci-images.json` → `n8n-sandbox` |
| Web search for n8n Assistant | the chat's SearXNG (`searxngUrl`, network `llm-chat`) |

Tier 2 of [adding-software.md](adding-software.md): nixpkgs has n8n and a NixOS
module, but the package is unfree (Sustainable Use License), so it is not on
cache.nixos.org and would be compiled on jupiter at every bump.

**Versions**: n8n publishes betas with higher numbers on its `next` channel
(e.g. 3.6.0 while `stable` is 3.5.4), so the pin has `"track": "stable"` and
`update-pins.yml` only proposes the version the `stable` tag points at.

**The encryption key** encrypts every credential stored in n8n. It is generated
once and kept in sops, so a restore of `/var/lib/n8n` on a rebuilt machine
still decrypts them. Never change it on an existing install.

## 1. First start

Open the URL and create the owner account (the first visitor becomes owner, so
do it right after the deploy). Telemetry, version notifications and the
onboarding survey are off.

Webhooks get `https://n8n.jupiter.vezzalini.org/webhook/...` URLs: reachable on
the LAN and the tailnet only. A service on the internet calling a webhook needs a tunnel or a
port forward, which is not set up.

## 2. n8n Assistant and its sandbox

n8n Assistant (n8n's built-in AI helper) runs the code it writes in a sandbox.
Regular Code nodes do not need it. jupiter runs n8n's own sandbox service, the
setup n8n's installer uses, so workflow data never leaves the machine:

- `n8n-sandbox-api` (`http://sandbox-api:8080` for n8n) hands each run to
- `n8n-sandbox-runner`, Docker-in-Docker that starts one `n8n-sandbox-service-sandbox`
  container per run.

All three live on the private podman network `n8n`, nothing published on the
host. Keys between them are generated on jupiter (`/var/lib/n8n-sandbox-keys`,
root only), mTLS certificates by upstream's script into the
`n8n-sandbox-tls` volume (`n8n-sandbox-certs.service`).

**Security**: the runner is `--privileged`, as upstream ships it outside
Kubernetes (only Kubernetes with Sysbox avoids it). Code that escapes it is
root on jupiter. It is capped (`sandbox.memory` 4g, `sandbox.cpus` 4, 4096
processes) and reachable only from n8n.

**Model**: `services.n8n-container.assistant` in `hosts/jupiter/default.nix`,
DeepSeek V4.1 Flash on Venice (`deepseek-v4-1-flash`, key `venice-api-key`).
Any OpenAI-compatible provider works: change `url`, `model` (it must support
tool calls) and `keySecret`, then deploy. A model chosen in n8n (Settings →
Assistant) overrides this one.

**Updates**: the three images ship as one release and are one pin; a
`chore(pins): n8n-sandbox …` PR moves all of them (`"also"` in the pin).

```bash
systemctl status podman-n8n-sandbox-api podman-n8n-sandbox-runner
journalctl -u podman-n8n-sandbox-runner -e
```

## 3. Maintenance

```bash
systemctl status podman-n8n          # on jupiter; the health check flags it if failed
journalctl -u podman-n8n -e
```

Updates come as `chore(pins): n8n …` PRs; read the release notes (database
migrations run on start) and back up `/var/lib/n8n` before merging a minor or
major bump.

## 4. Timezone and scheduled workflows

n8n gets `TZ` and `GENERIC_TIMEZONE` from `time.timeZone` (Europe/Rome); every
other podman container on jupiter (the sandbox, Open WebUI, SearXNG, Open
Terminal) gets the host's zone from `containers.conf` (`tz = "local"`, in
`hosts/jupiter/default.nix`). That setting is read when a container is created,
so after changing it restart the containers once, or reboot.

A Schedule Trigger only fires once the workflow is **published**: a saved draft
never runs. Workflows that should report failures set **Error Alert** (Telegram)
as their error workflow in the workflow settings; it runs for production
executions only, not manual tests.
