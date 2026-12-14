# NixOS module: the media server on top of the NAS pool (modules/nas).
#
#   imports = [ ../../modules/nas ../../modules/media-stack ];
#   services.media-stack.enable = true;
#
# Jellyfin (hardware transcoding through VAAPI), Sonarr, Radarr, Prowlarr,
# Bazarr, qBittorrent and FlareSolverr are nixpkgs services (tier 1 of
# docs/wiki/adding-software.md). SABnzbd is linuxserver.io's image (tier 2:
# nixpkgs' sabnzbd needs unfree unrar, so it is not cached), pinned by tag and
# digest in pins/oci-images.json.
#
# The pool is mounted at /data with solaris' layout, so the apps' backups from
# there restore with the same paths:
#   /data/media/{tv,movies,books}       libraries (Jellyfin reads, the *arr write)
#   /data/usenet/{incomplete,complete}  SABnzbd
#   /data/torrents/{tv,movies,books}    qBittorrent (seeding)
# Downloads and libraries are on the same pool, so an import is a rename on the
# same disk (usenet) or a hardlink (torrents), never a copy. Every app runs with
# the pool's group as its primary group and umask 002, so they can all move and
# rename each other's files.
#
# Every web UI listens on 127.0.0.1 only (the firewall stays closed); nginx
# publishes them (services.reverse-proxy.hosts in the host). See
# docs/wiki/jupiter-media.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.media-stack;
  nas = config.services.nas;
  pin = (lib.importJSON ../../pins/oci-images.json).sabnzbd;
  group = nas.group;
  data = nas.poolPath;
  # Native services that read or write the pool: they wait for it, and their
  # new files stay group-writable
  poolServices = [
    "jellyfin"
    "sonarr"
    "radarr"
    "bazarr"
    "qbittorrent"
  ];
  writers = [
    "sonarr"
    "radarr"
    "bazarr"
    "qbittorrent"
  ];
  dirs = [
    "media/tv"
    "media/movies"
    "media/books"
    "usenet/complete"
    "torrents/tv"
    "torrents/movies"
    "torrents/books"
  ];
