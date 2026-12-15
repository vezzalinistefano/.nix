# herdr server on jupiter

jupiter runs an always-on [herdr](https://herdr.dev) server: coding agents work in
its panes around the clock, and callisto or a Mac attaches over SSH to watch,
answer prompts and detach again. Closing the laptop does not stop anything.
Day-to-day keys and CLI: [herdr-cheatsheet.md](herdr-cheatsheet.md).

## 0. How it is built

| Piece | Where |
| --- | --- |
| `herdr server` as a systemd **user** service `herdr.service` | `modules/herdr-server/default.nix` |
| Imported on headless hosts, with `claude-code` and `direnv` | `home/server/default.nix` |
| `linger = true` for `sv` (user services start at boot, survive logout) | `hosts/jupiter/default.nix` |
| herdr itself (pinned version, installs `~/.config/herdr/config.toml` from the repo copy) | `modules/herdr`, flake input `herdr` |

The unit is marked `X-RestartIfChanged=false`: an upgrade never
restarts it, because a restart kills every pane and agent. A herdr bump therefore
only takes effect at the next reboot or with a deliberate restart (§4).
`herdr server stop` stops it for good (until reboot); a crash restarts it.

## 1. Attach from a client

The saved machines are declared in `modules/herdr/default.nix` (`machines`):
every host gets the same list minus itself, so `herdr` on a Mac shows jupiter
and callisto next to Local, on callisto it shows jupiter, on jupiter callisto.

| Label | SSH target | Reachable from |
| --- | --- | --- |
| `jupiter` | `sv@jupiter.vezzalini.org` | LAN, and anywhere through Tailscale |
| `callisto` | `sv@callisto.local` | LAN only (avahi) |

Each switch merges them into herdr's own file,
`~/.local/state/herdr/client/endpoints.json` (herdr rewrites it, so it is not a
Nix symlink). Machines added by hand with `herdr machine add` stay;
`herdr machine disable <id>` on a managed one sticks across switches. To add a
host, add a line to `machines` and authorize the other hosts' SSH keys on it.

A machine only connects if the client's SSH key is in the target's
`openssh.authorizedKeys.keys`, and the target's herdr server is running (always
on jupiter; on callisto only while herdr is open there), otherwise its row shows
Attention. The first connection may need `herdr machine reconnect <label>` in a
terminal to accept the host key. If a setup prompt offers to *install* herdr on
jupiter, something is wrong: the Nix one is on its PATH and the service should
already be running; answer No and see §5.

The work Mac is a machine too, from callisto, when both are on the home LAN (the
Mac is not on the tailnet). Its Remote Login is on and key-only, accepting only
callisto's key (`modules/openssh`, enabled in `hosts/SWS000135`); the user there
is `stefanovezzalini`. There is no always-on server on the Mac, so `machine add`
starts one:

```bash
herdr machine add stefanovezzalini@SWS000135.local --label SWS000135
```

One-off attach without saving a machine (jupiter's whole UI in this terminal,
local keybindings):

```bash
herdr --remote sv@jupiter.vezzalini.org
```

Or the tmux way: `ssh sv@jupiter.vezzalini.org`, then `herdr` there (it attaches to the
same server).

From scripts or another agent, any socket command works with a prefix:

```bash
herdr --machine jupiter agent list
herdr --machine jupiter workspace create --cwd ~/src/api --label api --no-focus
```

## 2. First-time setup on jupiter (manual, once)

Attach (§1) and do these in a jupiter pane; none of it is in the repo because
it is credentials:

1. **Claude Code login**: run `claude` and follow the login URL from the laptop
   browser. The token stays in `~/.claude` on jupiter.
2. **Git access to GitHub**, pick one:
   - *Agent forwarding* (no key on jupiter): add to the client's `~/.ssh/config`
     ```text
     Host jupiter.vezzalini.org
       ForwardAgent yes
     ```
     herdr hands the forwarded agent to its panes while a client is attached.
     Pushes fail when nobody is attached.
   - *Own key* (agents can push unattended): `ssh-keygen -t ed25519`, add
     `~/.ssh/id_ed25519.pub` to GitHub (ideally as a deploy key per repo), and
     `gh auth login` for the `gh` CLI.
3. **Git identity**: home/common sets it; check with `git config user.email`.
4. **Projects**: clone into `~/src/<repo>`, open a workspace there
   (`prefix+shift+n`), `direnv allow` if the repo has an `.envrc`.
5. **herdr plugins** (optional, as on the laptop, see `modules/herdr/default.nix`)
   and `herdr integration install claude` for more precise agent states.

## 3. Daily use

- Tab names follow tmux's `automatic-rename`, on every host
  (`modules/herdr/autoname.zsh`, a zsh hook): the directory at a prompt (`~` at
  home), the program while it runs (`nvim`, `claude`, `ssh:jupiter`), after a
  one-second delay so short commands do not flicker. A tab renamed by hand keeps
  its name; `herdr-tab-auto` in that tab turns automatic naming back on.
- Start an agent: new workspace on jupiter → `claude` in a pane, or a
  worktree per branch (`prefix+shift+g`) to run several in parallel.
- Leave: `prefix+q` detaches; the sidebar keeps showing jupiter's agents and
  their state (`working`/`blocked`/`done`) while the client runs.
- A `blocked` agent is waiting for an approval: jump to it with `prefix+o`.

## 4. Maintenance

The weekly health check (`scripts/server-health.sh`,
[jupiter-maintenance.md](jupiter-maintenance.md)) includes the herdr service.

```bash
systemctl --user status herdr          # on jupiter
journalctl --user -u herdr -e          # its logs (plus ~/.config/herdr/*.log)
herdr status server                    # version, socket, compatibility
```

**Updating herdr**: bump the `herdr` input in `flake.nix`, push, let the
next `nsync` install it. The running server stays on the old version until it is
restarted. Restarting **ends every pane and agent**, so do it when they are idle:

```bash
herdr --machine jupiter agent list           # anything still working?
ssh sv@jupiter.vezzalini.org systemctl --user restart herdr
```

A reboot of jupiter (pending kernel, §2 of the runbook) has the same effect:
herdr restores the workspace layout, not the processes.

## 5. Troubleshooting

- **Client shows `! auth` / Attention**: `ssh sv@jupiter.vezzalini.org` must work on its
  own first (key-only); then `herdr machine reconnect jupiter`.
- **Server not running**: `systemctl --user start herdr` on jupiter. If it was
  never started after a boot, check linger: `loginctl show-user sv -p Linger`
  must say `yes`.
- **Two servers / socket in use**: a `herdr` started by hand over SSH while the
  service was down owns the socket. `herdr server stop`, then
  `systemctl --user start herdr`.
- **`claude` or another tool missing in a pane**: panes inherit the service's
  environment; the binary must come from the Nix config (`home/server`), not a
  manual install.
