# NixOS module: agentgateway (https://agentgateway.dev), one authenticated
# entry point for agents and apps on the host:
#   /v1/...           OpenAI-compatible LLM API; models are <provider>/<model>
#                     (deepseek/deepseek-chat, venice/..., openrouter/...)
#   /mcp              every MCP server below merged into one
#   /whisper/v1/...   local speech-to-text (modules/whisper-server)
# The admin UI (config, request log, playground) is on 127.0.0.1:adminPort; the
# host publishes it behind a login. Settings are explained in the wiki page.
# Clients send `Authorization: Bearer <key>`; the provider keys never leave
# the host. Tier 2 of docs/wiki/adding-software.md: not in nixpkgs, official
# image pinned in pins/oci-images.json.
#
# The config holds secrets, so sops renders it at activation; the container
# runs with the host network on 127.0.0.1 and reaches the other services there.
# See docs/wiki/jupiter-gateway.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.agentgateway;
  pin = (lib.importJSON ../../pins/oci-images.json).agentgateway;
  ph = config.sops.placeholder;
  bearer = {
    header = {
      name = "Authorization";
      prefix = "Bearer ";
    };
  };
  clientAuth = {
    mode = "strict";
    location = bearer;
    keys = [ { key = ph.${cfg.clientKeySecret}; } ];
  };
  loopback = port: "127.0.0.1:${toString port}";
  catalogFile = "model-catalog.json";
  # Prices set on a provider here (a local model is free: zero, not unknown)
  inlinePrices = lib.filterAttrs (_: models: models != { }) (
    lib.listToAttrs (
      map (p: {
        name = p.name;
        value = lib.mapAttrs (_: rates: { inherit rates; }) p.prices;
      }) cfg.providers
    )
  );
  catalogs =
    lib.optional (cfg.modelCatalog != null) { file = "/catalog/${catalogFile}"; }
    ++ lib.optional (inlinePrices != { }) {
      inline.providers = lib.mapAttrs (_: models: { inherit models; }) inlinePrices;
    };
  stateDir = "/var/lib/agentgateway";
  gatewayConfig = {
    config = {
      # Only the API is published (by the reverse proxy). Left alone, the stats
      # and readiness servers listen on every interface.
      adminAddr = loopback cfg.adminPort;
      statsAddr = loopback cfg.statsPort;
      readinessAddr = loopback cfg.readinessPort;
      # The repo is the truth: the admin UI shows the config, it cannot change it
      storage.mode = "readOnly";
    }
    // lib.optionalAttrs cfg.requestLog.enable {
      # Request log for the admin UI (who called which model, tokens, timing, cost)
      database.url = "${stateDir}/agentgateway.db";
    }
    // lib.optionalAttrs (catalogs != [ ]) {
      # Models and prices agentgateway's own catalog does not have: what
      # /v1/models lists for a provider, and what a request costs
      modelCatalog = catalogs;
    };

    gateways.default = {
      inherit (cfg) port;
      bindAddress = "127.0.0.1";
    };

    llm = {
      # /v1/models expands every <provider>/* with that provider's models in
      # the catalog (agentgateway's own, plus modelCatalog and prices here)
      discovery = "catalog";
      policies = {
        apiKey = clientAuth;
        # A hung provider cannot hold a request forever; long enough for a CPU model
        timeout = {
          requestTimeout = "10m";
          responseIdleTimeout = "5m";
        };
        # Rides out a provider hiccup without the client noticing
        retry = {
          attempts = 2;
          backoff = "1s";
          codes = [
            429
            502
            503
            504
          ];
        };
      }
      // lib.optionalAttrs (cfg.requestsPerMinute != null) {
        # Stops a runaway agent loop from burning credits
        localRateLimit = [
          {
            type = "requests";
            maxTokens = cfg.requestsPerMinute;
            tokensPerFill = cfg.requestsPerMinute;
            fillInterval = "60s";
          }
        ];
      };
      models = map (p: {
        name = "${p.name}/*";
        # An OpenAI-compatible API under its own name: the name is the catalog
        # key, so its models are listed and priced as its own. (`openAI` would
        # list and price everything as OpenAI's.)
        provider.custom = {
          providerOverride = p.name;
          formats = map (type: { inherit type; }) p.formats;
        };
        params = {
          baseUrl = p.url;
        }
        // lib.optionalAttrs (p.keySecret != null) { apiKey = ph.${p.keySecret}; };
        transformation.model = ''llmRequest.model.stripPrefix("${p.name}/")'';
      }) cfg.providers;
    };
  }
  // lib.optionalAttrs (cfg.mcpServers != [ ]) {
    mcp = {
      policies.apiKey = clientAuth;
      # One server being down must not take the others' tools with it
      failureMode = "failOpen";
      # Stable tool names (<server>_<tool>), whatever the set of servers
      prefixMode = "always";
      # nginx in front closes a stream that is silent for 60 s
      sseKeepAlive = "30s";
      targets = map (
        s:
        {
          inherit (s) name;
        }
        // (
          if s.openapi then
            {
              openapi = {
                host = s.url;
                schema.url = "${s.url}/openapi.json";
              };
            }
          else
            { mcp.host = s.url; }
        )
        // lib.optionalAttrs (s.tokenSecret != null) {
          policies.backendAuth.key = ph.${s.tokenSecret};
        }
      ) cfg.mcpServers;
    };
  }
  // lib.optionalAttrs (cfg.routes != [ ]) {
    routes = map (r: {
      matches = [ { path.pathPrefix = r.pathPrefix; } ];
      backends = [ { host = r.upstream; } ];
      policies = {
        apiKey = clientAuth;
        # Bounds a local model call (a Whisper transcription)
        timeout.requestTimeout = "5m";
      };
    }) cfg.routes;
  }
  // lib.optionalAttrs cfg.requestLog.enable {
    # Usage and cost only: prompts and answers are not stored (private documents
    # and health data pass through here)
    frontendPolicies.accessLog.database.llm = "metadata";
  };
