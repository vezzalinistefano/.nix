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
| herdr itself (pinned version, seeds `~/.config/herdr/config.toml`) | `modules/herdr`, flake input `herdr` |

The unit is marked `X-RestartIfChanged=false`: the daily auto-upgrade never
restarts it, because a restart kills every pane and agent. A herdr bump therefore
only takes effect at the next reboot or with a deliberate restart (§4).
`herdr server stop` stops it for good (until reboot); a crash restarts it.

## 1. Attach from a client (once per machine)

From callisto or a Mac (herdr is installed on both by `modules/herdr`):

```bash
herdr machine add sv@jupiter.local --label jupiter
herdr                                   # jupiter now shows in the sidebar next to Local
```

`machine add` finds the running server on jupiter and saves the profile. If it
offers to *install* herdr, something is wrong: the Nix one is on jupiter's PATH
and the service should already be running; answer No and see §5.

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
herdr --remote sv@jupiter.local
```

Or the tmux way: `ssh sv@jupiter.local`, then `herdr` there (it attaches to the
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
     Host jupiter.local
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
auto-upgrade install it. The running server stays on the old version until it is
restarted. Restarting **ends every pane and agent**, so do it when they are idle:

```bash
herdr --machine jupiter agent list           # anything still working?
ssh sv@jupiter.local systemctl --user restart herdr
```

A reboot of jupiter (pending kernel, §2 of the runbook) has the same effect:
herdr restores the workspace layout, not the processes.

## 5. Troubleshooting

- **Client shows `! auth` / Attention**: `ssh sv@jupiter.local` must work on its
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
