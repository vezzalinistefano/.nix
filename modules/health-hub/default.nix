# NixOS module: one health database and dashboard fed by TrainerDay, OMRON
# connect and Garmin Connect. The 07:00 Telegram brief is an n8n workflow on
# top of it ("Health brief", modules/n8n), which reads InfluxDB and intervals.icu.
#
#   imports = [ ../../modules/health-hub ];
#   services.health-hub = { enable = true; url = "https://health.example.org"; };
#   services.reverse-proxy.hosts.health.upstream =
#     "http://127.0.0.1:${toString config.services.health-hub.grafanaPort}";
#
# Garmin Connect is the hub:
#   TrainerDay → intervals.icu → [td-bridge, own script] → Garmin Connect
#   OMRON connect → [omramin, flake input pinned to a commit] → Garmin Connect
#   Garmin Connect → [garmin-fetch, pinned container] → InfluxDB → Grafana
#   InfluxDB + intervals.icu → [n8n workflow] → free OpenRouter model → Telegram
#
# InfluxDB 1.x and Grafana are nixpkgs (tier 1 of docs/wiki/adding-software.md);
# garmin-fetch is garmin-grafana's image (tier 2, pins/oci-images.json); omramin
# is not packaged anywhere (tier 3). Everything that talks to Garmin or OMRON
# runs as the `health-hub` user with tokens under /var/lib/health-hub, written
# once by `sudo health-hub-login` and `sudo omramin-init` (MFA needs a human).
# See docs/wiki/jupiter-health.md.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.services.health-hub;
  pin = (lib.importJSON ../../pins/oci-images.json).garmin-fetch;
  stateDir = "/var/lib/health-hub";
  user = "health-hub";
  # Fixed so the container (--user) and the host agree on who owns the tokens
  uid = 13100;

  omramin = pkgs.callPackage ./omramin.nix { src = inputs.omramin; };
  # garminconnect is the same library garmin-fetch and omramin log in with
  python = pkgs.python3.withPackages (ps: [ ps.garminconnect ]);

  fetchTokens = "${stateDir}/garmin-fetch";
  bridgeDir = "${stateDir}/td-bridge";
  bridgeTokens = "${bridgeDir}/garmin";
  omraminDir = "${stateDir}/omramin";
  tokenFile = dir: "${dir}/garmin_tokens.json";

  # The garmin-grafana dashboard, from the same project as the image (BSD-3).
  # Pinned on its own, so an image update PR never breaks the build.
  upstreamDashboard = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/arpanghosh8453/garmin-grafana/v0.6.0/Grafana_Dashboard/Garmin-Grafana-Dashboard.json";
    hash = "sha256-J1k8N/YH13LqcBxzUn3/bhUHlEjxd5bzCZEIoCr+tRc=";
  };
  dashboards = pkgs.runCommand "health-hub-dashboards" { } ''
    mkdir $out
    # The exported dashboard asks for its datasource on import; provisioning cannot
    substitute ${upstreamDashboard} $out/garmin-stats.json \
      --replace-quiet '${"$"}{DS_GARMIN_STATS}' garmin_influxdb
    cp ${pkgs.writeText "cross-check.json" (builtins.toJSON (import ./cross-check.nix))} \
      $out/cross-check.json
  '';

  # garmin-grafana's dashboard uses this panel; it is not in nixpkgs
  heatmapPanel = pkgs.grafanaPlugins.grafanaPlugin {
    pname = "marcusolsson-hourly-heatmap-panel";
    version = "2.0.1";
    packages.any = {
      url = "https://grafana.com/api/plugins/marcusolsson-hourly-heatmap-panel/versions/2.0.1/download";
      hash = "sha256-HVhYHceT2AE8JN/pfmVWpECVCA4AcUQXbsqpUillspg=";
    };
  };

  # Each sync job runs on a timer and as a command with the same user, secrets
  # and environment: `sudo health-hub-bridge --since 2026-01-01` is a backfill
  jobs = {
    td-bridge = {
      description = "Copy TrainerDay rides from intervals.icu to Garmin Connect";
      exec = "${python}/bin/python3 ${./td_bridge.py}";
      # sops secret name → the name the script reads in $CREDENTIALS_DIRECTORY
      creds."intervals-icu-api-key" = cfg.intervals.keySecret;
      env = {
        BRIDGE_ATHLETE_ID = cfg.intervals.athleteId;
        BRIDGE_SOURCES = lib.concatStringsSep "," cfg.intervals.sources;
        BRIDGE_LOOKBACK = "7";
        GARMINTOKENS = bridgeTokens;
        STATE_DIRECTORY = bridgeDir;
      };
      startAt = cfg.intervals.schedule;
      needs = tokenFile bridgeTokens;
    };
    omramin = {
      description = "Copy OMRON blood pressure and weight to Garmin Connect";
      exec = "${lib.getExe omramin} sync --days 3";
      creds = { };
      env = {
        OMRAMIN_CONFIG = "${omraminDir}/config.json";
        OMRAMIN_KEYRING_BACKEND = "file";
        HOME = omraminDir;
      };
      startAt = cfg.omronSchedule;
      needs = "${omraminDir}/config.json";
    };
  };
  loadCreds = j: lib.mapAttrsToList (n: s: "${n}:${config.sops.secrets.${s}.path}") j.creds;

  command =
    name: j:
    pkgs.writeShellScriptBin name ''
      # ${j.description}, now, as the timer would; arguments go to the script
      exec ${config.systemd.package}/bin/systemd-run --quiet --wait --collect --pipe \
        --uid=${user} --gid=${user} -p ReadWritePaths=${stateDir} \
        ${lib.concatMapStringsSep " " (c: "-p LoadCredential=${c}") (loadCreds j)} \
        ${lib.concatStringsSep " " (lib.mapAttrsToList (k: v: "--setenv=${k}=${v}") j.env)} \
        ${j.exec} "$@"
    '';

  jobService = j: {
    inherit (j) description startAt;
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    environment = j.env;
    # Nothing to do until the one-time login has written tokens
    unitConfig.ConditionPathExists = j.needs;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = j.exec;
      User = user;
      Group = user;
      LoadCredential = loadCreds j;
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ReadWritePaths = [ stateDir ];
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
    };
  };
