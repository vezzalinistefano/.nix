# Rectangle, system half for the Macs: the app as a Homebrew cask. The nixpkgs build is
# ad-hoc signed, and macOS neither asks for nor keeps the Accessibility permission for it,
# so its keys do nothing. The cask is the developer-signed app. The user half is ./default.nix.
_: {
  homebrew.casks = [ "rectangle" ];
}
