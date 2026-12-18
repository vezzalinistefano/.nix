# YubiKey

Two YubiKey 5C NFC (firmware 5.8.0), set up identically so either one works everywhere:

| Name | Serial | Where |
| --- | --- | --- |
| daily | 40728639 | on the keyring |
| spare | 40755091 | at home |

(If the stickers say otherwise, the stickers win: `ykman list --serials` with one key plugged in tells you which is which.)

Configured by `modules/yubikey` on the Macs and callisto, not on jupiter (headless, nobody plugs a key into it):

| File | Imported by | Does |
| --- | --- | --- |
| `default.nix` | `home/darwin`, `home/linux` | `ykman`, Yubico Authenticator (Linux), scdaemon through PC/SC, `yk-swap` alias |
| `nixos.nix` | `hosts/callisto` | `pcscd` and the udev rules: without them gpg cannot see the OpenPGP card |
| `darwin.nix` | `hosts/common` | Yubico Authenticator cask (nixpkgs builds it for Linux only) |

FIDO (passkeys, `ed25519-sk` SSH) needs none of it and works on any computer.

## 0. What lives where

| Thing | Lives in | Backed up in |
| --- | --- | --- |
| Passkeys (FIDO2) | inside each key | nowhere: each site has both keys registered instead |
| FIDO PIN, OpenPGP PIN and admin PIN | your head | Bitwarden secure note "YubiKey" |
| Bitwarden recovery code | paper | a second paper copy elsewhere. **Not** in Bitwarden: it is what gets you back in when you cannot open the vault |
| GPG primary key + revocation certificate | offline | two encrypted USB sticks, kept in different places |
| GPG subkeys (sign, encrypt, auth) | both keys | the same USB sticks |
| SSH `ed25519-sk` keys | inside each key (`resident`) | nowhere: `ssh-keygen -K` re-creates the files |

The same PINs on both keys, so it never matters which one is plugged in.

## 1. PINs (once per key)

The FIDO PIN is 4 to 63 characters of anything; 6 to 8 you can type from memory is right, because the key is the real protection and 8 wrong tries lock it. Firmware 5.8 refuses trivial ones (`123456`).

Run in a normal terminal, not through Claude Code's `!` (it cannot take typed input):

```bash
ykman --device 40728639 fido access change-pin
ykman --device 40755091 fido access change-pin
ykman fido info | grep PIN          # "PIN: 8 attempts remaining" = set
```

The key that blinks is the one being changed.

## 2. Passkeys and two-step login

On each site's security page: "Add security key" / "Add passkey" → when the browser asks where, choose **security key** → PIN → touch. Name it after the key (`YubiKey daily (40728639)`), then repeat with the other key.

Refuse the Bitwarden extension's "Save passkey in Bitwarden?" and the browser's own offer for these: a passkey that unlocks Bitwarden cannot live inside Bitwarden.

- **Bitwarden**: Settings → Security → Two-step login → Passkey (FIDO2 WebAuthn, free). Write the recovery code on paper. The `bw` CLI (`modules/bitwarden-cli`) cannot use a hardware key: `bw login --apikey` (Settings → Security → Keys), then `bw unlock` with the master password.
- **Then**: GitHub, Google, and the accounts behind Tailscale and Cloudflare.

Try a key without an account at <https://webauthn.io>.

## 3. GPG on the keys

The subkeys go on both keys; the primary key (it certifies, and is what makes the key yours) stays offline. Same fingerprint as before, so git signing, `.sops.yaml` and anyone who has your public key see no change. Basics of the key itself: [gpg-vademecum.md](gpg-vademecum.md).

Needs `modules/yubikey` deployed first. Check: `gpg --card-status` shows `Serial number ....`.

