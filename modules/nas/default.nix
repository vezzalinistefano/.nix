# NixOS module: a NAS out of whatever disks are at hand, the Nix way.
#
#   imports = [ ../../modules/nas ];
#   services.nas = {
#     enable = true;
#     dataDisks.disk2 = "/dev/disk/by-id/ata-ST1000DM003-1ER162_W4Y3S8GF-part1";
#     # parityDisks.parity1 = "/dev/disk/by-id/ata-<biggest disk>-part1";
#     # fastDisk = "/dev/disk/by-id/ata-Samsung_SSD_860_EVO_500GB_<serial>-part1";
#   };
#
# Disks of any size, each with its own ext4 filesystem, mounted at /mnt/<name>
# and joined by mergerfs into one tree at `poolPath`: new files go to the disk
# with the most free space, and a dead disk only takes its own files with it.
# SnapRAID adds parity once a parity disk is listed (it must be at least as big
# as the biggest data disk). Samba shares the pool on the LAN and the tailnet.
# Tier 1 of docs/wiki/adding-software.md: mergerfs, snapraid, samba and hd-idle
# from nixpkgs, all cached. See docs/wiki/jupiter-nas.md.
#
# Adding a disk: format it (ext4, see the wiki), add one line to dataDisks,
# deploy. Disks are never formatted by this module.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.nas;
  mountOf = name: "/mnt/${name}";
  dataMounts = map mountOf (lib.attrNames cfg.dataDisks);
  parityMounts = map mountOf (lib.attrNames cfg.parityDisks);
  hasParity = cfg.parityDisks != { };
  # Disk mounts never block boot (the host is headless): a missing disk is
  # skipped after 30 s and the pool below does not come up, which is visible.
  diskMount = device: {
    inherit device;
    fsType = "ext4";
    options = [
      "noatime"
      "nofail"
      "x-systemd.device-timeout=30s"
    ];
  };
  # The block devices behind the disks, for hd-idle (by-id path without -partN)
  wholeDisk = dev: lib.head (lib.splitString "-part" dev);
