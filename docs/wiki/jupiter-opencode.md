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
| Server password (sops → env file) | `hosts/jupiter/default.nix` (`sops.templates."opencode-server.env"`) |
| `opencode-jupiter`, the client on callisto | `modules/opencode-jupiter/default.nix` |
| `code.jupiter.vezzalini.org` → `127.0.0.1:4096` | `services.reverse-proxy.hosts.code` in `hosts/jupiter/default.nix` |
| Linger (starts at boot, survives logout) | `users.users.sv.linger` in `hosts/jupiter/default.nix` |

`--service` makes it the "background service" the CLI looks for, so `opencode`
run anywhere on jupiter attaches to it instead of starting a private one
(`opencode service status` shows `http://127.0.0.1:4096`).

Like herdr, the unit is `X-RestartIfChanged=false`: upgrades never cut running
sessions; a new opencode takes over at the next reboot or with
`systemctl --user restart opencode`.

## 1. Connecting

Everything below works at home and, through Tailscale, from any network:
callisto, the Macs and the phone are on the tailnet
([jupiter-remote-access.md](jupiter-remote-access.md)).

The server has a password (`opencode-server-password` in `secrets/jupiter.yaml`,
given to the service as `OPENCODE_PASSWORD` through a sops-rendered env file).
The API answers 401 without it.

**Terminal UI from callisto** (agents and tools run on jupiter, same sessions as
the web UI):

```bash
opencode-jupiter          # extra arguments go to opencode: -c continues the last session
```

`opencode-jupiter` (`modules/opencode-jupiter`, on callisto via `home/linux`)
decrypts the password with the local age key at launch and runs
`opencode --server https://code.jupiter.vezzalini.org` with it; the password is
never exported in the shell.

**Browser or the opencode app**: pair once per browser. On jupiter:

```bash
opencode pair --url https://code.jupiter.vezzalini.org
```

It prints a one-time link (and a QR code for the app) valid for 5 minutes; the
browser keeps a session cookie for 30 days. Never use `--remote`: it exposes the
server to the internet through opencode's tunnel.

**On jupiter itself** (e.g. in a herdr pane): plain `opencode` attaches to the
same server.

Ignore `opencode machine add`: that is an experimental feature for linking
another computer as a place for tools to run, not for clients.

**Changing the password**: `scripts/set-secret.sh jupiter opencode-server-password`,
deploy, then `systemctl --user restart opencode` on jupiter (the unit never
restarts by itself; this ends running sessions and signs browsers out).

## 2. Repositories

Repositories live **on jupiter**, not on the client. The server keeps only
sessions (in `~/.local/share/opencode`). Each session belongs to a directory on
jupiter, and the agent reads, edits and runs commands there. A client
(browser, app, `opencode-jupiter`) only shows the session.

- Clone into one place, e.g. `~/src/<repo>`, and open projects from there.
- jupiter needs its own git credentials to push: an SSH key on GitHub, limited
  to the repos agents should touch. jupiter is personal like callisto, so no work repos.
- Move work between machines with git (push on jupiter, pull on the laptop),
  never by syncing folders.
- jupiter's home is **not backed up** (the restic backup is callisto's):
  unpushed work exists only there.

## 3. Maintenance

```bash
systemctl --user status opencode        # on jupiter; the health check flags it if stopped
journalctl --user -u opencode -e
```

Sessions and settings: `~/.local/share/opencode` (SQLite). Updating: opencode
comes from nixpkgs (tier 1), so it moves with the weekly flake.lock PR; restart
the service when no session is running.