in
{
  options.services.media-stack = {
    enable = lib.mkEnableOption "Jellyfin and the *arr download stack on the NAS pool";

    ports = lib.mkOption {
      type = lib.types.attrsOf lib.types.port;
      default = {
        jellyfin = 8096;
        sonarr = 8989;
        radarr = 7878;
        prowlarr = 9696;
        bazarr = 6767;
        qbittorrent = 8090;
        sabnzbd = 8085;
        flaresolverr = 8191;
      };
      description = "Ports on 127.0.0.1 (Jellyfin's is fixed by Jellyfin itself).";
    };

    renderDevice = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "/dev/dri/renderD128";
      description = "GPU for Jellyfin's VAAPI transcoding; null transcodes on the CPU.";
    };

    usenetIncomplete = lib.mkOption {
      type = lib.types.str;
      default = "${data}/usenet/incomplete";
      defaultText = lib.literalExpression ''"''${services.nas.poolPath}/usenet/incomplete"'';
      example = "/mnt/fast/usenet/incomplete";
      description = ''
        Where SABnzbd assembles, repairs and unpacks. An SSD here (services.nas.fastDisk)
        keeps the heavy random I/O off the pool. Point SABnzbd's "Temporary
        Download Folder" at /incomplete.
      '';
    };

    sabnzbd = {
      image = lib.mkOption {
        type = lib.types.str;
        default = "${pin.image}:${pin.tag}@${pin.digest}";
        defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
        description = "SABnzbd image; always a fixed tag and digest, never `latest`.";
      };
      uid = lib.mkOption {
        type = lib.types.int;
        default = 13001;
        description = "User SABnzbd runs as inside the container (PUID).";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = nas.enable;
        message = "services.media-stack needs services.nas (the pool at /data).";
      }
      {
        assertion =
          !(lib.hasSuffix ":latest" cfg.sabnzbd.image) && lib.hasInfix "@sha256:" cfg.sabnzbd.image;
        message = "services.media-stack.sabnzbd.image must be pinned by tag and digest, never latest.";
      }
    ];

    services.jellyfin = {
      enable = true;
      inherit group;
      hardwareAcceleration = lib.mkIf (cfg.renderDevice != null) {
        enable = true;
        type = "vaapi";
        device = cfg.renderDevice;
      };
      transcoding = lib.mkIf (cfg.renderDevice != null) {
        enableHardwareEncoding = true;
        # No tone mapping: on AMD it needs OpenCL (ROCm), which Vega 20 on
        # mesa does not give; HDR is played as is or transcoded without it
        # What AMD Vega (Radeon VII: UVD 7.2, VCE 4.1) decodes and encodes; VP9
        # and AV1 fall back to the CPU
        hardwareDecodingCodecs = {
          h264 = true;
          hevc = true;
          hevc10bit = true;
          mpeg2 = true;
          vc1 = true;
        };
        hardwareEncodingCodecs.hevc = true;
      };
    };
    hardware.graphics.enable = lib.mkIf (cfg.renderDevice != null) true;
    users.users.jellyfin.extraGroups = lib.mkIf (cfg.renderDevice != null) [
      "render"
      "video"
    ];

    services.sonarr = {
      enable = true;
      inherit group;
      settings.server = {
        port = cfg.ports.sonarr;
        bindaddress = "127.0.0.1";
      };
    };
    services.radarr = {
      enable = true;
      inherit group;
      settings.server = {
        port = cfg.ports.radarr;
        bindaddress = "127.0.0.1";
      };
    };
    # Prowlarr only talks to indexers and the *arr: it never touches the pool
    services.prowlarr = {
      enable = true;
      settings.server = {
        port = cfg.ports.prowlarr;
        bindaddress = "127.0.0.1";
      };
    };
    services.bazarr = {
      enable = true;
      inherit group;
      settings.general = {
        port = cfg.ports.bazarr;
        ip = "127.0.0.1";
      };
    };
    services.qbittorrent = {
      enable = true;
      inherit group;
      webuiPort = cfg.ports.qbittorrent;
    };
    # Cloudflare-protected indexers, for Prowlarr: http://127.0.0.1:8191
    services.flaresolverr = {
      enable = true;
      port = cfg.ports.flaresolverr;
    };

    systemd.services =
      lib.genAttrs poolServices (_: {
        unitConfig.RequiresMountsFor = [ data ];
        requires = [ "media-stack-dirs.service" ];
        after = [ "media-stack-dirs.service" ];
      })
      // lib.genAttrs writers (_: {
        serviceConfig.UMask = lib.mkForce "0002";
      })
      // {
        # The library layout, created on the pool once it is mounted (setgid:
        # everything below inherits the group). Existing folders are kept.
        media-stack-dirs = {
          description = "create the media folders on the NAS pool";
          unitConfig.RequiresMountsFor = [ data ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script =
            lib.concatMapStrings (d: ''
              install -d -m 2775 -g ${group} ${data}/${d}
            '') dirs
            + ''
              install -d -m 2775 -g ${group} ${cfg.usenetIncomplete}
            '';
        };
        podman-sabnzbd = {
          unitConfig.RequiresMountsFor = [
            data
            cfg.usenetIncomplete
          ];
          requires = [ "media-stack-dirs.service" ];
          after = [ "media-stack-dirs.service" ];
        };
      };

    users.users.sabnzbd = {
      isSystemUser = true;
      inherit (cfg.sabnzbd) uid;
      inherit group;
      description = "SABnzbd (container)";
    };
    systemd.tmpfiles.rules = [ "d /var/lib/sabnzbd 0750 sabnzbd ${group} -" ];

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.sabnzbd = {
      inherit (cfg.sabnzbd) image;
      # Localhost only: podman's mappings bypass the firewall; nginx publishes it
      ports = [ "127.0.0.1:${toString cfg.ports.sabnzbd}:8080" ];
      volumes = [
        "/var/lib/sabnzbd:/config"
        # Same path as on solaris and as Sonarr/Radarr see it
        "${data}/usenet:${data}/usenet"
        "${cfg.usenetIncomplete}:/incomplete"
      ];
      environment = {
        PUID = toString cfg.sabnzbd.uid;
        PGID = toString nas.gid;
        UMASK = "002";
        TZ = config.time.timeZone;
      };
    };
  };
}
