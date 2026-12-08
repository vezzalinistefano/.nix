# Headless Linux user configuration (on top of ../common): the shared tooling,
# an always-on herdr server with a coding agent, and the migration anchor. The
# desktop pieces (Hyprland and its apps) live in ../linux and are not imported
# on servers.
{ ... }:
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
  ];

  home.stateVersion = "26.05";

  # No graphical session, so no D-Bus session bus: the dconf activation step
  # (`dconf load` talking to that bus) fails, and home-manager reports the whole
  # activation as failed. The settings only exist because ../common pulls in
  # stylix for fonts and colours, which a server does not paint anywhere.
  dconf.enable = false;
}
