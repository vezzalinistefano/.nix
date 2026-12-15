# Installing and updating jupiter (headless NixOS server)

jupiter is a **physical x86_64 server** (Giga-byte board, AMD Ryzen 5 2600,
15 GiB RAM) used as the home server. It is headless: no desktop, key-only SSH and
`jupiter.local` through avahi. It used to run **Proxmox 9** on the NVMe
(hostname `solaris`, static `192.168.1.35`); the install (done 2026-11) replaced it.
Periodic upkeep: [jupiter-maintenance.md](jupiter-maintenance.md).

It is **not** the `vezzalini.org` machine: that name resolves locally to
`192.168.8.154`, a separate host that stays as it is.

Installed with [nixos-anywhere](https://github.com/nix-community/nixos-anywhere),
then it is updated from `main` on GitHub with `nsync`: the deploying machine evaluates
the flake, jupiter builds and switches its own system.

> Verify the commands against the current upstream docs if something fails, since
> nixos-anywhere changes.

## 0. Where things live

| What | Where |
| --- | --- |
| System configuration | `hosts/jupiter/default.nix` |
| Disk layout (GPT + ESP + ext4, no LUKS) | `hosts/jupiter/disko.nix` |
| Hardware scan | `hosts/jupiter/hardware-configuration.nix` (placeholder, regenerated at install) |
| User configuration shared with the other hosts | `home/common/` |
| Headless user layer (no Hyprland) | `home/server/` |
| Flake entry | `mkNixosHost { hostname = "jupiter"; desktop = false; }` |

`desktop = false` keeps the desktop layer (`home/linux`, Hyprland, waybar,
mako…) off the server; `home/common` still gives it the shared shell, tmux,
nixvim and dev tooling.

## 1. What the machine is today

Read from the machine itself before the install (2026-11-17):

| | |
| --- | --- |
| Board / CPU | Giga-byte, AMD Ryzen 5 2600 (6 cores), 15 GiB RAM, KVM-capable |
| NIC | `e0:d5:5e:ae:b3:a1` (Intel I211 on the board, driver `igb`, PCI `04:00.0`) |
| OS | **Proxmox VE 9.1.4**, hostname `solaris` |
| Network | static `192.168.1.35/24` (gateway `.1.1` does not exist: **no internet**; reachable from the LAN only over IPv6 link-local) |
| Boot | **UEFI** (Secure Boot **disabled**) |
| NVMe `nvme0n1` 1TB | Proxmox: ESP, LVM (`pve-root` 96G, `pve-data` 816G) → **wiped** |
| SATA `sda` 500G | Samsung 860 EVO, **Windows** (user `Vezza`, ~244G used) → untouched by the install; since 2026-12 meant to be wiped for the NAS ([jupiter-nas.md](jupiter-nas.md)) |
| VMs | 100 `docker-services` (= `arrakis.lan`, `192.168.8.145`) → **wiped** |

`disko.nix` only targets `nvme0n1`; the Windows disk keeps its own EFI partition
and firmware entry.

Because the host has no internet, the kexec tarball cannot be downloaded by the
host itself: download it on the deploying machine and pass it with `--kexec`.

## 2. Install (once, wipes the Proxmox NVMe)

### 2.1 Prerequisites

1. **Reachability.** The host has no usable IPv4 (only the dead `192.168.1.35`).
   Give it a lease on the LAN first, which is also the address the NixOS installer
   will ask for again after kexec (same MAC, same DHCP server):

   ```bash
   # on the Proxmox host, as root
   dhclient -1 -v vmbr0        # e.g. bound to 192.168.8.181
   ```

   Or use a DHCP reservation in the router for `e0:d5:5e:ae:b3:a1`, which also
   makes the final address of jupiter predictable.

2. **SSH.** `root` with a password works today; nixos-anywhere installs its own
   temporary key. Secure Boot is already off, nothing to change in the BIOS.

3. **Disk check.** `lsblk`: the layout assumes `/dev/nvme0n1` (Proxmox) and never
   touches `/dev/sda` (Windows). **Everything on the NVMe is erased**, including
   the `docker-services`/`arrakis` VM.

### 2.2 Run nixos-anywhere

```bash
cd ~/.nix
# GitHub is only reachable from the deploying machine: hand the tarball over
curl -fL -o /tmp/opencode/nixos-kexec.tar.gz \
  https://github.com/nix-community/nixos-images/releases/download/nixos-25.11/nixos-kexec-installer-noninteractive-x86_64-linux.tar.gz

nix run github:nix-community/nixos-anywhere -- \
  --flake .#jupiter \
  --kexec /tmp/opencode/nixos-kexec.tar.gz \
  --generate-hardware-config nixos-generate-config ./hosts/jupiter/hardware-configuration.nix \
  --env-password \
  --target-host root@<lease-IP>
```

- `--kexec <file>` uploads the installer over SSH; without it the host tries
  GitHub and fails (`No route to host`).
- `--env-password` reads the password of `root` from `SSHPASS`.
- No `--disk-encryption-keys`: jupiter has no LUKS, so a reboot needs nothing
  typed on a keyboard (see the comments in `disko.nix` to add it later).
- No `--build-on remote`: the deploying NixOS machine builds the system itself.

When it finishes the machine reboots into NixOS. Then commit the generated scan:

```bash
git add hosts/jupiter/hardware-configuration.nix
git commit -m "chore(jupiter): hardware scan from the install"
```

Without `--generate-hardware-config` the placeholder file stays in place and the
machine likely will not boot, since it has almost no kernel modules.

### If it does not boot

- **Reconnect after kexec failed**: the installer runs, but at another address.
  Nothing has been wiped yet: power-cycle the machine and it boots Proxmox again,
  then retry with a DHCP reservation.
- **Wrong disk name**: disko fails before touching anything; fix `device` in
  `disko.nix`.
- The machine has a physical console: the NixOS boot menu and any error show
  there.

## 3. First login

```bash
ssh sv@jupiter.vezzalini.org      # or ssh sv@<lease-IP>
```

- The SSH host key changed with the install: `ssh-keygen -R <lease-IP>` and
  `ssh-keygen -R jupiter.vezzalini.org` if ssh complains.
- sudo asks for the password of `sv`: set it once on the machine with `passwd`
  (it lands in `/etc/shadow`, which is mutable, so it survives deployments and
  never enters the repo). SSH is key-only, so that password is only used by
  `sudo` and by the physical console. `nrs jupiter` prompts for it.
- To rotate it: `ssh -t sv@jupiter.vezzalini.org passwd`.
- Allowed keys today: `SWS000135` and `callisto`. Add another machine's
  `~/.ssh/id_ed25519.pub` to `users.users.sv.openssh.authorizedKeys.keys` in
  `hosts/jupiter/default.nix` and deploy.

## 4. Update

### From `main` (the normal way)

Nothing upgrades jupiter by itself. Its `nixos-upgrade` service
(`system.autoUpgrade` in `hosts/jupiter/default.nix`, with the timer switched
off) builds `github:vezzalinistefano/.nix/main#jupiter` and switches, without
rebooting. CI does not gate it: what is on `main` is what gets installed, so run
the checks before pushing. A notification every Monday on the Macs and callisto
reminds you to update (`modules/update-reminder`).

Edit, commit, push to `main`, then from any machine with the clone:

```bash
nsync                  # jupiter and callisto; or `nsync jupiter`
```

`nsync` (`modules/zsh`) checks that your HEAD is pushed to `main`,
then runs `nixos-upgrade` on each host. This is
the normal way to deploy: commit, push, `nsync`. What runs is then always what is
on GitHub.

```bash
sudo systemctl start nixos-upgrade     # on jupiter: the same, for that host only
journalctl -u nixos-upgrade -e         # what the last run did
```

### By hand, from another machine (for trying things)

These deploy the local tree, uncommitted edits included. The next `nsync`
switches back to `main`, so anything not pushed by then is undone.

```bash
nrs jupiter          # build on jupiter and switch
nrt jupiter          # build and activate, but a reboot goes back to the previous system
```

Both are the `nixos-deploy` function in `modules/zsh`: they connect to
`sv@jupiter.vezzalini.org` (public DNS → `192.168.8.182`, so it works at home and
through Tailscale; other hosts use `sv@<host>.local`). Pass another destination if
that does not work:

```bash
nrs jupiter sv@<lease-IP>
```

New files must be `git add`ed first, as for the other hosts.

Rollback: `sudo nixos-rebuild switch --rollback` on jupiter.

## 5. Secrets

Set up on 2026-12-08, the callisto way: jupiter's age key (derived from its SSH
host key) is `&age_jupiter` in `.sops.yaml`, its secrets are in
`secrets/jupiter.yaml` (readable by the personal GPG key, the shared age key and
jupiter), and `hosts/jupiter/default.nix` imports sops-nix and decrypts them at
activation. Today it holds the opencode/Open WebUI API keys and Open WebUI's
session key ([jupiter-chat.md](jupiter-chat.md)).

