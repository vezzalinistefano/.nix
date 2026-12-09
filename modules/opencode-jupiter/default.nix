# `opencode-jupiter`: opencode's terminal UI on this machine, connected to the
# always-on opencode server on jupiter (modules/opencode-server): same sessions
# as its web UI, agents and tools run on jupiter.
#
# The server password is read from sops at each launch (secrets/jupiter.yaml,
# readable with this machine's age key) and handed to opencode only, never
# exported in the shell. Extra arguments go to opencode, e.g. `opencode-jupiter -c`.
# See docs/wiki/jupiter-opencode.md.
{ pkgs, ... }:
{
  home.packages = [
    (pkgs.writeShellScriptBin "opencode-jupiter" ''
      set -euo pipefail
      secrets="''${NIX_CONFIG_DIR:-$HOME/.nix}/secrets/jupiter.yaml"
      OPENCODE_PASSWORD="$(${pkgs.sops}/bin/sops -d --extract '["opencode-server-password"]' "$secrets")"
      export OPENCODE_PASSWORD
      exec opencode --server https://code.jupiter.vezzalini.org "$@"
    '')
  ];
}
