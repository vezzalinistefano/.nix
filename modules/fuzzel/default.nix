{
  pkgs,
  lib,
  ...
}:
let
  # Super+Shift+V: pick a cliphist entry and put it back on the clipboard.
  # Esc, or an empty history, leaves the clipboard untouched.
  clipboardHistory = pkgs.writeShellApplication {
    name = "clipboard-history";
    runtimeInputs = [
      pkgs.cliphist
      pkgs.fuzzel
      pkgs.wl-clipboard
    ];
    text = ''
      selection=$(cliphist list | fuzzel --dmenu --prompt "clipboard> ") || exit 0
      [ -n "$selection" ] || exit 0
      printf '%s\n' "$selection" | cliphist decode | wl-copy
    '';
  };
in
{
  # Plain dmenu-style launcher: Wayland native, no extensions, no window switching
  # or emoji picker. Stylix supplies the Modus colours and the popup font, so only
  # the shape is set here. Keys are in modules/hyprland.
  programs.fuzzel = {
    enable = true;
    settings = {
      main = {
        terminal = "${lib.getExe pkgs.alacritty} -e";
        width = 40;
        lines = 10;
      };
      border = {
        width = 1;
        radius = 0;
      };
    };
  };

  # Clipboard history behind the launcher: cliphist records it, fuzzel picks it.
  services.cliphist.enable = true;
  home.packages = [ clipboardHistory ];
}