To add a secret: `scripts/set-secret.sh jupiter <name>`, declare it in
`sops.secrets` in `hosts/jupiter/default.nix`, commit, `nrs jupiter`.

If jupiter is ever reinstalled its SSH host key changes: recompute the age key
(`ssh sv@jupiter.vezzalini.org cat /etc/ssh/ssh_host_ed25519_key.pub | ssh-to-age`),
update `&age_jupiter` and run `sops updatekeys secrets/jupiter.yaml`.

A `sv` password stored the callisto way (`hashedPasswordFile`) only applies when
the account is created, so on a running machine use `passwd` instead.

## 6. Manual steps after the install

- **DHCP reservation** for `e0:d5:5e:ae:b3:a1` in the router, if not done before.
- **Windows**: while the Samsung disk still holds it, pick it from the boot
  menu (F12). `systemd-boot` does not list it (different ESP). The disk is to be
  wiped and reused by the NAS ([jupiter-nas.md](jupiter-nas.md)).
- **Firmware**: `fwupdmgr refresh && fwupdmgr update` for the board.
- **SSH key for GitHub** and **age/GPG keys** only if jupiter will push or read
  secrets, as in [new-host-setup.md](new-host-setup.md), section 7.
- **Backups**: jupiter has no restic job yet; copy the `services.restic.backups`
  block from `hosts/callisto/default.nix` and give it its own bucket and
  `secrets/jupiter.yaml` entries (see section 5).
