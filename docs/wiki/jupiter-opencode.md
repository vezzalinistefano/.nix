# opencode server on jupiter

jupiter runs opencode as an always-on server: sessions keep going with nobody
attached, the opencode CLI on jupiter (for example in a herdr pane) uses it, and
its web UI is at **<https://code.jupiter.vezzalini.org>**. Provider keys
(DeepSeek, Venice, OpenRouter) come from sops, like on callisto.

## 0. How it is built

| Piece | Where |
| --- | --- |
| `opencode serve --service` on `127.0.0.1:4096`, systemd **user** service `opencode` | `modules/opencode-server/default.nix` |
| The `opencode` wrapper that loads the API keys from `/run/secrets` | `modules/opencode/default.nix` |
| Imported on headless hosts | `home/server/default.nix` |
| `code.jupiter.vezzalini.org` → `127.0.0.1:4096` | `services.reverse-proxy.hosts.code` in `hosts/jupiter/default.nix` |
| Linger (starts at boot, survives logout) | `users.users.sv.linger` in `hosts/jupiter/default.nix` |

`--service` makes it the "background service" the CLI looks for, so `opencode`
run anywhere on jupiter attaches to it instead of starting a private one
(`opencode service status` shows `http://127.0.0.1:4096`).

Like herdr, the unit is `X-RestartIfChanged=false`: upgrades never cut running
sessions; a new opencode takes over at the next reboot or with
`systemctl --user restart opencode`.

## 1. Access: pairing

The web UI loads for anyone who reaches it, but its API answers **401** until
the browser is paired. On jupiter (e.g. `ssh sv@jupiter.local`):

```bash
opencode pair --url https://code.jupiter.vezzalini.org
```

It prints a one-time link (and a QR code for the phone) valid for 5 minutes;
open it in the browser that should get access. Never use `--remote`: it exposes
the server to the internet through opencode's tunnel.

## 2. Maintenance

```bash
systemctl --user status opencode        # on jupiter; the health check flags it if stopped
journalctl --user -u opencode -e
```

Sessions and settings: `~/.local/share/opencode` (SQLite). Updating: opencode
comes from nixpkgs (tier 1), so it moves with the weekly flake.lock PR; restart
the service when no session is running.
