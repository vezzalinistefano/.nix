# Theming (Modus: WCAG AAA dark + light)

**ABOUTME:** The two base16 schemes behind stylix, the contrast guarantee, how to switch
the desktop between dark and light on callisto, and how wallpapers are picked and rotated.

## The schemes

| File | Variant | Used by |
| --- | --- | --- |
| `modules/stylix/schemes/modus-vivendi.yaml` | dark | every host (default) |
| `modules/stylix/schemes/modus-operandi.yaml` | light | callisto, `light` specialisation |

They are plain base16 YAML files in the same nested format as `pkgs.base16-schemes`, so they
feed stylix like any upstream theme (`modules/stylix/default.nix` points `base16Scheme` at the
dark one with `lib.mkDefault`). Everything stylix themes follows automatically: Hyprland, waybar,
mako, hyprlock, GTK/Qt, terminals, bat, btop…

The colours are Protesilaos Stavrou's [Modus themes](https://github.com/protesilaos/modus-themes),
copied verbatim from the `modus-themes-vivendi-palette` and `modus-themes-operandi-palette`
constants in `modus-themes.el` and mapped onto base16:

| base16 | Modus name | Vivendi | Operandi |
| --- | --- | --- | --- |
| base00 | bg-main | `#000000` | `#ffffff` |
| base01 | bg-dim | `#1e1e1e` | `#f2f2f2` |
| base02 | bg-inactive | `#303030` | `#e0e0e0` |
| base03 | border | `#646464` | `#9f9f9f` |
| base04 | fg-dim | `#989898` | `#595959` |
| base05–07 | fg-main | `#ffffff` | `#000000` |
| base08 | red | `#ff5f59` | `#a60000` |
| base09 | yellow-warmer | `#fec43f` | `#884900` |
| base0A | yellow | `#d0bc00` | `#6f5500` |
| base0B | green | `#44bc44` | `#006800` |
| base0C | cyan | `#00d3d0` | `#005e8b` |
| base0D | blue-warmer | `#79a8ff` | `#3548cf` |
| base0E | magenta-cooler | `#b6a0ff` | `#531ab6` |
| base0F | rust | `#db7b5f` | `#8a290f` |

The shapes follow the same idea: square corners and no shadows in Hyprland, mako, hyprlock and
fuzzel, and a flat waybar strip with text labels instead of icons.

## The AAA guarantee

WCAG AAA asks for a contrast ratio of at least **7:1** for normal text. The palettes are chosen so
every pair actually rendered on screen clears it:

- main text (`base05`) on the three background tiers,
- dim text (`base04`) and every accent as text on `base00`,
- the inverse blocks: urgent (`base08`), active workspace (`base0D`), and `base0E`.

Modus only promises 7:1 against `bg-main`: its accents and `fg-dim` drop to 5.5–6.8:1 on
`bg-dim` (`base01`). The checker therefore tests them on `base00` only, and the bar draws
everything on `base00`. Do not put accent or dim text on `base01`/`base02`.

`base03` is a background-tier colour (borders, disabled states) and is intentionally not used
as text anywhere. Stylix maps terminal "bright black" to it, which TUIs (Claude Code, opencode)
use for secondary text, so `modules/alacritty` overrides bright black to `base04` and pins
Alacritty's `dim` colours to the AAA set (its default darkens dim text to 2/3, below 7:1).

Modus Vivendi's main text is pure `#ffffff` on `#000000` (21:1), which glows on a dark screen
and tires the eyes over long sessions. In dark mode Alacritty softens it to `#d4d4d4`
(foreground, normal white and selection text): 14.2:1 on `base00` and 8.9:1 on the selection
(`base02`), still well above AAA. Bright white stays `#ffffff` for emphasis; the light
(Operandi) variant is unchanged.

Check it locally (also runs in CI as `checks.contrast`):

```bash
python3 scripts/check-aaa-contrast.py                     # both schemes
python3 scripts/check-aaa-contrast.py path/to/scheme.yaml # one scheme
nix flake check                                           # format, scripts and contrast
nix build .#checks.aarch64-darwin.contrast                # just the contrast check; x86_64-linux on the NixOS hosts
```

The check fails below 7.0, so change a palette value until it passes. When adding waybar CSS,
only use `base04`/`base05` (or an accent that passes the checker) for text; colour pairs are
listed in `PAIRS` in the script.

**Caveat — translucency.** The guarantee is for solid colours. Alacritty is opaque (it forces
`window.opacity = 1.0`, and uses the shared monospace font at 15 pt);
the other terminals run at 90% opacity, so over a bright wallpaper the *effective* contrast can
dip below 7:1. Set `stylix.opacity.terminal = 1.0` for a strict guarantee. The bar is opaque.

## Switching dark ↔ light on callisto

The light theme is a NixOS specialisation (`hosts/callisto/theme.nix`), so both variants are
built together and switching is instant — no rebuild, and upgrades (`nsync`) keep
working:

