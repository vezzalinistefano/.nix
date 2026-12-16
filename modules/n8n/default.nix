# NixOS module: n8n workflow automation, behind the reverse proxy.
#
#   imports = [ ../../modules/n8n ];
#   services.n8n-container = { enable = true; url = "https://n8n.example.org"; };
#
# Tier 2 of docs/wiki/adding-software.md: nixpkgs' n8n is unfree (Sustainable
# Use License), so cache.nixos.org does not build it; this runs the official
# image, pinned by tag and digest in pins/oci-images.json. The pin tracks n8n's
# `stable` channel: higher version numbers can be `next` (beta) builds.
#
# `sandbox.enable` adds n8n's own sandbox service, where n8n Assistant runs the
# code it writes: an API and a runner, on a private podman network with n8n, the
# same three images n8n's installer uses (one pin, pins/oci-images.json →
# n8n-sandbox). The runner is privileged Docker-in-Docker, as upstream ships it
# outside Kubernetes: code escaping it is root on the host, so it is capped and
# never published.
#
# `proxyLogin` removes n8n's own login behind the reverse proxy: whoever passed
# Authelia is signed in as the instance owner (proxy-login.js, an n8n external
# hook). nginx proves it is nginx with a secret header, made once on the host.
# See docs/wiki/jupiter-n8n.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.n8n-container;
  pin = (lib.importJSON ../../pins/oci-images.json).n8n;
  stateDir = "/var/lib/n8n";
  # The image runs as `node` (1000:1000); the data directory must be its own
  uid = "1000";

  sandboxPin = (lib.importJSON ../../pins/oci-images.json).n8n-sandbox;
  sandboxRef = img: "${img.image}:${sandboxPin.tag}@${img.digest}";
  sb = cfg.sandbox;
  # n8n and the sandbox containers find each other by name on this network
  network = "n8n";
  keysDir = "/var/lib/n8n-sandbox-keys";
  tlsVolume = "n8n-sandbox-tls";
  podman = "${config.virtualisation.podman.package}/bin/podman";
  needs = [
    "podman-network-${network}.service"
    "n8n-sandbox-keys.service"
    "n8n-sandbox-certs.service"
  ];
  # The names the upstream TLS certificates are issued for (bootstrap-mtls.sh)
  apiName = "sandbox-api";
  runnerName = "sandbox-runner-1";
  # Read-only TLS files, as upstream's compose file mounts them
  tlsMount = "${tlsVolume}:/tls:ro";

  # proxyLogin: the nginx virtual host is the host name of `url`
  vhost = builtins.elemAt (builtins.match "https?://([^/:]+).*" cfg.url) 0;
  proxyLoginDir = "/var/lib/n8n-proxy-login";
