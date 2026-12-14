# YubiKey, system half for the Macs. macOS has its own smart-card stack, so gpg and
# ykman need nothing here; only Yubico Authenticator, which nixpkgs builds for Linux
# only, comes as a cask. The user half is ./default.nix. See docs/wiki/yubikey.md
_: {
  homebrew.casks = [ "yubico-authenticator" ];
}
