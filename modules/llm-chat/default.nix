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
# Runs the upstream OCI image (podman), pinned by tag and digest in
# pins/oci-images.json, instead of nixpkgs' open-webui: that package is unfree,
# so cache.nixos.org does not build it and every version bump meant compiling
# its frontend on the host. Policy: docs/wiki/adding-software.md. CI proposes
# newer tags (update-pins.yml).
#
# Needs sops-nix imported by the host, with the secrets in its defaultSopsFile.
# The first account created becomes admin; later sign-ups stay "pending" until
# approved. See docs/wiki/jupiter-chat.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.llm-chat;
  ph = config.sops.placeholder;
  pin = (lib.importJSON ../../pins/oci-images.json).open-webui;
in
{
  options.services.llm-chat = {
    enable = lib.mkEnableOption "Open WebUI chat with OpenAI-compatible LLM providers";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8080;
      description = "Host port Open WebUI listens on.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Listen on all interfaces and open the port (meant for a LAN-only host).
        When false the port is bound to 127.0.0.1 only: podman's port mapping
        bypasses the NixOS firewall, so closing the firewall alone would not hide it.
      '';
    };

    url = lib.mkOption {
      type = lib.types.str;
      default = "http://${config.networking.hostName}.local:${toString cfg.port}";
      defaultText = lib.literalExpression ''"http://<hostName>.local:<port>"'';
      description = "Public URL of the UI (links in e-mails, OAuth callbacks).";
    };

    image = lib.mkOption {
      type = lib.types.str;
      default = "${pin.image}:${pin.tag}@${pin.digest}";
      defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
      description = "Container image; always a fixed tag and digest, never `latest`.";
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

    defaultModel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "deepseek-v4-1-flash-1017-uncensored";
      description = ''
        Model preselected in new chats (a model ID as the provider lists it).
        Like the providers, only read while Open WebUI has not saved its own
        setting yet; afterwards Admin Panel → Settings → Models.
      '';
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
      {
        assertion = !(lib.hasSuffix ":latest" cfg.image) && lib.hasInfix "@sha256:" cfg.image;
        message = "services.llm-chat.image must be pinned by tag and digest, never latest.";
      }
    ];

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.open-webui = {
      inherit (cfg) image;
      ports = [ "${lib.optionalString (!cfg.openFirewall) "127.0.0.1:"}${toString cfg.port}:8080" ];
      volumes = [ "/var/lib/open-webui:/app/backend/data" ];
      environment = {
        WEBUI_URL = cfg.url;
        ENABLE_OLLAMA_API = "False";
        OPENAI_API_BASE_URLS = lib.concatMapStringsSep ";" (p: p.url) cfg.providers;
        ANONYMIZED_TELEMETRY = "False";
        DO_NOT_TRACK = "True";
        SCARF_NO_ANALYTICS = "True";
      }
      // lib.optionalAttrs (cfg.defaultModel != null) { DEFAULT_MODELS = cfg.defaultModel; };
      environmentFiles = [ config.sops.templates."open-webui.env".path ];
    };

    systemd.services."podman-open-webui" = {
      # Chats, users, settings and the embedding model cache. StateDirectory also
      # moves a /var/lib/private/open-webui left by nixpkgs' DynamicUser service
      # back to /var/lib/open-webui, so switching from it keeps the data.
      serviceConfig.StateDirectory = "open-webui";
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];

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
      restartUnits = [ "podman-open-webui.service" ];
    };
  };
}
