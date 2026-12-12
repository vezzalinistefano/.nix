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
    # Aporetic: Protesilaos Stavrou's Iosevka build, drawn to go with the Modus themes;
    # free (OFL). One family for every slot. It has no Nerd Font glyphs, and nothing
    # here needs them: the bar, tmux, the prompt and Neovim use plain text.
    monospace = {
      package = pkgs.aporetic;
      name = "Aporetic Sans Mono";
    };
    sansSerif = {
      package = pkgs.aporetic;
      name = "Aporetic Sans";
    };
    serif = {
      package = pkgs.aporetic;
      name = "Aporetic Serif";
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

  stylix.opacity.terminal = 0.90;

  stylix.targets.nixvim.enable = false;
  stylix.targets.obsidian.enable = false;
  # GTK and Qt apps (volume control, file dialogs, passphrase and admin prompts) follow the
  # theme on Linux. GTK has no effect on macOS, and stylix's gtk4 theme clashes there with
  # home-manager's gtk.gtk4.theme.
  stylix.targets.gtk.enable = pkgs.stdenv.hostPlatform.isLinux;
  stylix.targets.qt.enable = pkgs.stdenv.hostPlatform.isLinux;
  # Not using a KDE or GNOME desktop
  stylix.targets.kde.enable = false;
  stylix.targets.gnome.enable = false;
  # rofi is not used (fuzzel is the launcher); its stylix module also sets a renamed option
  stylix.targets.rofi.enable = false;
  # The Raycast-style launcher is gone; fuzzel covers the same key
  stylix.targets.vicinae.enable = false;
}
