# NixOS module: a browser chat with LLM providers through Open WebUI.
# Each provider is an OpenAI-compatible base URL plus the name of a sops secret
# holding its API key; Open WebUI talks to them directly (no gateway), so every
# model of every provider shows up in one model picker.
#
#   imports = [ ../../modules/llm-chat ];
#   services.llm-chat = {
#     enable = true;
#     providers = [
#       { url = "https://openrouter.ai/api/v1"; keySecret = "openrouter-api-key"; }
#     ];
#   };
#
# Needs sops-nix imported by the host, with the secrets in its defaultSopsFile.
# The first account created becomes admin; later sign-ups stay "pending" until
# approved. The package is unfree, so it is built locally (not on
# cache.nixos.org). See docs/wiki/jupiter-chat.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.llm-chat;
  ph = config.sops.placeholder;
in
{
  options.services.llm-chat = {
    enable = lib.mkEnableOption "Open WebUI chat with OpenAI-compatible LLM providers";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8080;
      description = "Port Open WebUI listens on.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open the port on all interfaces (meant for a LAN-only host).";
    };

    url = lib.mkOption {
      type = lib.types.str;
      default = "http://${config.networking.hostName}.local:${toString cfg.port}";
      defaultText = lib.literalExpression ''"http://<hostName>.local:<port>"'';
      description = "Public URL of the UI (links in e-mails, OAuth callbacks).";
    };

    providers = lib.mkOption {
      description = ''
        OpenAI-compatible providers. Only read on the first start: afterwards
        Open WebUI keeps its connections in its database (Admin Panel → Settings
        → Connections).
      '';
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            url = lib.mkOption {
              type = lib.types.str;
              example = "https://api.deepseek.com/v1";
              description = "Base URL of the OpenAI-compatible API.";
            };
            keySecret = lib.mkOption {
              type = lib.types.str;
              example = "deepseek-api-key";
              description = "Name of the sops secret holding the API key.";
            };
          };
        }
      );
    };

    secretKeySecret = lib.mkOption {
      type = lib.types.str;
      default = "open-webui-secret-key";
      description = "Sops secret with WEBUI_SECRET_KEY (signs sessions; keeps logins across restarts).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.providers != [ ];
        message = "services.llm-chat.providers is empty: nothing to chat with.";
      }
    ];

    services.open-webui = {
      enable = true;
      host = "0.0.0.0";
      inherit (cfg) port openFirewall;
      environment = {
        WEBUI_URL = cfg.url;
        ENABLE_OLLAMA_API = "False";
        OPENAI_API_BASE_URLS = lib.concatMapStringsSep ";" (p: p.url) cfg.providers;
        ANONYMIZED_TELEMETRY = "False";
        DO_NOT_TRACK = "True";
        SCARF_NO_ANALYTICS = "True";
      };
      environmentFile = config.sops.templates."open-webui.env".path;
    };

    # Declared here too (merges with any owner the host sets for other users of
    # the same key, e.g. opencode), so the placeholders below resolve.
    sops.secrets = lib.genAttrs ([ cfg.secretKeySecret ] ++ map (p: p.keySecret) cfg.providers) (
      _: { }
    );

    # Keys go in through an env file rendered at activation, never in the store;
    # same order as OPENAI_API_BASE_URLS
    sops.templates."open-webui.env" = {
      content = ''
        WEBUI_SECRET_KEY=${ph.${cfg.secretKeySecret}}
        OPENAI_API_KEYS=${lib.concatMapStringsSep ";" (p: ph.${p.keySecret}) cfg.providers}
      '';
      restartUnits = [ "open-webui.service" ];
    };
  };
}
