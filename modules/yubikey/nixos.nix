{ pkgs, ... }:
# YubiKey, system half for NixOS (callisto). FIDO (passkeys, ed25519-sk SSH) already
# works through systemd's uaccess rule; this adds the smart-card side for OpenPGP.
# The user half is ./default.nix. See docs/wiki/yubikey.md
{
  # PC/SC daemon: how gpg's scdaemon and ykman talk to the OpenPGP/PIV applets
  services.pcscd.enable = true;

  # udev rules that let the logged-in user open the key for ykman (OTP slot, config)
  services.udev.packages = [ pkgs.yubikey-personalization ];
}
