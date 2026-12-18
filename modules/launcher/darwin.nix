# The launcher of the Macs: Sol (https://github.com/ospfranco/sol), in place of Raycast.
# System half: the app as a Homebrew cask (not in nixpkgs). The user half is ./default.nix,
# which frees Cmd+Space. See docs/wiki/mac-launcher.md
_: {
  homebrew.casks = [ "sol" ];
}
