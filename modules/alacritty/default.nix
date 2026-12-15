{
  config,
  lib,
  pkgs,
  ...
}:

let
  c = config.lib.stylix.colors.withHashtag;
  # Modus Vivendi's text is #ffffff on #000000 (21:1), which glows and tires the eyes
  # on a dark screen. #d4d4d4 is still 14.2:1 on base00 and 8.9:1 on the selection
  # (base02), well above AAA (7:1). Bright white stays #ffffff for bold/emphasis.
  # Dark only: Modus Operandi (callisto's light specialisation) keeps its black text.
  softWhite = "#d4d4d4";
  dark = config.stylix.polarity == "dark";
in
{
  # The font family comes from stylix (Aporetic Sans Mono); Alacritty only sets a larger size.
  programs.alacritty = {
    enable = true;
    settings = {
      window = {
        padding = {
          x = 20;
          y = 20;
        };
        # Solid background: the AAA (7:1) palette guarantee only holds without translucency.
        opacity = lib.mkForce 1.0;
        # Left Option acts as Alt (tmux M-h/j/k/l); right Option still types è/à
        option_as_alt = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "OnlyLeft";
      };

      font.size = lib.mkForce 15;

      # Keep every colour a program can use as text at 7:1 or better on base00.
      colors = {
        primary.foreground = lib.mkIf dark (lib.mkForce softWhite);
        normal.white = lib.mkIf dark (lib.mkForce softWhite);
        selection.text = lib.mkIf dark (lib.mkForce softWhite);
        # stylix maps bright black to base03 (~1.8:1), which chat TUIs use for secondary text;
        # base04 passes the AAA check.
        bright.black = lib.mkForce c.base04;
        # Alacritty darkens SGR "dim" text to 2/3 by default, which drops the accents below
        # 7:1. Pin the dim set to the AAA colours instead.
        primary.dim_foreground = c.base04;
        dim = {
          black = c.base04;
          red = c.base08;
          green = c.base0B;
          yellow = c.base0A;
          blue = c.base0D;
          magenta = c.base0E;
          cyan = c.base0C;
          white = c.base04;
        };
      };
    };
  };
}
