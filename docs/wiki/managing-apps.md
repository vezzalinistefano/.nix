# Managing apps and updates

How a GUI app or CLI tool gets onto the machine with this flake, which pattern to use for a new one, and how to keep everything up to date.
For a fresh machine, start with [new-host-setup.md](new-host-setup.md).
The general rule for any new package or service (native, pinned container or pinned build, and how versions are updated) is [adding-software.md](adding-software.md); this page adds the Mac-specific choices.

## 1. Pick the install pattern

| Situation | Pattern | Example | Where |
| --- | --- | --- | --- |
| CLI tool in nixpkgs | home-manager package or module | `ripgrep`, `lazygit` | `home/common/default.nix` or `modules/<tool>/default.nix` |
| GUI app in nixpkgs **and** as a Homebrew cask | switchable app (nix or Homebrew per host) | spotify, brave, slack, sioyek, signal | `modules/<app>/{app,default,darwin}.nix` |
| GUI app only as a cask in the main Homebrew tap | cask in `homebrew.nix`, config in a module if needed | `linearmouse`, `claude` | `hosts/common/homebrew.nix` (+ `modules/linearmouse`) |
| Same, but the app deserves its own notes or may get configuration later | small darwin module declaring the cask | Wispr Flow | `modules/wispr-flow/darwin.nix` |
| GUI app only in a **third-party tap** | small darwin module declaring tap + cask | Spotifast (`crmne/tap`) | `modules/spotifast/darwin.nix` |
| Brew formula not in nixpkgs, or one that must link against Homebrew | `homebrew.brews` | `libpq` | `hosts/common/homebrew.nix` |

Prefer nixpkgs when the package exists and works on `aarch64-darwin`: it is pinned in `flake.lock` and rolls back with the generation.
Prefer a cask when the app self-updates, needs a signed `.app` in `/Applications`, or is missing or broken in nixpkgs.

## 2. Switchable apps (nix or Homebrew)

Each folder holds:

- `app.nix`: `name`, `package` (nixpkgs attribute), `cask`, `default` (`"nix"` or `"homebrew"`).
- `default.nix`: the home-manager half, installs the nixpkgs package when the source is `"nix"`.
- `darwin.nix`: the nix-darwin half, declares `apps.<name>.source` and adds the cask when it is `"homebrew"`.

All three come from `modules/lib/mk-switchable-app.nix`. Override per host in `hosts/<HOSTNAME>/default.nix`:

```nix
apps.spotify.source = "nix";   # or "homebrew" or "external"
```

`"external"` installs nothing: use it when something outside this flake already puts the app in `/Applications`. On SWS000135 the company MDM (Fleet) installs and updates Slack, so `apps.slack.source = "external"` there. Two copies of an app share one bundle ID, and macOS then drops its notification banners.

To add one: copy an existing folder, edit `app.nix`, import `darwin.nix` in `hosts/common/default.nix` and `default.nix` in `home/darwin/default.nix`, `git add` the folder, then `drb`.

`apps.<name>` only exists on nix-darwin, so the switchable half installs nothing elsewhere: on callisto the same GUI apps come straight from `home/linux/default.nix` (`sioyek`, `telegram-desktop`, …), and an app with no nixpkgs package can add its own Linux half (Spotifast, below).

## 3. Casks from a third-party tap

When the app is only published through its author's tap, declare the tap and the fully qualified cask together in one module, so removing the module removes both:

```nix
# modules/spotifast/darwin.nix
_: {
  homebrew = {
    taps = [ "crmne/tap" ];
    casks = [ "crmne/tap/spotifast" ];
  };
}
```

Then import it in `hosts/common/default.nix` (all hosts) or in one `hosts/<HOSTNAME>/default.nix` (that host only).
nix-darwin merges `homebrew.taps` and `homebrew.casks` lists from every module, so `hosts/common/homebrew.nix` does not need to change.

Check the result without building:

```bash
nix eval .#darwinConfigurations.$(scutil --get LocalHostName).config.homebrew.casks --apply 'map (c: c.name)'
```

> Some upstream repos also ship a `flake.nix` with Darwin packages (Spotifast does). Using it as a flake input builds the app from source on every update and skips the signed `.app` from the cask, so the cask is the default choice here.

On Linux there is no cask, so `modules/spotifast/default.nix` builds that same flake input (`doCheck = false` halves the compile; it is not in the NixOS cache) and `home/linux` imports it.

