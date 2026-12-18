# herdr cheatsheet

**ABOUTME:** Day-to-day keys and commands for herdr, as set by the seed
`modules/herdr/config.toml`, with the tmux equivalent where there is one.

The prefix is `ctrl+a`, as in tmux. `prefix+?` lists every binding that is live.
In herdr a **tab** is a tmux window and a **workspace** is a tmux session; there is
one workspace per task and one git worktree per branch under
`~/.herdr/worktrees/<repo>/<branch>`.

## Panes

| Keys | Action | tmux |
| --- | --- | --- |
| `ctrl+h/j/k/l` | move across nvim splits and herdr panes (vim-herdr-navigation) | `M-hjkl` |
| `prefix+h/j/k/l` | focus pane left/down/up/right | same |
| `prefix+;` | last pane | same |
| `prefix+\` / `prefix+-` | split side by side / stacked | same |
| `prefix+z` | zoom the pane | same |
| `prefix+x` | close the pane | same |
| `prefix+shift+r` | resize mode (`prefix+r` reloads the config) | - |
| `prefix+[` | copy mode | same |
| `prefix+e` | open the scrollback in `$EDITOR` | - |

## Tabs and workspaces

| Keys | Action | tmux |
| --- | --- | --- |
| `prefix+c` | new tab, no name prompt (`prefix+shift+c` too) | `c` / `C` |
| `prefix+,` | rename tab (`prefix+shift+t` too) | same |
| `prefix+n` / `prefix+p` | next / previous tab | same |
| `prefix+1..9` | tab 1-9 | same |
| `prefix+&` | close tab (`prefix+shift+x` too) | same |
| `prefix+(` / `prefix+)` | previous / next workspace | same |
| `prefix+shift+l` | back to the last workspace (herdr-navigator) | `L` |
| `prefix+$` | rename workspace (`prefix+shift+w` too) | same |
| `prefix+w` | workspace picker | `w` |
| `prefix+t` | fuzzy jump to workspaces, agents, projects (herdr-navigator) | - |
| `prefix+/` | session navigator | - |
| `prefix+shift+n` | new workspace | - |
| `prefix+shift+g` | new worktree workspace for a branch | - |
| `prefix+shift+d` | close the workspace (the checkout stays on disk) | - |
| `prefix+ctrl+d` | delete the worktree checkout (asks first, keeps the branch) | - |
| `prefix+b` | toggle the sidebar | - |
| `prefix+q` | detach | `d` |

## Agents

The sidebar sorts agents by attention: blocked first, then done, then working.
`×` blocked, `✓` done, `◐` working, `○` idle. Each agent takes two lines (three for Claude):
state glyph, agent and state in words (blocked red, done green), what Claude is doing, then
workspace and tab. Spaces show branch and ahead/behind. The tab row is at the bottom, hidden
while there is one tab, with zoom, host and clock on the right. Splits have no frame, like tmux.

| Keys | Action |
| --- | --- |
| `prefix+>` / `prefix+<` | next / previous agent in that order (from a non-agent pane, `prefix+>` goes to the most urgent) |
| `prefix+o` | open what the last notification was about |
| `prefix+v` | review the agent's diff beside it (herdr-reviewr) |
| `prefix+a` | scratch claude in a popup (tmux `a`) |
| `prefix+g` | lazygit in a popup (tmux `g`) |

## Config

| Keys / command | Action |
| --- | --- |
| `prefix+r` / `herdr server reload-config` | reload `~/.config/herdr/config.toml` |
| `prefix+s` | settings (choosing a theme there turns off the light/dark switch) |
| `herdr config check` | validate the config |

The repo's `modules/herdr/config.toml` is the source of truth. herdr needs a
writable file (Settings rewrites it), so it is copied, not linked: every switch
(`drs`, `nsync`) after the repo copy changed replaces the live file and reloads
the running server (panes and agents keep running). The previous live file is
kept as `~/.config/herdr/config.toml.bak`, so a change made in Settings lasts
until the next change of the repo copy: move the ones worth keeping into the
repo file.

The theme is Modus (Vivendi, and Operandi when the terminal background is light, as
on callisto's `light` specialisation); see [theming.md](theming.md). Remote use and the
jupiter server: [jupiter-herdr.md](jupiter-herdr.md).