in
{
  options.services.agentgateway = {
    enable = lib.mkEnableOption "agentgateway (LLM, MCP and local model gateway)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 3100;
      description = "Port on 127.0.0.1 (the reverse proxy publishes it).";
    };

    adminPort = lib.mkOption {
      type = lib.types.port;
      default = 15000;
      description = "Admin UI on 127.0.0.1 (/ui); publish it only behind a login.";
    };

    statsPort = lib.mkOption {
      type = lib.types.port;
      default = 15020;
      description = "Prometheus metrics on 127.0.0.1 (/metrics).";
    };

    readinessPort = lib.mkOption {
      type = lib.types.port;
      default = 15021;
      description = "Readiness probe on 127.0.0.1 (/healthz/ready).";
    };

    requestLog.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Keep a request log (model, tokens, timing, cost; never prompts or
        answers) in a SQLite file under /var/lib/agentgateway, shown in the
        admin UI.
      '';
    };

    modelCatalog = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = lib.literalExpression "../../pins/llm-catalog.json";
      description = ''
        Extra model catalog (agentgateway's format: providers.<name>.models.<id>
        with rates per million tokens), for providers its built-in catalog does
        not know. pins/llm-catalog.json is made by scripts/update-llm-catalog.py.
        This file is only the seed: it is copied to catalogDir when nothing is
        there, and whatever rewrites the copy (an n8n workflow) is picked up by
        agentgateway within a second, no restart.
      '';
    };

    catalogDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/llm-catalog";
      description = "Where the live catalog (model-catalog.json) is kept; agentgateway reads it, read-only.";
    };

    catalogOwner = lib.mkOption {
      type = lib.types.str;
      default = "root";
      example = "1000";
      description = "User or uid that may rewrite the live catalog (n8n's container user is 1000).";
    };

    requestsPerMinute = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = 120;
      description = ''
        LLM requests per minute over all clients, as a guard against a runaway
        agent loop (requests beyond it get 429). null removes the limit.
      '';
    };

    image = lib.mkOption {
      type = lib.types.str;
      default = "${pin.image}:${pin.tag}@${pin.digest}";
      defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
      description = "Container image; always a fixed tag and digest, never `latest`.";
    };

    clientKeySecret = lib.mkOption {
      type = lib.types.str;
      default = "agentgateway-client-key";
      description = "Sops secret with the key clients send as a bearer token.";
    };

    providers = lib.mkOption {
      default = [ ];
      description = "OpenAI-compatible LLM providers, served as models <name>/<model>.";
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption {
              type = lib.types.str;
              example = "deepseek";
            };
            url = lib.mkOption {
              type = lib.types.str;
              example = "https://api.deepseek.com/v1";
              description = "Base URL; /chat/completions etc. are appended.";
            };
            keySecret = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Sops secret with the provider's key; null for a local server.";
            };
            formats = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [
                "completions"
                "embeddings"
              ];
              description = "OpenAI API shapes the provider serves (agentgateway's custom provider formats).";
            };
            prices = lib.mkOption {
              type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
              default = { };
              example = {
                "qwen3-vl-4b" = {
                  input = "0";
                  output = "0";
                };
              };
              description = ''
                USD per million tokens for models no catalog has (input, output,
                cacheRead, ...). A model listed here also shows in /v1/models.
              '';
            };
          };
        }
      );
    };

    mcpServers = lib.mkOption {
      default = [ ];
      description = "MCP servers merged into /mcp (tools are prefixed with the name).";
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption { type = lib.types.str; };
            url = lib.mkOption {
              type = lib.types.str;
              example = "http://127.0.0.1:5678/mcp-server/http";
            };
            openapi = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "A plain REST API with <url>/openapi.json, exposed as MCP tools.";
            };
            tokenSecret = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Sops secret with the bearer token the server itself wants.";
            };
          };
        }
      );
    };

    routes = lib.mkOption {
      default = [ ];
      description = "Plain HTTP services behind the client key (local models).";
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            pathPrefix = lib.mkOption {
              type = lib.types.str;
              example = "/whisper/";
            };
            upstream = lib.mkOption {
              type = lib.types.str;
              example = "127.0.0.1:8178";
            };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(lib.hasSuffix ":latest" cfg.image) && lib.hasInfix "@sha256:" cfg.image;
        message = "services.agentgateway.image must be pinned by tag and digest, never latest.";
      }
    ];

    sops.secrets = lib.genAttrs (
      [ cfg.clientKeySecret ]
      ++ lib.concatMap (p: lib.optional (p.keySecret != null) p.keySecret) cfg.providers
      ++ lib.concatMap (s: lib.optional (s.tokenSecret != null) s.tokenSecret) cfg.mcpServers
    ) (_: { });

    # The image runs as uid 65532 (distroless "nonroot"): a host user with that
    # uid owns the rendered config, so the container can read it and nobody else
    users.users.agentgateway = {
      isSystemUser = true;
      uid = 65532;
      group = "agentgateway";
    };
    users.groups.agentgateway.gid = 65532;

    # JSON is YAML; rendered with the secrets filled in, readable by that user only
    sops.templates."agentgateway.yaml" = {
      owner = "agentgateway";
      content = builtins.toJSON gatewayConfig;
      restartUnits = [ "podman-agentgateway.service" ];
    };

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.agentgateway = {
      inherit (cfg) image;
      volumes = [
        "${config.sops.templates."agentgateway.yaml".path}:/config.yaml:ro"
      ]
      ++ lib.optional cfg.requestLog.enable "${stateDir}:${stateDir}"
      # The directory, not the file: a rewritten file must stay visible inside
      ++ lib.optional (cfg.modelCatalog != null) "${cfg.catalogDir}:/catalog:ro";
      environmentFiles = [ "${stateDir}/session.env" ];
      cmd = [
        "-f"
        "/config.yaml"
      ];
      # Reaches whisper, n8n and credits on 127.0.0.1; listens on 127.0.0.1 only
      extraOptions = [
        "--network=host"
        # Non-root image, ports above 1024: it needs no capability at all
        "--cap-drop=ALL"
        "--security-opt=no-new-privileges"
      ];
    };

    # State owned by the container's user: the request log database and the
    # session key
    systemd.tmpfiles.rules = [
      "d ${stateDir} 0700 agentgateway agentgateway -"
    ]
    ++ lib.optional (
      cfg.modelCatalog != null
    ) "d ${cfg.catalogDir} 0755 ${cfg.catalogOwner} ${cfg.catalogOwner} -";

    # The live catalog starts as the one in the repo. An empty or missing file
    # is replaced; a file something keeps fresh is left alone.
    systemd.services.agentgateway-catalog-seed = lib.mkIf (cfg.modelCatalog != null) {
      description = "Seed agentgateway's model catalog";
      wantedBy = [ "podman-agentgateway.service" ];
      before = [ "podman-agentgateway.service" ];
      after = [ "systemd-tmpfiles-setup.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        f=${cfg.catalogDir}/${catalogFile}
        [ -s "$f" ] || install -m 0644 -o ${cfg.catalogOwner} ${cfg.modelCatalog} "$f"
      '';
    };

    # MCP session IDs are encrypted with this key. Made once on the host, so it
    # is in no repo and survives restarts (a new key would drop open sessions).
    systemd.services.agentgateway-session-key = {
      description = "Create agentgateway's session key";
      wantedBy = [ "podman-agentgateway.service" ];
      before = [ "podman-agentgateway.service" ];
      after = [ "systemd-tmpfiles-setup.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "agentgateway";
        UMask = "0077";
      };
      script = ''
        f=${stateDir}/session.env
        [ -s "$f" ] || printf 'SESSION_KEY=%s\n' "$(${pkgs.openssl}/bin/openssl rand -hex 32)" > "$f"
      '';
    };
    systemd.services.podman-agentgateway = {
      requires = [ "agentgateway-session-key.service" ];
      after = [ "agentgateway-session-key.service" ];
    };
  };
}
