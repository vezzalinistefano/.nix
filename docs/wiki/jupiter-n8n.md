# n8n on jupiter

Workflow automation at **<https://n8n.jupiter.vezzalini.org>** (LAN only, through
nginx: [jupiter-proxy.md](jupiter-proxy.md)).

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.n8n-container`: official image on `127.0.0.1:5678` | `modules/n8n/default.nix` |
| Image pin, tracking the `stable` channel | `pins/oci-images.json` → `n8n` |
| Enabled, public URL | `hosts/jupiter/default.nix` |
| `n8n.jupiter.vezzalini.org` → `127.0.0.1:5678` | `services.reverse-proxy.hosts.n8n` |
| Credential encryption key | `n8n-encryption-key` in `secrets/jupiter.yaml` |
| Workflows, credentials, executions (SQLite) | `/var/lib/n8n` |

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
the LAN only. A service on the internet calling a webhook needs a tunnel or a
port forward, which is not set up.

## 2. Maintenance

```bash
systemctl status podman-n8n          # on jupiter; the health check flags it if failed
journalctl -u podman-n8n -e
```

Updates come as `chore(pins): n8n …` PRs; read the release notes (database
migrations run on start) and back up `/var/lib/n8n` before merging a minor or
major bump.