in
{
  options.services.n8n-container = {
    enable = lib.mkEnableOption "n8n workflow automation (container)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 5678;
      description = "Port on 127.0.0.1 (the reverse proxy forwards to it).";
    };

    url = lib.mkOption {
      type = lib.types.str;
      example = "https://n8n.jupiter.example.org";
      description = "Public URL (editor links, webhook and OAuth callback URLs).";
    };

    encryptionKeySecret = lib.mkOption {
      type = lib.types.str;
      default = "n8n-encryption-key";
      description = ''
        Sops secret with N8N_ENCRYPTION_KEY, which encrypts stored credentials.
        Losing it makes them unreadable; never change it on an existing install.
      '';
    };

    image = lib.mkOption {
      type = lib.types.str;
      default = "${pin.image}:${pin.tag}@${pin.digest}";
      defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
      description = "Container image; always a fixed tag and digest, never `latest`.";
    };

    proxyLogin = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        No second login: sign in whoever the reverse proxy authenticated (its
        Remote-User header, set by modules/reverse-proxy after an Authelia
        login) as the instance owner. Only for a proxy host with forwardAuth
        enabled. n8n's own login form stays as the fallback, e.g. when a new
        n8n version moves what the hook relies on (proxy-login.js).
      '';
    };

    fileDirs = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        llm-catalog = "/var/lib/llm-catalog";
      };
      description = ''
        Host directories workflows may read and write, each mounted as
        /home/node/.n8n-files/<name> (the only place n8n lets its file nodes
        touch). The directory must be writable by uid 1000.
      '';
    };

    extraNetworks = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "llm-chat" ];
      description = "Other podman networks n8n joins, to reach containers there by name.";
    };

    sandbox = {
      enable = lib.mkEnableOption ''
        the n8n sandbox service, where n8n Assistant runs code. Its runner is a
        privileged container (Docker-in-Docker)
      '';
      memory = lib.mkOption {
        type = lib.types.str;
        default = "4g";
        description = "Memory limit of the runner, all sandboxes included (upstream asks for 4 GB).";
      };
      cpus = lib.mkOption {
        type = lib.types.str;
        default = "4";
        description = "CPU limit of the runner, all sandboxes included.";
      };
    };

    assistant = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            url = lib.mkOption {
              type = lib.types.str;
              example = "https://api.venice.ai/api/v1";
              description = "OpenAI-compatible base URL of the provider.";
            };
            model = lib.mkOption {
              type = lib.types.str;
              example = "deepseek-v4-1-flash";
              description = "Model ID at that provider; it must support tool calls.";
            };
            keySecret = lib.mkOption {
              type = lib.types.str;
              example = "venice-api-key";
              description = "Sops secret holding the provider's API key.";
            };
          };
        }
      );
      default = null;
      description = ''
        Default model of n8n Assistant (N8N_INSTANCE_AI_MODEL*). A choice saved in
        n8n's Settings → Assistant overrides it.
      '';
    };

    searxngUrl = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "http://searxng:8080";
      description = ''
        SearXNG that n8n Assistant searches the web with (it must answer JSON).
        A container name needs its network in `extraNetworks`.
      '';
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = !(lib.hasSuffix ":latest" cfg.image) && lib.hasInfix "@sha256:" cfg.image;
            message = "services.n8n-container.image must be pinned by tag and digest, never latest.";
          }
        ];

        virtualisation.podman.enable = true;
        virtualisation.oci-containers.backend = "podman";
        virtualisation.oci-containers.containers.n8n = {
          inherit (cfg) image;
          # Localhost only: podman's mappings bypass the firewall; nginx publishes it
          ports = [ "127.0.0.1:${toString cfg.port}:5678" ];
          volumes = [
            "${stateDir}:/home/node/.n8n"
          ]
          ++ lib.mapAttrsToList (name: dir: "${dir}:/home/node/.n8n-files/${name}") cfg.fileDirs;
          networks = lib.optional sb.enable network ++ cfg.extraNetworks;
          environment =
            let
              u = builtins.match "(https?)://([^/:]+).*" cfg.url;
            in
            {
              N8N_PROTOCOL = builtins.elemAt u 0;
              N8N_HOST = builtins.elemAt u 1;
              N8N_EDITOR_BASE_URL = "${cfg.url}/";
              WEBHOOK_URL = "${cfg.url}/";
              # Behind exactly one proxy (nginx): trust its X-Forwarded-* headers
              N8N_PROXY_HOPS = "1";
              GENERIC_TIMEZONE = config.time.timeZone;
              TZ = config.time.timeZone;
              N8N_DIAGNOSTICS_ENABLED = "false";
              N8N_VERSION_NOTIFICATIONS_ENABLED = "false";
              N8N_PERSONALIZATION_ENABLED = "false";
              N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS = "true";
            }
            // lib.optionalAttrs sb.enable {
              N8N_INSTANCE_AI_SANDBOX_ENABLED = "true";
              N8N_INSTANCE_AI_SANDBOX_PROVIDER = "n8n-sandbox";
              N8N_INSTANCE_AI_SANDBOX_API_URL = "http://${apiName}:8080";
              N8N_SANDBOX_SERVICE_URL = "http://${apiName}:8080";
            }
            // lib.optionalAttrs (cfg.searxngUrl != null) { N8N_INSTANCE_AI_SEARXNG_URL = cfg.searxngUrl; }
            // lib.optionalAttrs (cfg.assistant != null) {
              N8N_INSTANCE_AI_MODEL = cfg.assistant.model;
              N8N_INSTANCE_AI_MODEL_URL = cfg.assistant.url;
            };
          environmentFiles = [
            config.sops.templates."n8n.env".path
          ]
          # N8N_SANDBOX_SERVICE_API_KEY
          ++ lib.optional sb.enable "${keysDir}/n8n.env";
        };

        systemd.tmpfiles.rules = [ "d ${stateDir} 0700 ${uid} ${uid} -" ];

        sops.secrets = {
          ${cfg.encryptionKeySecret} = { };
        }
        // lib.optionalAttrs (cfg.assistant != null) { ${cfg.assistant.keySecret} = { }; };
        sops.templates."n8n.env" = {
          content = ''
            N8N_ENCRYPTION_KEY=${config.sops.placeholder.${cfg.encryptionKeySecret}}
          ''
          + lib.optionalString (cfg.assistant != null) ''
            N8N_INSTANCE_AI_MODEL_API_KEY=${config.sops.placeholder.${cfg.assistant.keySecret}}
          '';
          restartUnits = [ "podman-n8n.service" ];
        };
      }

      (lib.mkIf cfg.proxyLogin {
        assertions = [
          {
            assertion = config.services.nginx.virtualHosts ? ${vhost};
            message = "services.n8n-container.proxyLogin needs the nginx virtual host ${vhost} (services.reverse-proxy.hosts, with forwardAuth).";
          }
        ];

        virtualisation.oci-containers.containers.n8n = {
          volumes = [ "${./proxy-login.js}:/hooks/proxy-login.js:ro" ];
          environment.EXTERNAL_HOOK_FILES = "/hooks/proxy-login.js";
          # N8N_PROXY_LOGIN_SECRET
          environmentFiles = [ "${proxyLoginDir}/n8n.env" ];
        };

        # The secret nginx adds and the hook checks: made once, kept in
        # ${proxyLoginDir}. Delete both files and restart this unit, n8n and
        # nginx to rotate.
        systemd.services.n8n-proxy-login-key = {
          description = "generate the secret shared by nginx and n8n's proxy login";
          wantedBy = [ "multi-user.target" ];
          path = [ pkgs.openssl ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            umask 077
            mkdir -p ${proxyLoginDir}
            cd ${proxyLoginDir}
            if [ ! -s n8n.env ] || [ ! -s nginx.conf ]; then
              secret=$(openssl rand -hex 32)
              printf 'N8N_PROXY_LOGIN_SECRET=%s\n' "$secret" > n8n.env
              printf 'proxy_set_header X-Proxy-Login-Secret "%s";\n' "$secret" > nginx.conf
            fi
            # nginx reads its half; the directory and n8n.env stay root's
            chown root:${config.services.nginx.group} . nginx.conf
            chmod 0750 .
            chmod 0640 nginx.conf
          '';
        };
        systemd.services."podman-n8n" = {
          requires = [ "n8n-proxy-login-key.service" ];
          after = [ "n8n-proxy-login-key.service" ];
        };
        systemd.services.nginx = {
          wants = [ "n8n-proxy-login-key.service" ];
          after = [ "n8n-proxy-login-key.service" ];
        };

        # Only on "/", where forward-auth runs; the bypass paths never get it.
        # A glob, so a missing file is no nginx error (n8n then shows its login).
        services.nginx.virtualHosts.${vhost}.locations."/".extraConfig = ''
          include ${proxyLoginDir}/nginx*.conf;
        '';
      })

      (lib.mkIf sb.enable {
        # The API: n8n calls it at http://sandbox-api:8080; it hands work to the runner
        virtualisation.oci-containers.containers.n8n-sandbox-api = {
          image = sandboxRef sandboxPin;
          networks = [ network ];
          extraOptions = [ "--network-alias=${apiName}" ];
          volumes = [ tlsMount ];
          environment = {
            SANDBOX_API_GRPC_TLS_CERT_FILE = "/tls/api/grpc-server.crt";
            SANDBOX_API_GRPC_TLS_KEY_FILE = "/tls/api/grpc-server.key";
            SANDBOX_API_GRPC_TLS_CLIENT_CA_FILE = "/tls/api/ca.crt";
            SANDBOX_API_RUNNER_CONTROL_GRPC_TLS_CA_FILE = "/tls/api/ca.crt";
            SANDBOX_API_RUNNER_CONTROL_GRPC_TLS_CERT_FILE = "/tls/api/control-grpc-api-client.crt";
            SANDBOX_API_RUNNER_CONTROL_GRPC_TLS_KEY_FILE = "/tls/api/control-grpc-api-client.key";
            SANDBOX_API_RUNNER_CONTROL_GRPC_TLS_SERVER_NAME = runnerName;
          };
          environmentFiles = [ "${keysDir}/api.env" ];
        };

        # The runner: privileged Docker-in-Docker that starts one sandbox container
        # per execution. Capped; its inner images persist in a volume.
        virtualisation.oci-containers.containers.n8n-sandbox-runner = {
          image = sandboxRef sandboxPin.also.runner;
          networks = [ network ];
          extraOptions = [
            "--network-alias=${runnerName}"
            "--privileged"
            "--memory=${sb.memory}"
            "--cpus=${sb.cpus}"
            "--pids-limit=4096"
          ];
          volumes = [
            tlsMount
            "n8n-sandbox-docker:/var/lib/docker"
          ];
          environment = {
            SANDBOX_RUNNER_API_GRPC_ADDR = "${apiName}:9090";
            SANDBOX_RUNNER_HTTP_BASE_URL = "https://${runnerName}:8080";
            SANDBOX_RUNNER_CONTROL_GRPC_LISTEN_ADDR = ":9091";
            SANDBOX_RUNNER_CONTROL_GRPC_ADVERTISE_ADDR = "${runnerName}:9091";
            SANDBOX_RUNNER_ID = "runner-1";
            SANDBOX_RUNNER_DOCKER_SANDBOX_IMAGE = sandboxRef sandboxPin.also.sandbox;
            SANDBOX_RUNNER_REGISTRATION_GRPC_CA_FILE = "/tls/runner/ca.crt";
            SANDBOX_RUNNER_REGISTRATION_GRPC_CERT_FILE = "/tls/runner/grpc-client.crt";
            SANDBOX_RUNNER_REGISTRATION_GRPC_KEY_FILE = "/tls/runner/grpc-client.key";
            SANDBOX_RUNNER_REGISTRATION_GRPC_SERVER_NAME = apiName;
            SANDBOX_RUNNER_CONTROL_GRPC_TLS_CERT_FILE = "/tls/runner/control-grpc-server.crt";
            SANDBOX_RUNNER_CONTROL_GRPC_TLS_KEY_FILE = "/tls/runner/control-grpc-server.key";
            SANDBOX_RUNNER_CONTROL_GRPC_TLS_CLIENT_CA_FILE = "/tls/runner/ca.crt";
          };
          environmentFiles = [ "${keysDir}/runner.env" ];
        };

        systemd.services."podman-network-${network}" = {
          description = "podman network shared by n8n and its sandbox service";
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${podman} network create --ignore ${network}";
          };
        };
        # Name resolution between the containers: podman's DNS listens on the bridge
        networking.firewall.interfaces."podman+".allowedUDPPorts = [ 53 ];

        # Keys the containers use among themselves: made once, kept in ${keysDir}
        # (root only). Delete keys.env and restart this unit and the containers to rotate.
        systemd.services.n8n-sandbox-keys = {
          description = "generate the keys shared by n8n and its sandbox service";
          wantedBy = [ "multi-user.target" ];
          path = [ pkgs.openssl ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            StateDirectory = "n8n-sandbox-keys";
            StateDirectoryMode = "0700";
            UMask = "0077";
          };
          script = ''
            cd ${keysDir}
            if [ ! -s keys.env ]; then
              printf 'API_KEY=%s\nREGISTRATION_TOKEN=%s\nRUNNER_KEY=%s\n' \
                "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" > keys.env
            fi
            . ./keys.env
            printf 'SANDBOX_API_KEYS=%s\nSANDBOX_API_RUNNER_REGISTRATION_TOKEN=%s\nSANDBOX_API_RUNNER_API_KEY=%s\n' \
              "$API_KEY" "$REGISTRATION_TOKEN" "$RUNNER_KEY" > api.env
            printf 'SANDBOX_RUNNER_REGISTRATION_TOKEN=%s\nSANDBOX_RUNNER_API_KEYS=%s\n' \
              "$REGISTRATION_TOKEN" "$RUNNER_KEY" > runner.env
            printf 'N8N_SANDBOX_SERVICE_API_KEY=%s\n' "$API_KEY" > n8n.env
          '';
        };

        # mTLS between the API and the runner, made once by upstream's own script
        # into the ${tlsVolume} volume. `podman volume rm ${tlsVolume}` and restart
        # the sandbox containers to reissue.
        systemd.services.n8n-sandbox-certs = {
          description = "issue the n8n sandbox service's TLS certificates";
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          # The LAN's DNS fails now and then: pull with retries before running,
          # or the API and runner never start (they depend on this unit)
          script = ''
            for i in 1 2 3 4 5 6; do
              ${podman} pull ${sandboxRef sandboxPin} && break
              [ "$i" = 6 ] && exit 1
              sleep 10
            done
            ${podman} run --rm --network=none --user 0:0 -e NUM_RUNNERS=1 \
              -v ${tlsVolume}:/tls --entrypoint sh ${sandboxRef sandboxPin} -c '
                [ -s /tls/api/ca.crt ] && exit 0
                bootstrap-mtls.sh --out-dir /tls --api-san ${apiName} \
                  --control-san-prefix sandbox-runner --world-readable &&
                chown -R sandbox-api:sandbox-api /tls/api && chmod -R a+rX /tls'
          '';
        };

        systemd.services."podman-n8n-sandbox-api" = {
          requires = needs;
          after = needs;
        };
        systemd.services."podman-n8n-sandbox-runner" = {
          requires = needs ++ [ "podman-n8n-sandbox-api.service" ];
          after = needs ++ [ "podman-n8n-sandbox-api.service" ];
        };
        systemd.services."podman-n8n" = {
          requires = [
            "podman-network-${network}.service"
            "n8n-sandbox-keys.service"
          ];
          after = [
            "podman-network-${network}.service"
            "n8n-sandbox-keys.service"
            "podman-n8n-sandbox-api.service"
          ];
          wants = [ "podman-n8n-sandbox-api.service" ];
        };
      })
    ]
  );
}