```bash
sudo /run/current-system/specialisation/light/bin/switch-to-configuration switch   # light
sudo /run/current-system/bin/switch-to-configuration switch                        # back to dark
```

dconf's `color-scheme` follows `stylix.polarity`, so GTK apps and websites flip too. The Macs
have no specialisation mechanism: they stay on Modus Vivendi.

Wallpapers are independent of the scheme; see [Wallpapers](#wallpapers) for the rotation and
the contrast caveat.

## Wallpapers

`modules/awww` keeps the background in `~/Pictures/Wallpapers` and rotates it every five
minutes (timer `wallpaper-rotate`, plus a random pick when the daemon starts). The folder is
created empty by home-manager: drop any 16:9 image (`jpg`, `jpeg`, `png`, `webp`, `gif`) in and
it joins the rotation. The last pick
is remembered in `${XDG_CACHE_HOME:-~/.cache}/wallpaper`, so a rotation moves on instead of
repeating the same image.

| Command | What it does |
| --- | --- |
| `wallpaper-next` | pick another image now (never the current one) and remember it |
| `wallpaper-pick` | pick a specific image from a fuzzel list and remember it |
| `wallpaper-apply` | put the remembered image back on every output |
| `wallpaper-fetch "<terms>" [n]` | download `n` (default 8) 16:9 SFW images of at least 1920x1080 from Wallhaven into the folder |

`wallpaper-fetch` defaults to the **general** category, not anime: even restricted to `purity=100`
the anime category keeps producing blushing girls in lingerie, and the collection drifted that
way. It also sorts the `3M` toplist instead of by favourites, which is what pushed the popular
waifu art to the top. Override per call with `-c` (Wallhaven bitmask: `100` general, `010` anime,
`001` people), `-p` (`100` safe, `110` +sketchy, `001` nsfw), `-s` sorting and `-r` toplist
window — e.g. `wallpaper-fetch -c 110 -p 110 "sci-fi city" 5`.

Images that turned out too lewd move to `_out/` inside the folder: the rotation globs only the
top level, so one `mv` back re-adds them. `wallpaper-pick` lists them too and moves one back in on
the spot.

Bindings on callisto: `Super+W` rolls the dice (`wallpaper-next`), `Super+Shift+W` opens the
picker (`wallpaper-pick`).

The daemon only paints the outputs that exist when an image arrives, so a monitor connected
later would stay black until the next rotation. The `wallpaper-watch` unit (part of
`graphical-session.target`) follows Hyprland's `.socket2.sock` and re-applies the remembered
image on `monitoradded`.

Keep at least one light-ish image in the folder: the 7:1 guarantee covers solid colours, not
text drawn over art, and the light variant looks wrong against dark art.

## Fonts

JetBrains Mono for code, Inter for the UI, IBM Plex Serif for serif. All free (SIL OFL) and in
nixpkgs. They replaced Aporetic (an Iosevka build), which was too narrow and tall.

| stylix slot | Family | Size |
| --- | --- | --- |
| monospace (terminals, editor) | JetBrains Mono | 12 pt (Alacritty 15 pt) |
| sansSerif (bar, GTK/Qt, fuzzel) | Inter | 11 pt (9 pt on macOS) |
| serif | IBM Plex Serif | — |
| emoji | Noto Color Emoji / Apple Color Emoji | — |

Notifications (mako) use Inter at 13 pt. None of these fonts has Nerd Font glyphs and nothing
depends on them: waybar and tmux use text labels, starship loads its `plain-text-symbols`
preset, Neovim's lualine shows `E W I H` and `LSP:`, and `mini.icons` is set to
its `ascii` style (`modules/nixvim/plugins/mini.nix`). The one exception is herdr's status area (`tab_bar_right`), which uses a few
glyphs: `modules/stylix` installs `nerd-fonts.symbols-only` as a fallback font (glyphs only, no letters),
and terminals pick it up on their own. Any other tool that needs icons should use the same font
rather than a patched family.

**herdr** sets every Modus token explicitly in `modules/herdr/config.toml` (backgrounds `#000000`,
text `#d4d4d4`, accent `#79a8ff`; Operandi in `[theme.custom.light]`), so it looks the same in any
terminal. **Spotifast** (a cask, outside stylix) gets `modules/spotifast/modus-vivendi.json` and
`modus-operandi.json` in its themes folder; on the Macs `modules/spotifast/theme.nix` also selects
Vivendi in `settings.json` (only while the app is closed; Spotifast has one custom-theme slot, so
Operandi is picked by hand in Settings).

## Waybar

One opaque `base00` strip on the top edge with a `base03` rule underneath, no pills, no
rounding, no icons. Readings are short text labels separated by thin rules:
`net <ssid> 72%`, `mem 4.1/15G`, `disk 38%`, `vol 40%`, `bri 60%`, `bat 81%` (`chg`/`ac` when
on power). Memory and disk turn `base0A` at 80% and invert to `base08` at 92%; the memory
tooltip has the swap and clicking it opens btop, the disk tooltip has used/free for `/`.
The active workspace is a solid `base0D` block.
