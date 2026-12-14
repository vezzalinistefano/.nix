# solaris: asset inventory and NAS plan

solaris is a Debian 12 mini PC on the LAN. This flake does **not** manage it. It
runs the media and documents stack in Docker. The plan is to grow it into a NAS
with as many cheap HDDs as possible. This page records what it has (as of
2026-12-10) and what that means for the NAS.

Not to be confused with the old Proxmox install on jupiter, which also used the
hostname `solaris` ([jupiter-setup.md](jupiter-setup.md)).

## 0. Access

```bash
ssh -i ~/.ssh/solaris_server_key sv@solaris.lan     # 192.168.8.154
```

- SSH is key only (`publickey`). The key is `~/.ssh/solaris_server_key`; the
  default `id_ed25519` is not authorized.
- Host key: ED25519 `SHA256:oGQZI6DxBmQyTgIrGRmcEgPHbNqtwyw1pMUnc1uuMj8`.
- `sudo` asks for the password of `sv`. `sv` is in the `docker` group, so
  `docker ps/stats` works without sudo.

## 1. Hardware

| Area | Finding |
| --- | --- |
| Machine | AZW "M II" fanless mini PC, AMI BIOS 0.12 (2019-03-14) |
| CPU | Intel Pentium J4205 (Apollo Lake), 4C/4T, 1.5–2.6 GHz, AES-NI yes, AVX2 no, VT-x |
| GPU | Intel HD 505 (Quick Sync for Plex/Jellyfin transcoding) |
| RAM | 7.5 GiB LPDDR4-2400 at 1.35 V, no ECC. LPDDR4 is soldered, so **RAM cannot be upgraded**. The DMI table is template filler (vendor `ABCD`, serial `1234`, 2 × 2 GB, "max 16 GB") and does not match the 7.5 GiB the kernel sees |
| SATA | Intel AHCI with **2 ports**. Port 1 (6 Gb/s) holds the internal SSD. Port 2 is empty (probably a 2.5" bay; *check by hand*) |
| PCIe | Both root ports are used by onboard devices (Intel 3165 Wi-Fi, Realtek NIC): **no slot for an HBA**. DMI lists two "Available" slots (J6C1 x4, J7C1 x2), but they are BIOS template entries: one points at bus `00:14.0`, which does not exist in `lspci`. The Wi-Fi card is probably on an M.2 slot (*check by hand*) |
| USB | One xHCI controller: **a single 5 Gb/s bus** shared by all USB disks |
| NIC | Realtek RTL8168h/8111h gigabit (`r8169`, firmware `rtl8168h-2`), `enp2s0`. **It negotiated `100Mbps/Full` at boot** (no later drops), which points at the cable or the switch/router port, not the driver |
| Wi-Fi/BT | Intel 3165 (down), Bluetooth on |
| Temps | 45–50 °C idle |

## 2. Disks

| Dev | Disk | Bus | Use |
| --- | --- | --- | --- |
| sda | AZW 128 GB SSD | SATA | EFI 512 MB, ext4 `/` (37 of 116 GB used), 1 GB swap. SMART **PASSED**, 54,674 power-on hours (about 6.2 years), 481 power cycles, 40 °C, 0 reallocated, pending, uncorrectable or CRC errors |
| sdb | Sabrent 224 GB SSD | USB, JMicron JMS561 2-bay dock | NTFS, not mounted |
| sdc | Seagate Expansion 4 TB HDD | USB | ext4 `DATA` at `/home/sv/data`, **3.2 of 3.6 TB used (93%)**: media 3.2 TB, paperless 1.2 GB, config 0.7 GB |

No RAID, LVM or ZFS. `smartmontools.service` is running.

The Seagate behind USB did not answer plain `smartctl -a /dev/sdc` ("Read
Device Identity failed"). USB bridges need the SAT pass-through: run
`sudo smartctl -d sat -a /dev/sdc` (§5). That SMART health is still unknown.

## 3. Software

Debian 12 (kernel 6.1), Docker CE + compose plugin, 22 containers:

- Media: Plex, Jellyfin, sonarr, radarr, bazarr, prowlarr (+ nginx proxy and a
  Tailscale sidecar), profilarr, FlareSolverr, qBittorrent, SABnzbd
- Documents: Paperless-ngx (+ Postgres 16, Redis)
- Invidious (+ companion, Postgres 14)
- Homepage, Uptime Kuma, Nginx Proxy Manager, Filebrowser

Listening ports: 22, 80, 81, 443, 3000, 6767, 6881, 7878, 8080, 8989, 9696,
32400. Many images use `:latest`, against the rule in
[adding-software.md](adding-software.md).

Load: 4 GiB RAM used, **swap full (975/976 MiB)**. The heaviest containers are
Paperless (about 1.5 GiB) and the Invidious companion (about 1 GiB).

## 4. What this means for the NAS

1. **Fix the 100 Mb/s link first.** It caps every transfer at about 11 MB/s.
   Check the cable (all 8 wires, Cat5e or better) and the switch or router port.
2. **This box takes few disks:** one spare SATA bay and no PCIe slot for an
   HBA. More disks can only go on USB, and they all share one 5 Gb/s bus. USB
   bridges also drop out often, which is risky for RAID or ZFS.
3. **If solaris stays the NAS:** use mergerfs + SnapRAID. Each disk keeps its
   own filesystem, parity is computed on a schedule, and one disk dropping out
   does not break the pool. Put the disks in a powered multi-bay DAS with a
   reliable bridge.
4. **Alternative:** put the disks in jupiter (Ryzen 5 2600, ATX board). It has
   real SATA ports and PCIe slots: a cheap used LSI 9211/9207 HBA in IT mode
   adds 8 or more drives. The NAS (ZFS or SnapRAID) would then be declared in
   this flake, and solaris would only run apps.
5. **Upkeep:** RAM is at its limit and soldered (no upgrade), and the data
   disk is nearly full. The OS SSD is healthy but about 6 years old.

**Decision (2026-12-10):** jupiter becomes the NAS and the media server
([jupiter-nas.md](jupiter-nas.md), [jupiter-media.md](jupiter-media.md)): Jellyfin
replaces Plex, and the *arr apps, SABnzbd and qBittorrent move there. The 4 TB
disk moves to jupiter with its data. solaris keeps the light apps (Invidious,
Uptime Kuma, Filebrowser, Nginx Proxy Manager).

## 5. Still to collect

Collected 2026-12-10: SMART of sda, `dmidecode -t memory -t slot` and the NIC
boot log (§1, §2). Still missing:

```bash
sudo smartctl -d sat -a /dev/sdc     # 4 TB Seagate behind USB: health, hours, reallocated sectors
sudo smartctl -d sat -a /dev/sdb     # Sabrent SSD in the JMS561 dock
```

sudo needs a terminal for the password, so run it from a normal terminal and
write the output on solaris, not through a local `>` (with `ssh -t` the
password prompt would land in the file):

```bash
ssh -t -i ~/.ssh/solaris_server_key sv@solaris.lan 'sudo sh -c "…" > ~/out.txt 2>&1'
```

*Check by hand:* the bay behind SATA port 2, whether the Wi-Fi card sits in a
reusable M.2 slot, the power supply of the USB enclosures, and the Ethernet
cable category.
