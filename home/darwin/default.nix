# macOS-only user configuration (on top of ../common).
{ pkgs, ... }:
{
  imports = [
    ../../modules/brave
    ../../modules/dbeaver
    ../../modules/dictate
    ../../modules/antigravity-cli
    ../../modules/linearmouse
    ../../modules/pam-reattach
    ../../modules/update-reminder
    ../../modules/pinentry-mac
    ../../modules/raycast
    ../../modules/signal
    ../../modules/sioyek
    ../../modules/spotify
    ../../modules/telegram-desktop
    ../../modules/terminal-notifier
    ../../modules/thunderbird
    ../../modules/utm
    ../../modules/vscode
    ../../modules/yubikey
  ];

  # Deploys the NixOS hosts from the Mac (`nrs <host>` in modules/zsh)
  home.packages = [ pkgs.nixos-rebuild ];

  home.stateVersion = "26.05";
}