in
{
  options.services.nas = {
    enable = lib.mkEnableOption "mergerfs pool of mixed disks, SnapRAID parity and Samba shares";

    dataDisks = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        disk1 = "/dev/disk/by-id/ata-ST4000DM004-2CV104_ZFN0XXXX-part1";
      };
      description = ''
        Data disks: name → ext4 partition (a /dev/disk/by-id path, so a disk
        keeps its place whatever port it is on). Each is mounted at /mnt/<name>
        and joins the pool.
      '';
    };

    parityDisks = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = ''
        SnapRAID parity disks: name → ext4 partition, mounted at /mnt/<name>.
        Each must be at least as big as the biggest data disk; one parity disk
        survives one failed disk. Empty: no parity (the pool works, unprotected).
      '';
    };

    fastDisk = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        An SSD partition mounted at /mnt/fast, outside the pool: scratch space
        for downloads in progress, so the pool's disks can stay spun down.
      '';
    };

    poolPath = lib.mkOption {
      type = lib.types.str;
      default = "/data";
      description = "Where the pool is mounted.";
    };

    minFreeSpace = lib.mkOption {
      type = lib.types.str;
      default = "20G";
      description = "mergerfs stops placing new files on a disk with less free space than this.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "media";
      description = "Group that owns the shared files (Samba writes as this group).";
    };

    gid = lib.mkOption {
      type = lib.types.int;
      default = 13000;
      description = ''
        Its fixed number, so disks moved in from another machine keep working
        (solaris' `mediacenter` group was 13000).
      '';
    };

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Users in the group who may use the Samba share. Each needs a Samba
        password, set once on the host: `sudo smbpasswd -a <user>`.
      '';
    };

    spindownMinutes = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = 30;
      description = "Spin the pool's disks down after this long idle (hd-idle); null keeps them spinning.";
    };

    snapraid = {
      syncAt = lib.mkOption {
        type = lib.types.str;
        default = "04:00";
        description = "When the daily parity sync runs (systemd calendar).";
      };
      scrubAt = lib.mkOption {
        type = lib.types.str;
        default = "Sun *-*-* 05:00";
        description = "When the weekly scrub runs: checks 8% of the array, blocks not checked for 10 days.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.dataDisks != { };
        message = "services.nas needs at least one data disk.";
      }
      {
        assertion = lib.all (n: !(lib.hasPrefix "parity" n)) (lib.attrNames cfg.dataDisks);
        message = "services.nas: data disk names must not start with `parity`.";
      }
    ];

    users.groups.${cfg.group}.gid = cfg.gid;
    users.users = lib.genAttrs cfg.users (_: {
      extraGroups = [ cfg.group ];
    });

    system.fsPackages = [ pkgs.mergerfs ];
    environment.systemPackages = [
      pkgs.mergerfs
      pkgs.snapraid
      pkgs.hd-idle
    ];

    fileSystems =
      lib.mapAttrs' (n: dev: lib.nameValuePair (mountOf n) (diskMount dev)) (
        cfg.dataDisks // cfg.parityDisks
      )
      // lib.optionalAttrs (cfg.fastDisk != null) {
        "/mnt/fast" = diskMount cfg.fastDisk;
      }
      // {
        # The pool needs every data disk: if one is missing it stays down rather
        # than letting writes land in an empty /mnt/<name> on the system disk.
        ${cfg.poolPath} = {
          device = lib.concatStringsSep ":" dataMounts;
          fsType = "fuse.mergerfs";
          # Nothing to fsck: the disks below are checked on their own
          noCheck = true;
          options = [
            "nofail"
            "fsname=pool"
            # The disk with the most free space gets each new file
            "category.create=mfs"
            "minfreespace=${cfg.minFreeSpace}"
            # A disk that fills mid-write: move the file to another one
            "moveonenospc=true"
            # Large sequential media files: keep them out of the page cache
            "cache.files=off"
            "dropcacheonclose=true"
            "allow_other"
          ]
          ++ map (m: "x-systemd.requires-mounts-for=${m}") dataMounts;
        };
      };

    # Group-writable, new entries inherit the group (setgid)
    systemd.tmpfiles.rules = [
      "d ${cfg.poolPath} 2775 root ${cfg.group} -"
    ]
    ++ lib.optional (cfg.fastDisk != null) "d /mnt/fast 2775 root ${cfg.group} -";

    # Parity: only with a parity disk. Content files (the array's index) on
    # every data disk plus the system disk, so losing any one leaves copies.
    services.snapraid = lib.mkIf hasParity {
      enable = true;
      dataDisks = lib.mapAttrs (n: _: mountOf n) cfg.dataDisks;
      parityFiles = map (m: "${m}/snapraid.parity") parityMounts;
      contentFiles = [
        "/var/lib/snapraid/snapraid.content"
      ]
      ++ map (m: "${m}/snapraid.content") dataMounts;
      exclude = [
        "*.unrecoverable"
        "/lost+found/"
        "/usenet/incomplete/"
        "/torrents/incomplete/"
        "*.!qB"
        "*.part"
      ];
      sync.interval = cfg.snapraid.syncAt;
      scrub = {
        interval = cfg.snapraid.scrubAt;
        plan = 8;
        olderThan = 10;
      };
    };
    systemd.tmpfiles.settings = lib.mkIf hasParity {
      "10-snapraid"."/var/lib/snapraid".d.mode = "0700";
    };

    # Spin idle disks down (SSDs are left alone by hd-idle's default of 0)
    systemd.services.hd-idle = lib.mkIf (cfg.spindownMinutes != null) {
      description = "spin down idle NAS disks";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = lib.concatStringsSep " " (
          [
            "${pkgs.hd-idle}/bin/hd-idle -i 0"
          ]
          ++ map (d: "-a ${wholeDisk d} -i ${toString (cfg.spindownMinutes * 60)}") (
            lib.attrValues (cfg.dataDisks // cfg.parityDisks)
          )
        );
        Restart = "always";
      };
    };

    # Disk health: smartd mails nobody here; scripts/server-health.sh reads its
    # journal. Short self-test daily at 02:00, long one on Saturdays at 03:00.
    services.smartd = {
      enable = true;
      defaults.autodetected = "-a -o on -S on -s (S/../.././02|L/../../6/03) -n standby,q";
    };

    # One share, the whole pool. Files written through it belong to the group
    # and stay group-writable, so the media apps can move and rename them.
    services.samba = {
      enable = true;
      openFirewall = true;
      nmbd.enable = false;
      settings = {
        global = {
          "server string" = config.networking.hostName;
          "server min protocol" = "SMB3";
          security = "user";
          "map to guest" = "never";
          # LAN, tailnet and loopback only
          "hosts allow" = "192.168. 100.64.0.0/10 127.";
          # macOS: Finder metadata in streams, no ._ files, fast directory listing
          "vfs objects" = "catia fruit streams_xattr";
          "fruit:metadata" = "stream";
          "fruit:model" = "MacSamba";
          "fruit:posix_rename" = "yes";
          "fruit:veto_appledouble" = "no";
          "fruit:nfs_aces" = "no";
          "fruit:wipe_intentionally_left_blank_rfork" = "yes";
          "fruit:delete_empty_adfiles" = "yes";
        };
        data = {
          path = cfg.poolPath;
          browseable = "yes";
          "read only" = "no";
          "valid users" = "@${cfg.group}";
          "force group" = cfg.group;
          "create mask" = "0664";
          "directory mask" = "2775";
        };
      };
    };
    # Windows finds the share by itself (WS-Discovery); macOS through avahi
    services.samba-wsdd = {
      enable = true;
      openFirewall = true;
    };
    services.avahi.extraServiceFiles.smb = ''
      <?xml version="1.0" standalone='no'?>
      <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
      <service-group>
        <name replace-wildcards="yes">%h</name>
        <service>
          <type>_smb._tcp</type>
          <port>445</port>
        </service>
      </service-group>
    '';
  };
}