in
{
  options.services.health-hub = {
    enable = lib.mkEnableOption "the health database, dashboard and Garmin syncs";

    url = lib.mkOption {
      type = lib.types.str;
      example = "https://health.example.org";
      description = "Public URL of Grafana (behind the reverse proxy).";
    };

    proxyLogin = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Sign in whoever the reverse proxy authenticated (its Remote-User header,
        set by modules/reverse-proxy after an Authelia login), as an admin, with
        no second Grafana login. Only turn it on when the proxy host has
        forwardAuth enabled. The admin password keeps working as a fallback.
      '';
    };

    grafanaPort = lib.mkOption {
      type = lib.types.port;
      default = 3010;
      description = "Grafana's port on 127.0.0.1.";
    };

    influxPort = lib.mkOption {
      type = lib.types.port;
      default = 8086;
      description = "InfluxDB's HTTP port.";
    };

    image = lib.mkOption {
      type = lib.types.str;
      default = "${pin.image}:${pin.tag}@${pin.digest}";
      description = "garmin-fetch image (pins/oci-images.json → garmin-fetch).";
    };

    database = lib.mkOption {
      type = lib.types.str;
      default = "GarminStats";
      description = "InfluxDB database garmin-fetch writes to (its dashboard expects this name).";
    };

    fetchSelection = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "daily_avg"
        "sleep"
        "steps"
        "heartrate"
        "stress"
        "breathing"
        "hrv"
        "vo2"
        "activity"
        "body_composition"
        "blood_pressure"
        "training_status"
        "training_readiness"
        "endurance_score"
        "fitness_age"
        "lifestyle"
      ];
      description = "What garmin-fetch reads from Garmin (its FETCH_SELECTION).";
    };

    intervals = {
      athleteId = lib.mkOption {
        type = lib.types.str;
        default = "0";
        description = ''intervals.icu athlete id; "0" means the owner of the API key.'';
      };
      keySecret = lib.mkOption {
        type = lib.types.str;
        default = "intervals-icu-api-key";
        description = "sops secret with the intervals.icu API key (Settings → Developer).";
      };
      sources = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "OAUTH_CLIENT" ];
        description = ''
          intervals.icu activity sources copied to Garmin. TrainerDay uploads
          arrive as OAUTH_CLIENT; GARMIN_CONNECT and STRAVA must never be listed
          (a loop, and Strava gives no file).
        '';
      };
      schedule = lib.mkOption {
        type = lib.types.str;
        default = "*:0/30";
        description = "When the TrainerDay bridge runs (systemd OnCalendar).";
      };
    };

    omronSchedule = lib.mkOption {
      type = lib.types.str;
      default = "hourly";
      description = "When omramin copies OMRON readings (systemd OnCalendar).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(lib.hasSuffix ":latest" cfg.image) && lib.hasInfix "@sha256:" cfg.image;
        message = "health-hub: the garmin-fetch image must be pinned by tag and digest";
      }
      {
        assertion =
          !(lib.elem "GARMIN_CONNECT" cfg.intervals.sources) && !(lib.elem "STRAVA" cfg.intervals.sources);
        message = "health-hub: copying GARMIN_CONNECT or STRAVA activities back to Garmin makes a loop";
      }
    ];

    users.users.${user} = {
      isSystemUser = true;
      group = user;
      inherit uid;
      home = stateDir;
    };
    users.groups.${user}.gid = uid;

    systemd.tmpfiles.rules = [
      "d ${stateDir} 0750 ${user} ${user} -"
      "d ${fetchTokens} 0700 ${user} ${user} -"
      "d ${bridgeDir} 0700 ${user} ${user} -"
      "d ${bridgeTokens} 0700 ${user} ${user} -"
      "d ${omraminDir} 0700 ${user} ${user} -"
    ];

    sops.secrets = {
      ${cfg.intervals.keySecret} = { };
      grafana-admin-password.owner = "grafana";
      grafana-secret-key.owner = "grafana";
    };

    # --- storage: InfluxDB 1.x, no auth. It listens on all addresses so the
    # n8n container (the brief) reaches it as host.containers.internal; the
    # firewall opens it to podman interfaces only, never to the LAN ---
    services.influxdb = {
      enable = true;
      settings = {
        reporting-disabled = true;
        http.bind-address = ":${toString cfg.influxPort}";
        meta.bind-address = "127.0.0.1:8088";
      };
    };
    networking.firewall.interfaces."podman+".allowedTCPPorts = [ cfg.influxPort ];

    # --- Garmin → InfluxDB: garmin-grafana's fetcher, always on ---
    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.garmin-fetch = {
      inherit (cfg) image;
      volumes = [ "${fetchTokens}:/tokens" ];
      extraOptions = [
        "--network=host" # InfluxDB on the host's 127.0.0.1
        "--user=${toString uid}:${toString uid}"
      ];
      environment = {
        INFLUXDB_HOST = "127.0.0.1";
        INFLUXDB_PORT = toString cfg.influxPort;
        INFLUXDB_USERNAME = "garmin"; # required by the fetcher, unused (no auth)
        INFLUXDB_PASSWORD = "unused";
        INFLUXDB_DATABASE = cfg.database;
        TOKEN_DIR = "/tokens";
        HOME = "/tmp";
        FETCH_SELECTION = lib.concatStringsSep "," cfg.fetchSelection;
        USER_TIMEZONE = config.time.timeZone;
        TZ = config.time.timeZone;
      };
    };

    systemd.services = {
      # garmin-fetch writes to the database but does not create it
      health-hub-influx-init = {
        description = "Create the health-hub InfluxDB database";
        wantedBy = [ "multi-user.target" ];
        after = [ "influxdb.service" ];
        requires = [ "influxdb.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          Restart = "on-failure";
          RestartSec = 5;
          ExecStart = "${pkgs.influxdb}/bin/influx -host 127.0.0.1 -port ${toString cfg.influxPort} -execute 'CREATE DATABASE \"${cfg.database}\"'";
        };
      };
      podman-garmin-fetch = {
        after = [ "health-hub-influx-init.service" ];
        requires = [ "health-hub-influx-init.service" ];
        # Without tokens it would ask for an MFA code nobody can type: wait for
        # `sudo health-hub-login`, which starts it
        unitConfig.ConditionPathExists = tokenFile fetchTokens;
      };
      health-hub-td-bridge = jobService jobs.td-bridge;
      health-hub-omramin = jobService jobs.omramin;
    };
    # A run missed while jupiter was off happens at boot
    systemd.timers = {
      health-hub-td-bridge.timerConfig.Persistent = true;
      health-hub-omramin.timerConfig.Persistent = true;
    };

    environment.systemPackages = [
      (command "health-hub-bridge" jobs.td-bridge)
      (command "health-hub-omramin" jobs.omramin)
      (pkgs.writeShellScriptBin "health-hub-login" ''
        # One Garmin login (password + MFA) for garmin-fetch and one for the
        # TrainerDay bridge: separate tokens, so neither refreshes the other's
        set -euo pipefail
        [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
        ${pkgs.util-linux}/bin/runuser -u ${user} -- \
          ${python}/bin/python3 ${./garmin_login.py} ${fetchTokens} ${bridgeTokens}
        systemctl restart podman-garmin-fetch.service
        echo "garmin-fetch started: journalctl -fu podman-garmin-fetch"
      '')
      (pkgs.writeShellScriptBin "omramin-init" ''
        # omramin's own setup: Garmin login (MFA), OMRON EU login, device choice.
        # Any other omramin command works too: sudo omramin-init omron list
        set -euo pipefail
        [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
        cd ${omraminDir}
        exec ${pkgs.util-linux}/bin/runuser -u ${user} -- env \
          ${lib.concatStringsSep " " (lib.mapAttrsToList (k: v: "${k}=${v}") jobs.omramin.env)} \
          ${lib.getExe omramin} "''${@:-init}"
      '')
    ];

    # --- Grafana: the dashboards, behind the reverse proxy ---
    services.grafana = {
      enable = true;
      declarativePlugins = [ heatmapPanel ];
      settings = {
        server = {
          http_addr = "127.0.0.1";
          http_port = cfg.grafanaPort;
          root_url = cfg.url;
          domain = lib.removePrefix "https://" cfg.url;
        };
        security = {
          admin_user = "admin";
          admin_password = "$__file{${config.sops.secrets.grafana-admin-password.path}}";
          secret_key = "$__file{${config.sops.secrets.grafana-secret-key.path}}";
          cookie_secure = true;
        };
        analytics = {
          reporting_enabled = false;
          check_for_updates = false;
          check_for_plugin_updates = false;
        };
        users.allow_sign_up = false;
      }
      // lib.optionalAttrs cfg.proxyLogin {
        # One login: Authelia. Grafana listens on 127.0.0.1 only, and only that
        # address (nginx) may assert a user.
        "auth.proxy" = {
          enabled = true;
          header_name = "Remote-User";
          header_property = "username";
          headers = "Name:Remote-Name Email:Remote-Email";
          auto_sign_up = true;
          whitelist = "127.0.0.1";
        };
        # A single-household instance: whoever passes Authelia runs it. (`//` is
        # shallow, so allow_sign_up is repeated here.)
        users = {
          allow_sign_up = false;
          auto_assign_org_role = "Admin";
        };
      }
      // {
        dashboards.default_home_dashboard_path = "${dashboards}/cross-check.json";
      };
      provision = {
        enable = true;
        datasources.settings.datasources = [
          {
            name = "Garmin-InfluxDB";
            uid = "garmin_influxdb";
            type = "influxdb";
            access = "proxy";
            url = "http://127.0.0.1:${toString cfg.influxPort}";
            isDefault = true;
            jsonData = {
              dbName = cfg.database;
              httpMode = "GET";
            };
          }
        ];
        dashboards.settings.providers = [
          {
            name = "health-hub";
            options.path = dashboards;
            disableDeletion = true;
          }
        ];
      };
    };
  };
}
