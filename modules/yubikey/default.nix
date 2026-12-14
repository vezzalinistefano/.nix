{ lib, pkgs, ... }:
# YubiKey 5C NFC (two of them, same PINs and same GPG subkeys): user half, imported
# by home/darwin and home/linux. The system half is nixos.nix (callisto) and
# darwin.nix (the Macs). See docs/wiki/yubikey.md
{
  home.packages = [
    # `ykman`: PINs, FIDO/OpenPGP info, touch policies
    pkgs.yubikey-manager
  ]
  # Yubico Authenticator (TOTP codes kept on the key). nixpkgs builds it for Linux only;
  # the Macs get the Homebrew cask from darwin.nix.
  ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.yubioath-flutter ];

  # Let scdaemon reach the card through PC/SC (pcscd on Linux, CryptoTokenKit on macOS)
  # instead of its own USB driver, which fights pcscd for the device and loses.
  programs.gpg.scdaemonSettings.disable-ccid = true;

  # Both keys carry the same subkeys, but gpg remembers the serial of the last card it
  # saw and asks for that one. After swapping keys, `yk-swap` makes it use the one plugged in.
  programs.zsh.shellAliases.yk-swap = ''gpg-connect-agent "scd serialno" "learn --force" /bye'';
}
