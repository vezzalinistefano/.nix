# Tailscale client on the Macs: reaches jupiter's LAN address (and so every
# *.jupiter.vezzalini.org name and `ssh sv@jupiter.vezzalini.org`) from any network,
# through the route jupiter advertises. docs/wiki/jupiter-remote-access.md
# One-time: `sudo tailscale login`.
#
# Only that one address (and the tailnet's own 100.x ones) goes through Tailscale:
# no exit node and no MagicDNS, so the rest of the traffic and all DNS stay on the
# normal network.
{ config, pkgs, ... }:
let
  tailscale = config.services.tailscale.package;

  # nix-darwin's module has no extraSetFlags (NixOS does), so a launchd daemon
  # applies them at boot and after every switch. `tailscale set` works logged out
  # too; it only needs tailscaled to answer, hence the retries.
  setFlags = pkgs.writeShellScript "tailscaled-set" ''
    for _ in $(${pkgs.coreutils}/bin/seq 30); do
      if ${tailscale}/bin/tailscale set --accept-routes --accept-dns=false; then
        exit 0
      fi
      /bin/sleep 2
    done
    echo "tailscaled-set: tailscaled did not answer" >&2
    exit 1
  '';
in
{
  # tailscaled as a launchd daemon plus the `tailscale` CLI (no menu bar app)
  services.tailscale.enable = true;

  launchd.daemons.tailscaled-set = {
    command = "${setFlags}";
    serviceConfig = {
      Label = "org.nixos.tailscaled-set";
      RunAtLoad = true;
      StandardErrorPath = "/var/log/tailscaled-set.log";
    };
  };
}
