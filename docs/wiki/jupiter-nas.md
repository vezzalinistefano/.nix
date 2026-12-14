# jupiter NAS: mixed disks, one pool

jupiter is the home NAS. It takes whatever disks turn up (any size, any brand)
and joins them into **one folder tree at `/data`**, shared on the LAN and the
tailnet as the Samba share `data`. Built by `modules/nas` (`services.nas`), set
in `hosts/jupiter/default.nix`. The apps that use it are in
[jupiter-media.md](jupiter-media.md).

## 0. How it is built

| Piece | What it does |
| --- | --- |
| One ext4 per disk, `/mnt/<name>` | Each disk stays a normal, readable filesystem: pull it out and read it anywhere |
| **mergerfs** → `/data` | Joins the disks; each new file goes to the disk with the most free space (`category.create=mfs`), never below 20 GB free |
| **SnapRAID** (off until a parity disk exists) | Parity computed daily at 04:00, scrub weekly; one parity disk rebuilds any one dead disk |
| **Samba** share `data` | SMB3 only, users of group `media`, LAN (`192.168.*`) and tailnet (`100.64.0.0/10`) only; macOS extras (`fruit`), found by Finder (avahi) and Windows (wsdd) |
| **hd-idle** | Spins the pool's disks down after 30 min idle |
| **smartd** | Short self-test daily 02:00, long one Saturdays 03:00, skipped if the disk sleeps; failures in the journal (`scripts/server-health.sh`) |
| Group `media`, gid **13000** | Owns everything; same number as solaris' `mediacenter`, so disks moved from there need no `chown` |

Tier 1 of [adding-software.md](adding-software.md): mergerfs, snapraid, samba,
hd-idle and smartmontools from nixpkgs, all cached.

Why this and not ZFS or RAID: the disks are mismatched and arrive one at a time.
mergerfs uses every byte of every disk, a dead disk only loses its own files
(the others keep theirs), and SnapRAID suits files written once and read many
times, which is what media is.

## 1. Disks now

| Name | Disk | Port | Notes |
| --- | --- | --- | --- |
| `disk2` | Seagate Barracuda 1 TB `ST1000DM003`, serial `W4Y3S8GF` | SATA (ata5) | 7200 rpm, CMR. SMART passed 2026-12-10: 16,920 h, no bad sectors |
| `disk1` (to come) | Seagate 4 TB, from solaris | USB or SATA if shucked | Joins **with its data**: `media/`, `usenet/`, `torrents/` are already the pool's layout |
| `fast` (to come) | Samsung 860 EVO 500 GB | SATA | Not detected since 2026-12-10 (cable or power). Will hold downloads in progress |

**No parity yet.** A parity disk must be at least as big as the biggest data
disk (4 TB once `disk1` joins). Until then a dead disk loses its files; media
can be fetched again. **The next disk to buy should be the biggest affordable**:
it becomes `parity1`.

## 2. Adding a disk

1. Shut down for SATA (`sudo poweroff`), connect, boot. USB: just plug it in.
2. Find it and check it (both read-only):
   ```bash
   ls -l /dev/disk/by-id/ | grep -v part
   sudo smartctl -a /dev/disk/by-id/<id>     # USB enclosure: add -d sat
   ```
   Do not use a disk with reallocated or pending sectors.
3. Format it. **This erases it**; the by-id path makes sure it is that disk:
   ```bash
   D=/dev/disk/by-id/<id>
   sudo wipefs -a $D && printf "label: gpt\n,,L\n" | sudo sfdisk $D && sudo udevadm settle &&
     sudo mkfs.ext4 -L <name> -m 0 -T largefile $D-part1
   ```
   `-m 0`: no 5% root reserve (data disk); `-T largefile`: one inode per MB.
4. Add `<name> = "/dev/disk/by-id/<id>-part1";` to `services.nas.dataDisks` (or
   `parityDisks`, if it is at least as big as every data disk), commit, push,
   `nsync`.

A disk that already holds files (like the 4 TB from solaris) skips step 3: its
folders simply appear in `/data`.

## 3. Using the share

| From | Address |
| --- | --- |
| macOS Finder | ⌘K → `smb://jupiter.local/data` (or it appears under Network) |
| Windows | `\\jupiter.local\data` (or under Network) |
| callisto / Linux | `smb://jupiter.local/data` in the file manager |
| Away from home | the same, through Tailscale ([jupiter-remote-access.md](jupiter-remote-access.md)); use `192.168.8.182` instead of `jupiter.local` |

The login is `sv` with a **Samba password**, separate from the system one. Set
it once on jupiter: `sudo smbpasswd -a sv`. Another person: add them to
`services.nas.users` and run the same command for them.

## 4. When something goes wrong

- **`/data` is missing:** a data disk did not mount, and the pool refuses to
  come up without all of them, so nothing gets written to an empty mount point
  on the system disk. The media apps stop too. `systemctl status mnt-disk2.mount`
  and `journalctl -b -u data.mount` say which disk.
- **A disk died, with parity:** replace it, format the new one with the same
  name, put its id in `dataDisks`, deploy, then `sudo snapraid -d <name> -l fix.log fix`.
- **A disk died, without parity:** its files are gone. Remove its line, deploy,
  and let Sonarr and Radarr find the missing episodes and films again.
- **Parity check by hand:** `sudo snapraid status`, `sudo snapraid diff`.
