# jupiter: periodic maintenance runbook

What to check on jupiter (headless NixOS home server) and how often. Install
and first setup are in [jupiter-setup.md](jupiter-setup.md).

Most of the upkeep is automatic. The manual part is: **run the health check
once a week, reboot when it says so, and act on any WARN/FAIL** with the
sections below.

## 0. What runs by itself

Upgrades do not: jupiter changes only when you run `nsync` (which starts its
`nixos-upgrade` service: builds `main#jupiter` from GitHub and switches, never
reboots). A notification every Monday on the Macs and callisto reminds you.

| Job | When | Unit | What it does |
| --- | --- | --- | --- |
| Garbage collection | weekly, Mon 00:00 | `nix-gc` | deletes generations older than 7 days, then unreferenced store paths |
| Store optimisation | daily | `nix-optimise` | hard-links identical files in `/nix/store` |
| TRIM | weekly | `fstrim` | trims the NVMe |
| Disk health | continuous, self-tests daily/weekly | `smartd` | watches SMART on the NVMe and every NAS disk, logs to the journal ([jupiter-nas.md](jupiter-nas.md)) |
| Firmware metadata | daily | `fwupd-refresh` | refreshes the LVFS metadata (installing stays manual) |
| herdr server | always (user service, linger) | `herdr` (user) | persistent panes and agents; **not** restarted by upgrades, see [jupiter-herdr.md](jupiter-herdr.md) |

`/tmp` is cleaned at every boot; systemd-boot keeps the last 10 generations.

## 1. Weekly: health check (2 minutes)

From callisto or a Mac:

```bash
~/.nix/scripts/server-health.sh               # sv@jupiter.vezzalini.org
~/.nix/scripts/server-health.sh sv@<IP>        # if .local does not resolve
~/.nix/scripts/server-health.sh sv@jupiter.vezzalini.org   # away from home, via Tailscale
```

Read-only, no sudo. Each line is `OK`, `WARN` or `FAIL`; the exit code is 0, 1
or 2. It checks:

