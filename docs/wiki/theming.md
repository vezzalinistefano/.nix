# Theming (WCAG AAA dark + light)

**ABOUTME:** The two base16 schemes behind stylix, the contrast guarantee, how to switch
the desktop between dark and light on callisto, and how wallpapers are picked and rotated.

## The schemes

| File | Variant | Used by |
| --- | --- | --- |
| `modules/stylix/schemes/svn-aaa-dark.yaml` | dark | every host (default) |
| `modules/stylix/schemes/svn-aaa-light.yaml` | light | callisto, `light` specialisation |

They are plain base16 YAML files in the same nested format as `pkgs.base16-schemes`, so they
feed stylix like any upstream theme (`modules/stylix/default.nix` points `base16Scheme` at the
dark one with `lib.mkDefault`). Everything stylix themes follows automatically: Hyprland, waybar,
mako, hyprlock, GTK/Qt, terminals, bat, btop…

Design: a cool near-black background with light text (dark) and an off-white background with
dark text (light). Accents are muted on purpose — on a light background a saturated colour
cannot reach 7:1, so the light accents are deep teal/forest/plum/navy/olive.

## The AAA guarantee

WCAG AAA asks for a contrast ratio of at least **7:1** for normal text. The palettes are chosen so
every pair actually rendered on screen clears it:

- primary/secondary text on the three background tiers,
- every accent as text on the bar background and on the bar pills,
- the inverse pills: clock (`base0D`), urgent (`base08`), active workspace (`base0E`).

`base03` is a background-tier colour (borders, disabled states) and is intentionally not used
as text anywhere. Stylix maps terminal "bright black" to it, which TUIs (Claude Code, opencode)
use for secondary text, so `modules/alacritty` overrides bright black to `base04` and pins
Alacritty's `dim` colours to the AAA set (its default darkens dim text to 2/3, below 7:1).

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
`window.opacity = 1.0`, uses Atkinson Hyperlegible Mono as `AtkynsonMono Nerd Font` at 15 pt);
the other terminals run at 90% opacity and the bar pills use alpha, so over a bright wallpaper the *effective* contrast can dip
below 7:1. Set `stylix.opacity.terminal = 1.0` (and drop the `alpha()` calls in
`modules/waybar/default.nix`) for a strict guarantee.

## Switching dark ↔ light on callisto

The light theme is a NixOS specialisation (`hosts/callisto/theme.nix`), so both variants are
built together and switching is instant — no rebuild, and the daily `release` auto-upgrade keeps
working:

```bash
sudo /run/current-system/specialisation/light/bin/switch-to-configuration switch   # light
sudo /run/current-system/bin/switch-to-configuration switch                        # back to dark
```

dconf's `color-scheme` follows `stylix.polarity`, so GTK apps and websites flip too. The Macs
have no specialisation mechanism: they stay on SVAAA-Dark.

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

## Waybar icons

The bar uses Material Design glyphs from Hack Nerd Font (resolved from Nerd Fonts'
`glyphnames.json`, cmap-verified): wi-fi/ethernet/offline, volume/muted, brightness, battery,
charging, and play/pause for the MPRIS module. The glyph characters live in the `format`
strings in `modules/waybar/default.nix`. The muted volume icon uses `base04`: the dimmer
`base03` cannot reach 7:1 on the pills.
