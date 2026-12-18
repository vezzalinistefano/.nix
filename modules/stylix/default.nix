{
  pkgs,
  inputs,
  lib,
  ...
}:

{
  imports = [ inputs.stylix.homeModules.stylix ];
  stylix.enable = true;
  # Stylix master still declares release 26.11 while nixpkgs and home-manager unstable
  # are 27.05, so its release check warns on every build. Remove this once
  # stylix/release.nix in the locked input says 27.05.
  stylix.enableReleaseChecks = false;

  # Modus Vivendi (dark) / Modus Operandi (light), Protesilaos Stavrou's WCAG AAA
  # themes mapped to base16; text against the main background is 7:1 as solid
  # colours, checked by scripts/check-aaa-contrast.py. Terminal opacity 0.90 can
  # still lower the effective contrast over bright wallpapers.
  # mkDefault so a host (callisto light specialisation) can override with mkForce.
  stylix.polarity = lib.mkDefault "dark";
  stylix.base16Scheme = lib.mkDefault "${inputs.self}/modules/stylix/schemes/modus-vivendi.yaml";

  stylix.fonts = {
    # JetBrains Mono, Inter and IBM Plex Serif, all free (OFL). Wider and rounder than
    # the Iosevka-based Aporetic used before. None has Nerd Font glyphs: the bar, tmux,
    # the prompt and Neovim use plain text. The one exception is herdr's status area,
    # which uses a few glyphs from the symbols-only font installed below (terminals
    # fall back to it, so no terminal setting is needed).
    monospace = {
      package = pkgs.jetbrains-mono;
      name = "JetBrains Mono";
    };
    sansSerif = {
      package = pkgs.inter;
      name = "Inter";
    };
    serif = {
      package = pkgs.ibm-plex;
      name = "IBM Plex Serif";
    };

    emoji =
      if pkgs.stdenv.hostPlatform.isDarwin then
        { name = "Apple Color Emoji"; }
      else
        {
          package = pkgs.noto-fonts-color-emoji;
          name = "Noto Color Emoji";
        };
    sizes = {
      terminal = 12;
      # 14" 1080p laptop screen at scale 1 needs a larger UI font than the Mac
      applications = if pkgs.stdenv.hostPlatform.isDarwin then 9 else 11;
    };
  };

  # Glyph fallback only (no letters): herdr's tab_bar_right icons
  home.packages = [ pkgs.nerd-fonts.symbols-only ];

  stylix.opacity.terminal = 0.90;

  stylix.targets.nixvim.enable = true;
  stylix.targets.obsidian.enable = false;
  # GTK and Qt apps (volume control, file dialogs, passphrase and admin prompts) follow the
  # theme on Linux. GTK has no effect on macOS, and stylix's gtk4 theme clashes there with
  # home-manager's gtk.gtk4.theme.
  stylix.targets.gtk.enable = pkgs.stdenv.hostPlatform.isLinux;
  stylix.targets.qt.enable = pkgs.stdenv.hostPlatform.isLinux;
  # Not using a KDE or GNOME desktop
  stylix.targets.kde.enable = false;
  stylix.targets.gnome.enable = false;

  # River is not used; stylix's target still sets the old `wayland.windowManager.river`
  # option name, which home-manager has renamed, and that prints an evaluation warning
  stylix.targets.river.enable = false;

  # rofi is not used (fuzzel is the launcher); its stylix module also sets a renamed option
  stylix.targets.rofi.enable = false;
  # The Raycast-style launcher is gone; fuzzel covers the same key
  stylix.targets.vicinae.enable = true;
}
