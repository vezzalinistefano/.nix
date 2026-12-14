# jupiter media server: Jellyfin and the downloaders

jupiter runs the media stack on top of the NAS pool at `/data`
([jupiter-nas.md](jupiter-nas.md)). Built by `modules/media-stack`
(`services.media-stack.enable = true` in `hosts/jupiter/default.nix`). It
replaces the Docker stack on solaris ([solaris-inventory.md](solaris-inventory.md)).

## 0. What runs

| App | Address | Port (127.0.0.1) | Tier |
| --- | --- | --- | --- |
| Jellyfin | `https://jellyfin.jupiter.vezzalini.org` | 8096 | 1, `services.jellyfin` |
| Sonarr (series) | `https://sonarr.jupiter.vezzalini.org` | 8989 | 1, `services.sonarr` |
| Radarr (films) | `https://radarr.jupiter.vezzalini.org` | 7878 | 1, `services.radarr` |
| Prowlarr (indexers) | `https://prowlarr.jupiter.vezzalini.org` | 9696 | 1, `services.prowlarr` |
| Bazarr (subtitles) | `https://bazarr.jupiter.vezzalini.org` | 6767 | 1, `services.bazarr` |
| SABnzbd (usenet) | `https://sabnzbd.jupiter.vezzalini.org` | 8085 | **2**, `lscr.io/linuxserver/sabnzbd` |
| qBittorrent | `https://qbittorrent.jupiter.vezzalini.org` | 8090 | 1, `services.qbittorrent` |
| FlareSolverr | (Prowlarr only) `http://127.0.0.1:8191` | 8191 | 1, `services.flaresolverr` |

All listen on 127.0.0.1 and the firewall stays closed; nginx publishes them
with the wildcard certificate ([jupiter-proxy.md](jupiter-proxy.md)), so they
work from the tailnet too. Each has a tile on the home page
([jupiter-home.md](jupiter-home.md)).

SABnzbd is a container because nixpkgs' package needs unfree `unrar`, so
cache.nixos.org never builds it ([adding-software.md](adding-software.md),
tier 2 with a trusted publisher). Its pin is `sabnzbd` in
`pins/oci-images.json`; the weekly pin PR moves it.

## 1. Folders and why nothing gets copied

```
/data/media/{tv,movies,books}       libraries: Jellyfin reads, Sonarr/Radarr write
/data/usenet/incomplete             SABnzbd assembles, repairs, unpacks (→ the SSD later)
/data/usenet/complete               SABnzbd's finished jobs
/data/torrents/{tv,movies,books}    qBittorrent, seeding
```

The same paths as on solaris, so the apps' backups restore unchanged.
Downloads and libraries live on the same pool: when Sonarr or Radarr imports a
usenet job, mergerfs **renames** it on the same disk (instant); for a torrent
they **hardlink** it, so it keeps seeding without taking space twice.

Every app runs with group `media` as its main group and umask 002, and the
folders are setgid: any app can move or rename any other's files. The folders
are created by `media-stack-dirs.service` once the pool is mounted; every app
waits for it, so with the pool down they stay down instead of writing to the
system disk.

Once the Samsung SSD is back, set `services.nas.fastDisk` and
`services.media-stack.usenetIncomplete = "/mnt/fast/usenet/incomplete"`: par2
and unrar then work on the SSD and the HDDs only see the finished files.

## 2. Hardware transcoding

Jellyfin transcodes on the **Radeon VII** through VAAPI (`/dev/dri/renderD128`):
decoding H.264, HEVC (also 10-bit), MPEG-2, VC-1; encoding H.264 and HEVC. VP9
and AV1 sources decode on the CPU. No HDR tone mapping (on AMD it needs OpenCL,
which mesa does not give Vega 20). Check it: play something at a lower quality
and look at Dashboard → Activity, which says `(HW)`.

## 3. First setup (once, after the first deploy)

Settings live in each app's database under `/var/lib/<app>`; only ports and
listen addresses are in Nix.

1. **SABnzbd:** open it, and the wizard asks for the usenet server. Then
   Config → Folders: Temporary `/incomplete`, Completed `/data/usenet/complete`.
   If it refuses the address with "Access denied - Hostname verification
   failed", add `sabnzbd.jupiter.vezzalini.org` to Config → Special →
   `host_whitelist` (or in `/var/lib/sabnzbd/sabnzbd.ini`).
2. **qBittorrent:** the first password is printed in the log:
   `journalctl -u qbittorrent | grep -i password`. Change it, and set the save
   path to `/data/torrents`.
3. **Prowlarr:** add the indexers, FlareSolverr (`http://127.0.0.1:8191`, tag
   it on the indexers that need it), then Sonarr and Radarr under Apps
   (`http://127.0.0.1:8989`, `http://127.0.0.1:7878`, their API keys).
4. **Sonarr / Radarr:** root folders `/data/media/tv` and `/data/media/movies`;
   download clients SABnzbd (`127.0.0.1:8085`, category `tv`/`movies`) and
   qBittorrent (`127.0.0.1:8090`).
5. **Bazarr:** connect Sonarr and Radarr, pick languages and providers.
6. **Jellyfin:** the wizard; libraries `/data/media/movies` and `/data/media/tv`.

## 4. Moving from solaris

Instead of step 3 for the *arr apps, bring their settings and history over:

1. On solaris, in Sonarr, Radarr, Prowlarr and Bazarr: System → Backup → Backup
   Now, and download the zip. SABnzbd: Config → General → Backup.
2. Restore each one in the jupiter app (System → Backup → Restore). Paths are
   the same; only the download clients' addresses change: `127.0.0.1:8085`
   and `127.0.0.1:8090` instead of the container names.
3. Stop the solaris containers, then move the 4 TB disk
   ([jupiter-nas.md](jupiter-nas.md) §2: no format, it keeps its files).

Plex is not carried over: Jellyfin builds its library from the files, without
Plex's watch history.