```bash
# 1. Backup, onto the encrypted USB stick: keytocard DELETES the local secret on save
KEY=<fingerprint>
gpg --armor --export-secret-keys $KEY > /media/usb/gpg-secret.asc
gpg --armor --export $KEY > /media/usb/gpg-public.asc
gpg --gen-revoke $KEY > /media/usb/gpg-revoke.asc

# 2. Card PINs (each key): kdf-setup first, then user PIN (default 123456) and admin PIN (default 12345678)
gpg --card-edit           # admin → kdf-setup → passwd → quit
#                            (or: ykman openpgp access change-pin / change-admin-pin)

# 3. Subkeys onto the first key
gpg --edit-key $KEY       # key 1 → keytocard → key 1 → key 2 → keytocard → … → save

# 4. Same subkeys onto the second key: restore the backup, plug the other key, repeat 3
gpg --delete-secret-keys $KEY && gpg --import /media/usb/gpg-secret.asc

# 5. A touch for every use (each key)
ykman openpgp keys set-touch sig on
ykman openpgp keys set-touch enc on
ykman openpgp keys set-touch aut on
```

If the key has no authentication subkey, add one first (`gpg --edit-key $KEY` → `addkey` → ECC (authenticate only)) if you want SSH through GPG; with the `ed25519-sk` keys of section 4 you do not need it.

On another machine: `gpg --import gpg-public.asc`, plug a key, `gpg --card-status`. After swapping to the other key: `yk-swap`.

What changes: signing a commit or decrypting a sops file asks for the card PIN (once per agent session) and a touch. `allow-preset-passphrase` in `modules/gpg-agent` no longer applies to these keys.

## 4. SSH

One `ed25519-sk` key per YubiKey, stored on the key (`resident`) and asking for the PIN (`verify-required`):

```bash
ssh-keygen -t ed25519-sk -O resident -O verify-required -C "sv@yk-40728639" -f ~/.ssh/id_ed25519_sk_40728639
ssh-keygen -t ed25519-sk -O resident -O verify-required -C "sv@yk-40755091" -f ~/.ssh/id_ed25519_sk_40755091
ssh-keygen -K             # on a new machine: writes the files back from the plugged key
```

Both `.pub` files go to GitHub and, for SSH into the hosts, to `authorizedKeys` in the repo (public, safe to commit). macOS's own `/usr/bin/ssh` has no FIDO support; the Nix one does.

## 4b. sudo with a touch on the Macs

`modules/yubikey/darwin.nix` puts `pam_u2f` first in `/etc/pam.d/sudo_local`: with a registered key plugged in, sudo prints "Please touch the device" and a touch is enough. With no key plugged in it goes straight on to Touch ID, then the password, so a lost key never locks sudo.

Register each key once per Mac (plug one, run, swap, run again):

```bash
yk-sudo-enroll            # asks for sudo (Touch ID) and a touch of the key
sudo -k; sudo true        # test in a new terminal
```

The registrations live in `/etc/u2f_mappings`, owned by root and not in the repo: a file in the home directory would let any program running as the user add a key of its own. The origin is fixed to `pam://<hostName>`, so the file is per Mac. To remove a key, edit that file with sudo.

## 5. Later, optional

- **sudo with a touch on callisto**: `security.pam.u2f`; register both keys (`pamu2fcfg`) or a lost key locks you out of sudo.
- **Unlock callisto's disk with a key**: `systemd-cryptenroll --fido2-device=auto /dev/<luks partition>`, passphrase kept as fallback. Not jupiter: it must boot unattended.
- **TOTP codes on the key**: Yubico Authenticator.

## 6. Troubleshooting

| Symptom | Fix |
| --- | --- |
| `PC/SC not available` / `Unable to list devices` from ykman | callisto without `modules/yubikey` deployed (no pcscd). Harmless for FIDO commands |
| `gpg: selecting card failed: No such device` | `systemctl status pcscd`; replug; `gpgconf --kill scdaemon` |
| gpg asks to insert card with serial … | the other key is plugged: `yk-swap` |
| `Warning: Password input may be echoed`, `Aborted!` | ran through `!` in Claude Code; use a real terminal |
| FIDO PIN blocked (8 wrong tries) | `ykman fido reset` wipes the passkeys on that key; re-register it everywhere using the other key |
| OpenPGP PIN blocked (3 tries) | unblock with the admin PIN: `gpg --card-edit` → admin → passwd → 2 |
