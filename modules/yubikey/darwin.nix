# YubiKey, system half for the Macs. macOS has its own smart-card stack, so gpg and
# ykman need nothing here; Yubico Authenticator, which nixpkgs builds for Linux only,
# comes as a cask. The user half is ./default.nix. See docs/wiki/yubikey.md
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Fixed, so the registration survives macOS renaming the machine (SWS000135.local, ...)
  origin = "pam://${config.networking.hostName}";
in
{
  homebrew.casks = [ "yubico-authenticator" ];

  # sudo with a touch of the key. Tried first: with no key plugged in, or none registered,
  # it fails at once and sudo goes on to Touch ID and then the password
  # (security.pam.services.sudo_local in hosts/common). The registrations are in a root-owned
  # file, not in the home directory, so a program running as the user cannot add a key.
  security.pam.services.sudo_local.text = lib.mkBefore ''
    auth       sufficient     ${pkgs.pam_u2f}/lib/security/pam_u2f.so authfile=/etc/u2f_mappings origin=${origin} appid=${origin} cue
  '';

  # `pamu2fcfg`, and `yk-sudo-enroll` to register the key that is plugged in (once per key)
  environment.systemPackages = [
    pkgs.pam_u2f
    (pkgs.writeShellScriptBin "yk-sudo-enroll" ''
      set -euo pipefail
      file=/etc/u2f_mappings
      if sudo test -s "$file" && sudo grep -q "^$USER:" "$file"; then
        echo "Touch the key to add it to the ones already registered..."
        new=$(${pkgs.pam_u2f}/bin/pamu2fcfg -n -o ${origin} -i ${origin})
        sudo ${pkgs.gnused}/bin/sed -i "s|^$USER:.*|&$new|" "$file"
      else
        echo "Touch the key to register it..."
        new=$(${pkgs.pam_u2f}/bin/pamu2fcfg -u "$USER" -o ${origin} -i ${origin})
        echo "$new" | sudo tee -a "$file" >/dev/null
      fi
      sudo chown root:wheel "$file"
      sudo chmod 644 "$file"
      echo "Done. Try it in a new terminal: sudo -k; sudo true"
    '')
  ];
}
