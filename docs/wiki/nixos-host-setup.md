# Installing and updating a NixOS host remotely (callisto)

callisto is a ThinkPad T480 (`x86_64-linux`) running NixOS with Hyprland. It is installed and updated from one of the Macs over SSH: the Mac evaluates the flake and pushes, callisto builds its own system.

> Verify the commands against the current upstream docs if something fails, since nixos-anywhere and nixos-rebuild change.

## 0. Where things live

| What | Where |
| --- | --- |
| System configuration | `hosts/callisto/default.nix` |
| Disk layout (LUKS + ext4) | `hosts/callisto/disko.nix` |
| Hardware scan | `hosts/callisto/hardware-configuration.nix` (generated at install) |
| User configuration shared with the Macs | `home/common/` |
| Linux desktop user configuration | `home/linux/`, `modules/hyprland`, `modules/waybar`, `modules/fuzzel`, `modules/mako`, `modules/hyprlock` |
| Light theme specialisation | `hosts/callisto/theme.nix` (see [theming.md](theming.md)) |
| Wallpaper rotation | `modules/awww` (see [theming.md](theming.md#wallpapers)) |

`flake.nix` builds it through `mkNixosHost` (user `sv`). The work tooling in `home/work` and the macOS parts in `home/darwin` are not imported.

## 1. Install (once, wipes the disk)

The install uses [nixos-anywhere](https://github.com/nix-community/nixos-anywhere) with [disko](https://github.com/nix-community/disko).

On callisto:

1. Boot the NixOS minimal installer ISO from a USB stick (F12 for the boot menu; Secure Boot off in the BIOS).
2. Get on the network. Ethernet works by itself; for Wi-Fi run `nmtui`.
3. Set a password for the installer's `nixos` user and note the IP and the disk name:
   ```bash
   passwd
   ip -4 addr
   lsblk
   ```
4. If the system disk is not `/dev/nvme0n1`, change `device` in `hosts/callisto/disko.nix` on the Mac. **Everything on that disk is erased.**

On the Mac, from the repo:

```bash
cd ~/.nix
# Disk passphrase, asked again at every boot. No trailing newline.
echo -n 'your disk passphrase' > /tmp/luks.key

SSHPASS='<installer password>' nix run github:nix-community/nixos-anywhere -- \
  --flake .#callisto \
  --build-on remote \
  --generate-hardware-config nixos-generate-config ./hosts/callisto/hardware-configuration.nix \
  --disk-encryption-keys /tmp/luks.key /tmp/luks.key \
  --env-password \
  --target-host nixos@<IP>

rm /tmp/luks.key
```

`--build-on remote` is needed because the Mac cannot build Linux packages. The machine reboots into the installed system when it finishes.

### Without a USB stick

nixos-anywhere can also take over a machine that already runs Linux (this is how callisto was first installed, from Arch): it loads the NixOS installer into RAM over SSH and carries on from there. The machine needs SSH access with your key, more than 1 GB of RAM, and root rights without a password prompt. For the last one, on the machine:

```bash
echo "$USER ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/99-nixos-install
```

Then run the same command from the Mac without `SSHPASS` and `--env-password`, with `--target-host <user>@<IP>`. If the network is Wi-Fi only, use the USB installer instead: the takeover does not carry the Wi-Fi connection over.

Afterwards:

1. Type the disk passphrase at boot. Hyprland starts as `sv` without a second login.
2. The password of `sv` (for `sudo` and the lock screen) is the one stored, encrypted, in `secrets/callisto.yaml`. Set it on the Mac **before** installing with `scripts/set-user-password.sh callisto sv` and commit the file. It is only applied when the account is created; later, change it on callisto with `passwd`.

   A reinstall gives callisto a new SSH host key, which is also the key it decrypts secrets with. Before reinstalling, pass the old host key to nixos-anywhere with `--extra-files`, or after it update the `age_callisto` line in `.sops.yaml` (`ssh-keyscan callisto.local | ssh-to-age`), run `sops updatekeys secrets/callisto.yaml` and deploy again.
3. On the Mac, commit the generated `hosts/callisto/hardware-configuration.nix`.
4. The SSH host key changed with the install. If SSH complains: `ssh-keygen -R <IP>`.

## 2. Update (day to day)

### From `main` (the normal way)

Nothing upgrades callisto by itself. Its `nixos-upgrade` service (`system.autoUpgrade` in `hosts/callisto/default.nix`, with the timer switched off) builds the `main` branch of this repository from GitHub and switches to it. So: edit, commit, push to `main`, then `nsync`. A notification every Monday reminds you to update (`modules/update-reminder`).

```bash
sudo systemctl start nixos-upgrade     # on callisto: the same as `nsync callisto`
journalctl -u nixos-upgrade -e         # what the last run did
```

- Package versions come from the committed `flake.lock`: nothing is updated unless you pushed it.
- If the build fails, callisto stays on its current system.
- A new kernel is used from the next reboot; it never reboots by itself.

### By hand, on callisto

With the repository cloned to `~/.nix` on callisto (and its SSH key added to GitHub to push):

```bash
nrs        # sudo nixos-rebuild switch --flake ~/.nix
nrt        # the same, but a reboot goes back to the previous system
nrb        # build only, to check a change
```

### By hand, from the Mac

To apply a change right away or before pushing it, after editing the flake:

```bash
nrs callisto          # build on callisto and switch
nrt callisto          # build and activate, but a reboot goes back to the previous system
```

Both are defined in `modules/zsh` and run:

```bash
nixos-rebuild switch --no-reexec \
  --flake /private/etc/nix-darwin#callisto \
  --target-host sv@callisto.local --build-host sv@callisto.local \
  --sudo --ask-sudo-password
```

- They ask for the sudo password of `sv` on callisto.
- `callisto.local` is announced by avahi. If it does not resolve, pass the destination: `nrs callisto sv@<IP>`.
- New files must be `git add`ed first, as for the Macs.
- Only machines whose public key is listed in `users.users.sv.openssh.authorizedKeys.keys` (`hosts/callisto/default.nix`) can log in. Add another machine's `~/.ssh/id_ed25519.pub` there to deploy from it.

Rollback: pick an older generation in the boot menu, or on callisto `sudo nixos-rebuild switch --rollback`.

## 3. Desktop keys

Super is the modifier (`modules/hyprland/hyprland.lua`).

| Keys | Action |
| --- | --- |
| Super+Return | Alacritty on herdr (Super+Shift+Return: plain Alacritty) |
| Super+Space | launcher (fuzzel: apps, no extensions) |
| Super+Shift+V | clipboard history (cliphist, picked in fuzzel) |
| Super+B | LibreWolf |
| Super+Q | close window |
| Super+h/j/k/l | focus (with Shift: move, with Ctrl: resize) |
| Super+1..0 | workspace (with Shift: send window there) |
| Super+F / Super+M | fullscreen / maximise |
| Super+V / Super+T | toggle floating / change the split direction |
| Super+S | scratchpad (with Shift: send window there) |
| Super+Escape | lock |
| Super+Ctrl+Shift+E | log out (closes everything without asking) |
| Print / Shift+Print | screenshot of a region to the clipboard / of the screen to `~/Pictures` |
| Super+drag / Super+right-drag | move / resize a window with the mouse |
| three-finger swipe | previous / next workspace |
| volume, brightness, play keys | as printed on the keyboard; the bar shows `vol` and `bri` |
| Super+Shift+Space | switch keyboard layout (Italian, US International); the bar shows the active one |

## 4. Backup (restic to Backblaze B2)

`services.restic.backups.b2` in `hosts/callisto/default.nix` copies the home directory to
the private B2 bucket `callisto` nightly, encrypted client-side. It only runs once the
credentials are set:

1. Create the bucket and an application key restricted to it in the B2 console, region
   `eu-central-003`.
2. On the Mac, with the personal sops key available (the first argument is the file under
   `secrets/`, here `restic`):

   ```bash
   # the repo passphrase: generate one and also keep it in the password manager,
   # it is not recoverable
   scripts/set-secret.sh restic restic-password
   # the app key, as two lines: AWS_ACCESS_KEY_ID=… and AWS_SECRET_ACCESS_KEY=…
   scripts/set-secret.sh restic restic-env
   ```
3. Commit, `nrs callisto`, then on callisto
   `sudo systemctl start restic-backups-b2` and check `sudo restic snapshots`.

Without step 2 the timer fails harmlessly. `initialize = true` creates the repository on
the first successful run; if it already ran with the placeholder passphrase, change it with
`restic key add` / `restic key remove` rather than editing the config.

Restore onto a fresh install after mounting the LUKS root:

```bash
sudo restic restore latest --target /       # asks for the repo passphrase
sudo restic snapshots                       # or: -t <snapshot> to pick an older one
```

Keys stay outside the machine on purpose: the app key and the passphrase belong in the
password manager, and `~/.gnupg` plus `~/.config/sops/age/keys.txt` are exported there too.

### API keys for opencode

`modules/opencode` decrypts its keys through sops and exports them only into the `opencode`
process, so no key sits in the environment of a normal shell. `hosts/callisto/default.nix`
declares three, owned by `sv`:

| Secret | Provider |
| --- | --- |
| `deepseek-api-key` | DeepSeek |
| `venice-api-key` | Venice AI |
| `openrouter-api-key` | OpenRouter |

Set one from the Mac with `scripts/set-secret.sh callisto openrouter-api-key`, then commit and
`nrs callisto`. A key that was never set is simply absent and opencode starts without that
provider; pick the model inside it with `/models`. callisto also has jupiter's gateway as a
provider (`jupiter/<provider>/<model>`, key `agentgateway-client-key`), which logs each request
with its cost ([jupiter-opencode.md](jupiter-opencode.md#3-models-and-the-gateway)).

## 5. Manual steps after the install

- **Wi-Fi**: `nmtui`.
- **Bluetooth**: `bluetoothctl`.
- **Firmware**: `fwupdmgr refresh && fwupdmgr update`.
- **SSH key for GitHub**, **age/sops keys**: as in [new-host-setup.md](new-host-setup.md), section 7.
- **GPG**: see [gpg-vademecum.md](gpg-vademecum.md).
- **Fingerprint**: enroll, see below.
- **LibreWolf**: Vimium is installed by policy; allow it in private windows from the add-ons page if you want it there.
- **herdr plugins**: installed by hand, see `modules/herdr/default.nix`.

### Fingerprint

The reader is a Synaptics 06cb:009a. Upstream libfprint lists that ID as unsupported, so `modules/fingerprint` drives it with the `fingerprint-sensor` flake (the `fingerprint-sensor` input in `flake.nix`) instead. `services.fingerprint-auth` turns it on for `sudo`, polkit prompts, TTY logins and hyprlock; every stack falls back to the password (one fingerprint try, 10 s, then the password prompt), so a dirty or dead finger cannot lock you out.

The enrolled fingerprints live in the chip and in `/var/lib/python-validity`, never in the repo.

The python-validity stack enrolls over D-Bus without asking for a password, so anyone with physical access can add a finger while it is running; the TOD backend inherits whatever fprintd does. That is why the wiki keeps the tighter backend as the end state rather than the starting one.

1. Rebuild, then check the reader is there: `fprintd-list $USER` should answer over D-Bus (an empty list, not "no devices").
2. First time only, upload the firmware Lenovo ships in its Windows driver:
   `sudo systemctl stop python3-validity && sudo validity-sensors-firmware && sudo systemctl start python3-validity`
3. `fprintd-enroll` and keep the finger moving until it reports success.
4. Optional, tighter: `python-validity` replaces fprintd's daemon, enrolls without any authentication and gets stuck after a suspend. Its calibration data can be handed to a TOD driver for the normal fprintd instead: copy `/var/lib/python-validity/calib-data.bin` to `hosts/callisto/fingerprint-calib.bin`, then in `hosts/callisto/default.nix` set `services.fingerprint-auth.backend = "libfprint-tod";` and `services.fingerprint-auth.calibDataFile = ./fingerprint-calib.bin;`, and rebuild. The calibration file is compiled in, so it has to be re-copied after each fresh enrollment.

To opt out again:
- whole feature: `services.fingerprint-auth.enable = false;` and rebuild;
- for the session only: `sudo systemctl stop python3-validity open-fprintd` (validity backend) or `sudo systemctl stop fprintd` (tod backend), which makes PAM go straight to the password;
- check what is enrolled: `fprintd-list $USER`, delete with `fprintd-delete $USER`.

Troubleshooting: `journalctl -u python3-validity` for the validity backend; "could not open device" usually means a stale session after suspend (the `open-fprintd-resume`/`-suspend` units handle that) or a fingerprint database left half-written, which a `sudo validity-sensors-firmware` followed by a fresh `fprintd-enroll` fixes.
