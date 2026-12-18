# Brief: herdr UI rework

You are tuning herdr (pinned in `flake.nix`, input `herdr`) for one person, Ste.
The goal is small, deliberate changes that fit how Ste already works. Do not
redesign anything. Read the repo-root `AGENTS.md` first; this file adds to it.

## How Ste works (what the setup shows)

- **tmux and Vim muscle memory.** The prefix is `ctrl+a`. `\` and `-` split the pane,
  `prefix+c` makes a new tab, `prefix+g` opens lazygit and `prefix+a` opens a scratch
  claude, both in popups. `ctrl+hjkl` moves across nvim splits and herdr panes
  (vim-herdr-navigation). New keys must not collide with these, or with the shell
  passthrough in `HERDR_NAV_PASSTHROUGH_RE` (`modules/hyprland`).
- **One workspace per task, one git worktree per branch** under
  `~/.herdr/worktrees/<repo>/<branch>`. Several Claude agents run in parallel. Ste
  reviews their diffs with herdr-reviewr (`prefix+v`) and decides on merges.
  `AGENT-WORKFLOW.md` is a proposal (advisor/worker/reviewer) that has not been built
  yet; do not build it here.
- **Attention is the scarce thing.** Ste needs to see at a glance which agent is
  blocked or done. Toasts go to the system (`[ui.toast] delivery = "system"`: mako
  on Hyprland, terminal-notifier on the Macs).
- **Three places, one config.** It runs on callisto (Hyprland, Ghostty), on the Macs
  (Ghostty, opened by skhd) and on jupiter as an always-on server that clients attach
  to over SSH (`modules/herdr-server`, `docs/wiki/jupiter-herdr.md`). Anything you
  change must make sense locally and over `--remote`.
- **Look.** Modus Vivendi is used everywhere else (Modus Operandi with callisto's
  `light` specialisation), with AAA contrast and JetBrains Mono. There are **no
  Nerd Font glyphs** in the bar, tmux, starship and Neovim (plain text,
  `docs/wiki/theming.md`); the one exception is herdr's `tab_bar_right`, which uses
  a few glyphs from the symbols-only fallback font. herdr has explicit Modus colours
  (every token set in `config.toml`) and `status_indicators = "symbols"`.
- **Taste.** Ste wants concise configs with comments that explain *why* and point at
  the tmux or nvim equivalent. Write plain English and keep the wording consistent.
  Change what is worth changing and nothing else.

## What to look at

1. The theme: does herdr 0.9.5 have a custom or base16 theme, or a built-in close to
   Modus? If it can be driven from stylix (`config.lib.stylix.colors`), prefer that,
   so the light specialisation follows along.
2. Status indicators and sidebar: text instead of glyphs if JetBrains Mono does not have
   them. Blocked and done agents should stand out.
3. Missing keys that a tmux user would reach for (zoom, last pane or tab, rename
   workspace, close stale workspaces), without breaking the existing ones.
4. Anything in `[ui]` that reduces noise when 5 or more agents run.

To find the options, use `herdr config check`, the docs at https://herdr.dev/llms.txt,
and the source of the pinned version (`nix flake metadata`, then read the input's
source in the store). Do not guess option names.

## Rules

- `modules/herdr/config.toml` is the source of truth: every switch after it
  changed copies it over the live `~/.config/herdr/config.toml` (previous one in
  `config.toml.bak`) and reloads the running server. Edit the repo file and say
  in your report that it applies at the next `drs`/`nsync`. **Do not edit the
  live file or restart the running server yourself**, because agents are working
  in it right now.
- If the theme moves to Nix (generated from stylix), the file stops being purely
  writable. Propose this, weigh what Ste would lose (the Settings UI writes the
  file), and do not do it without asking.
- Validate every change: `HOME=$(mktemp -d)`, put the seed there, run
  `herdr config check`.
- Keep `docs/wiki/herdr-cheatsheet.md` in sync with any key you add or change.
- Commit on your branch with a conventional message (`feat(herdr): ...`). Do not
  push or open a PR.

## Report back

Return a short list: each change, why it fits how Ste works, and anything you
chose not to do along with the reason.
