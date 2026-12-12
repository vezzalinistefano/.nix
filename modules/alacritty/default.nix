{
  config,
  lib,
  ...
}:

let
  c = config.lib.stylix.colors.withHashtag;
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
      };

      font.size = lib.mkForce 15;

      # Keep every colour a program can use as text at 7:1 or better on base00.
      colors = {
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
