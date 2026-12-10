{
  config,
  lib,
  pkgs,
  ...
}:

let
  c = config.lib.stylix.colors.withHashtag;
in
{
  # Atkinson Hyperlegible Mono (Braille Institute, designed for low vision), Nerd Font build
  # so the prompt and TUI glyphs still resolve. Alacritty only; the rest of the desktop keeps
  # stylix's monospace font.
  home.packages = [ pkgs.nerd-fonts.atkynson-mono ];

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

      font = {
        normal = {
          family = lib.mkForce "AtkynsonMono Nerd Font";
          style = lib.mkForce "Regular";
        };
        bold.family = "AtkynsonMono Nerd Font";
        italic.family = "AtkynsonMono Nerd Font";
        bold_italic.family = "AtkynsonMono Nerd Font";
        size = lib.mkForce 15;
      };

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