| Check | WARN | FAIL | Go to |
| --- | --- | --- | --- |
| Failed systemd units | | any | [§5.1](#51-a-unit-failed) |
| Last `nixos-upgrade` | no success in 48 h | last run failed | [§5.2](#52-the-upgrade-failed-or-is-stale) |
| Booted kernel = current kernel | reboot pending | | [§2](#2-when-flagged-reboot) |
| `nix-gc`, `nix-optimise`, `fstrim` | not run since boot | last run exited non-zero | [§5.1](#51-a-unit-failed) |
| Disk `/`, `/boot` | ≥ 80 % | ≥ 90 % | [§5.3](#53-disk-filling-up) |
| Memory / 15 min load | < 10 % available / load > cores | | `htop`, `systemd-cgtop` |
| Temperatures (NVMe, CPU, GPU) | > 70 °C | > 85 °C | dust, fans, airflow |
| smartd | not running, or messages in 7 days | | [§5.4](#54-disk-health-warning) |
| Firmware | updates available | | [§3](#3-monthly) |
| Journal errors this boot | any not in the known-noise list | | `journalctl -p err -b` |
| sshd rejected logins (7 days) | ≥ 20 | | [§5.5](#55-ssh-noise) |
| herdr server (user service) | | not running | [jupiter-herdr.md §5](jupiter-herdr.md#5-troubleshooting) |
| opencode server (user service) | | not running | [jupiter-opencode.md §4](jupiter-opencode.md#4-maintenance) |
| Tailscale | connected but route not served | not connected | [jupiter-remote-access.md §3](jupiter-remote-access.md#3-troubleshooting) |

Known noise, filtered out by the script: `dbus-broker` "Ignoring duplicate name"
lines, and the `amdgpu` "Failed to read EEPROM table header" error at boot (the
discrete GPU has no RAS EEPROM; harmless).

## 2. When flagged: reboot

An upgrade switches userspace but not the running kernel. When the check
says `reboot pending`, reboot at a quiet moment:

```bash
herdr --machine jupiter agent list   # a reboot ends every herdr pane and agent
ssh -t sv@jupiter.vezzalini.org sudo systemctl reboot
# ~1 minute later
~/.nix/scripts/server-health.sh
```

No disk passphrase, so it comes back by itself. If it does not, see
[§5.6](#56-unreachable).

## 3. Monthly

1. **Firmware**: if the check showed updates:
   ```bash
   ssh -t sv@jupiter.vezzalini.org 'fwupdmgr get-updates && sudo fwupdmgr update'
   ```
   A BIOS update can reset boot settings: check after the reboot that it
   still boots NixOS (systemd-boot) and that Secure Boot is still off.
2. **SMART report** (smartd only reports changes; read the totals):
   ```bash
   ssh -t sv@jupiter.vezzalini.org sudo smartctl -a /dev/nvme0n1 | grep -E 'Critical Warning|Percentage Used|Media and Data Integrity|Unsafe Shutdowns|Temperature:'
   ```
   `Percentage Used` grows slowly; `Critical Warning` must be `0x00` and
   `Media and Data Integrity Errors` must be `0`.
3. **Rollback works**: `ssh sv@jupiter.vezzalini.org ls /nix/var/nix/profiles/` should
   show more than one `system-*-link`; the previous generation is what
   `sudo nixos-rebuild switch --rollback` goes back to.

## 4. Quarterly

- **SSH keys**: `users.users.sv.openssh.authorizedKeys.keys` in
  `hosts/jupiter/default.nix` lists only machines you still use.
- **sudo password**: rotate if it was ever typed on a machine you do not trust:
  `ssh -t sv@jupiter.vezzalini.org passwd`.
- **Version lag**: `nixos-version` on jupiter should match the nixpkgs date in
  `flake.lock` on `main` within a few days. A big gap means the flake.lock PR
  is stuck or the upgrade is failing.
- **Physical**: dust filters and fans, cables, the UPS if one is added.
- **Backups** (once set up, see [jupiter-setup.md §6](jupiter-setup.md#6-manual-steps-after-the-install)):
  restore one file to prove they work.

## 5. Fixing what the check reports

### 5.1 A unit failed

```bash
ssh sv@jupiter.vezzalini.org
systemctl --failed
journalctl -u <unit> -e          # why
sudo systemctl start <unit>      # retry once the cause is fixed
sudo systemctl reset-failed      # clear the list
```

If the fix is in the configuration, change it in the repo, push to `main`, and
apply it with `nsync jupiter`.

### 5.2 The upgrade failed or is stale

```bash
journalctl -u nixos-upgrade -e      # on jupiter: build or switch error?
```

- **Build error**: it builds whatever is on `main`, so first check CI on GitHub
  for that commit: a red one means the push is broken, fix the repo. Green means
  a transient fetch error (GitHub, cache.nixos.org); retry:
  `sudo systemctl start nixos-upgrade`. jupiter stays on the previous generation
  meanwhile.
- **Stale but not failing**: nobody ran `nsync`. The health check warns after
  14 days without an upgrade.
- **Switch broke something**: `sudo nixos-rebuild switch --rollback`, then fix
  the repo. A bad generation can also be skipped at boot from the systemd-boot
  menu (physical console).

### 5.3 Disk filling up

```bash
df -h / /boot
du -sh /nix/store
sudo nix-collect-garbage --delete-older-than 7d   # what nix-gc does weekly
sudo du -xh --max-depth=2 /var | sort -h | tail   # logs, containers, services
journalctl --disk-usage                            # sudo journalctl --vacuum-time=30d
```

`/boot` (1 GiB) holds a kernel + initrd per generation, capped at 10; it only
fills up if kernels get much bigger. Lower
`boot.loader.systemd-boot.configurationLimit` if it does.

### 5.4 Disk health warning

```bash
journalctl -u smartd -e
sudo smartctl -a /dev/nvme0n1
```

Any non-zero `Critical Warning`, growing `Media and Data Integrity Errors` or
`Available Spare` below its threshold: back up now and plan a replacement disk.
Messages about other disks concern the NAS pool: see [jupiter-nas.md](jupiter-nas.md) §4.
USB disks need `-d sat` with `smartctl`.

### 5.5 SSH noise

SSH is key-only and limited to `sv`, so rejected attempts are harmless, but many
of them mean something on the LAN is scanning, or the port is exposed through the
router. Check the router does not forward port 22.

### 5.6 Unreachable

1. `dig +short jupiter.vezzalini.org` must print `192.168.8.182`, and
   `nc -z 192.168.8.182 22` must succeed (away from home: Tailscale up, see
   [jupiter-remote-access.md](jupiter-remote-access.md)). If the address changed,
   find it in the router's DHCP leases (MAC `e0:d5:5e:ae:b3:a1`).
2. Ping answers but SSH does not: `sshd` failed, use the physical console.
3. Nothing answers: physical console. If a new generation does not boot,
   pick the previous one in the systemd-boot menu, then roll back.

## 6. Log of checks

Write a line when something needed action, so the next look has context.

| Date | Result | Action |
| --- | --- | --- |
| 2026-12-08 | exit 2: `nix-gc` FAIL, reboot pending, smartd missing | GC retention `1w` → `7d` on every host (nix only accepts days); enabled `smartd`; reboot pending into 6.18.66 |
