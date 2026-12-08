# Headless Linux user configuration (on top of ../common): the shared tooling,
# an always-on herdr server with a coding agent, and the migration anchor. The
# desktop pieces (Hyprland and its apps) live in ../linux and are not imported
# on servers.
{ lib, pkgs, ... }:
{
  imports = [
    # Agents run here, attached from the laptop/Macs (docs/wiki/jupiter-herdr.md)
    ../../modules/claude-code
    ../../modules/direnv
    ../../modules/herdr-server
    # opencode (API keys from sops: secrets/jupiter.yaml) as an always-on server
    # with a web UI (docs/wiki/jupiter-opencode.md)
    ../../modules/opencode-server
    # Bug bounty recon: subfinder, httpx (ProjectDiscovery), nuclei
    ../../modules/recon-tools
    # Same agent settings as callisto (cache times, preset passphrases for sops)
    ../../modules/gpg-agent
  ];

  # No screen: ask for GPG passphrases inside the terminal (works over SSH and in
  # herdr panes; the zsh integration keeps GPG_TTY pointing at the current tty)
  services.gpg-agent.pinentry.package = lib.mkForce pkgs.pinentry-curses;

  # Servers hold no personal GPG key: agents run here, and anything running
  # could otherwise sign commits as me. Commits made here are drafts, signed on
  # callisto when they are kept (squash, rebase, merge).
  programs.git.settings = {
    commit.gpgsign = lib.mkForce false;
    tag.gpgsign = lib.mkForce false;
  };

  home.stateVersion = "26.05";

  # No graphical session, so no D-Bus session bus: the dconf activation step
  # (`dconf load` talking to that bus) fails, and home-manager reports the whole
  # activation as failed. The settings only exist because ../common pulls in
  # stylix for fonts and colours, which a server does not paint anywhere.
  dconf.enable = false;
}