### Spotifast notes

- Native Rust Spotify client, no browser engine. Playback needs Spotify **Premium**.
- First launch: create an app in the [Spotify developer dashboard](https://developer.spotify.com/dashboard) with redirect URI `http://127.0.0.1:8989/login` and **Web API** ticked, then paste the Client ID into Spotifast.
- Theme: Modus (`modules/spotifast/modus-*.json`, same palettes as stylix). On the Macs `drs` copies them into `~/Library/Application Support/me.paolino.spotifast/themes/` and selects Vivendi in `settings.json` if the app is closed; Spotifast has a single custom-theme slot, so Operandi is picked in Settings.
- It is installed next to the regular `spotify` app, not instead of it. It appears as a Spotify Connect device named **Spotifast**.

### Wispr Flow notes

- Voice dictation with AI editing ([wisprflow.ai](https://wisprflow.ai)). Cask `wispr-flow` from the main Homebrew tap, declared in `modules/wispr-flow/darwin.nix` and imported in `hosts/common/default.nix`, so every Mac gets it. The module has no tap line because the cask is in the main tap.
- **Macs only.** There is no Linux build (checked 2026-12-03: the downloads page only offers a "Vote to build for Linux" button), so it is not on callisto or jupiter.
- Cloud service: it needs a Wispr account, and what you dictate is processed on Wispr's servers. Keep that in mind on a work Mac.
- First launch: sign in, then grant **Microphone** and **Accessibility** in System Settings > Privacy & Security. macOS does not let nix-darwin grant these.
- Settings (hotkey, dictionary, snippets) live in the app and the account, not in this repo. The app updates itself.

## 4. Updating

Two independent sources of versions:

| What | Pinned by | Update with |
| --- | --- | --- |
| nixpkgs, home-manager, nixvim, stylix, nix-darwin, other inputs | `flake.lock` | `nix flake update` (all) or `nix flake update <input>` |
| Homebrew casks and brews | Homebrew itself | `drs` (`onActivation.autoUpdate` and `upgrade` are `true`), or `brew upgrade --cask` |

Automatic (nothing to do): every Monday `.github/workflows/update-lock.yml` opens a
`chore: update flake.lock` PR. `lock-automerge.yml` merges it once its last commit is 3 days
old (`COOLDOWN_DAYS`) and CI is green. Nothing installs it by itself: a notification every
Monday reminds you to update (`modules/update-reminder`), with `git pull` and `drs` on a Mac
and `nsync` for jupiter and callisto. Close the PR to stop an update, or merge it by hand to
skip the cooldown for an urgent security fix.

By hand:

```bash
cd ~/.nix
nix flake update      # or: nix flake update nixpkgs
drb                   # build only, catches evaluation and build errors
drs                   # switch
git commit flake.lock -m "chore: update flake inputs"
```

Run `nix flake update` as your user, not with `sudo`, or `flake.lock` ends up owned by root.
On recent Nix, positional arguments to `nix flake update` are input names. Point at another flake with `--flake <path>`.

### When an update breaks the build

Input updates can remove or rename options. Example: after a nixvim bump, `plugins.lsp.servers.schemastore` no longer exists and `modules/nixvim/plugins/lsp.nix` fails to evaluate.

1. Read the option path in the error and check the input's changelog or option search for the new name.
2. To unblock immediately, restore the previous pins: `git checkout flake.lock && drs`.
3. Or keep the new pins for everything except the broken input: `git checkout flake.lock`, then `nix flake update <other inputs>`.
4. Already switched to a bad generation: `sudo darwin-rebuild --rollback`.

## 5. Troubleshooting audio (Spotify and Bluetooth headphones)

Not nix-related, kept here because it comes up with the music apps.

| Symptom | Check |
| --- | --- |
| No sound, app shows paused | Spotify Connect may be playing on another device. Pick **This computer** in the device menu. |
| Low quality or silence with AirPods | AirPods also selected as **input** switch to the call profile. Set input to the built-in microphone (System Settings > Sound > Input). |
| Two devices with the same AirPods name | Make sure the pair you are wearing is the one selected in Control Center > Sound. |
| Output changed while playing | Quit and reopen the app (⌘Q). |

Inspect from the terminal:

```bash
system_profiler SPAudioDataType | grep -E "Default|Transport"
osascript -e 'get volume settings'
osascript -e 'tell application "Spotify" to get player state'
```
