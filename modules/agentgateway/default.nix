# NixOS module: agentgateway (https://agentgateway.dev), one authenticated
# entry point for agents and apps on the host:
#   /v1/...           OpenAI-compatible LLM API; models are <provider>/<model>
#                     (deepseek/deepseek-chat, venice/..., openrouter/...)
#   /mcp              every MCP server below merged into one
#   /whisper/v1/...   local speech-to-text (modules/whisper-server)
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
  gatewayConfig = {
    gateways.default = {
      inherit (cfg) port;
      bindAddress = "127.0.0.1";
    };

    llm = {
      policies.apiKey = clientAuth;
      models = map (p: {
        name = "${p.name}/*";
        provider = "openAI";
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
      policies.apiKey = clientAuth;
    }) cfg.routes;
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
      volumes = [ "${config.sops.templates."agentgateway.yaml".path}:/config.yaml:ro" ];
      cmd = [
        "-f"
        "/config.yaml"
      ];
      # Reaches whisper, n8n and credits on 127.0.0.1; listens on 127.0.0.1 only
      extraOptions = [ "--network=host" ];
    };
  };
}
