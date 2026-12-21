# macOS-only user configuration (on top of ../common).
{ pkgs, ... }:
{
  imports = [
    ../../modules/brave
    ../../modules/dbeaver
    ../../modules/dictate
    ../../modules/launcher
    ../../modules/antigravity-cli
    ../../modules/linearmouse
    ../../modules/pam-reattach
    ../../modules/update-reminder
    ../../modules/pinentry-mac
    ../../modules/rectangle
    ../../modules/signal
    ../../modules/sioyek
    ../../modules/spotify
    ../../modules/spotifast/theme.nix
    ../../modules/telegram-desktop
    ../../modules/terminal-notifier
    ../../modules/thunderbird
    ../../modules/utm
    ../../modules/vscode
    ../../modules/yubikey
  ];

  # Deploys the NixOS hosts from the Mac (`nrs <host>` in modules/zsh)
  home.packages = [
    pkgs.nixos-rebuild
    # opencode from nixpkgs (it was a Homebrew formula while 2.2.5 was broken; 2.5.0 builds and is cached)
    pkgs.opencode
  ];

  home.stateVersion = "26.05";
}
