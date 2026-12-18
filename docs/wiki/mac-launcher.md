# The launcher on the Macs (Sol)

**ABOUTME:** What replaced Raycast on the Macs: Sol on Cmd+Space, window keys (Rectangle),
the permissions to grant on a new Mac, and what was tried before.

The Macs have no Raycast. [Sol](https://github.com/ospfranco/sol) (open source, native)
is the launcher (apps, files, calculator and more; check its settings for what is on).
It is not in nixpkgs, so it is a Homebrew cask (`sol`, `modules/launcher/darwin.nix`). `modules/launcher/default.nix` switches Spotlight's own Cmd+Space
off (symbolic hotkey 64), which takes effect after logging out and in on a new Mac.

The first version was [choose](https://github.com/chipsenkbeil/choose) with shell scripts
and skhd keys; it was plain and slow (every key press ran a script that rebuilt the list),
so it was replaced. The clipboard recorder and its launchd agent went with it. An old
history may remain in `~/.local/state/clipboard-history`; delete it by hand.

## Setting it up on a new Mac

Sol's preferences are not declared in Nix (the app keeps them itself). After the first
`drs`:

1. Open Sol, grant Accessibility access (System Settings > Privacy & Security).
2. In Sol's settings set the global shortcut to Cmd+Space, and turn on the features you
   want (clipboard history, emoji, file search) if it has them.
3. Log out and in once so Spotlight's Cmd+Space is really off.

## Window keys (Rectangle)

[Rectangle](https://rectangleapp.com) is installed as a Homebrew cask, not from nixpkgs: the nixpkgs build is ad-hoc signed and macOS never lists it under Accessibility, so its keys do nothing. It runs in the background with its recommended keys:
Ctrl+Alt+Left/Right/Up/Down for halves, Ctrl+Alt+Return to maximise, Ctrl+Alt+D/F/G for
thirds, Ctrl+Alt+Cmd+Left/Right to move a window to the other display. Its menu bar icon
lists them all. Change a key in its preferences, or pin it in
`targets.darwin.defaults."com.knollsoft.Rectangle"`.

## Permissions on a new Mac

| What | Where | Why |
| --- | --- | --- |
| Sol | Privacy & Security > Accessibility | global key, paste from the clipboard history |
| Rectangle | Privacy & Security > Accessibility | moving windows |
| skhd | Privacy & Security > Accessibility | the other global keys (Alacritty, dictation) |

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Cmd+Space opens Spotlight | log out and in; System Settings > Keyboard > Keyboard Shortcuts > Spotlight must be off |
| Cmd+Space does nothing | Sol running, shortcut set in its settings, Accessibility granted |
| Sol missing | `brew list --cask sol`; `drs` installs it |
