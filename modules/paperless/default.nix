# NixOS module: paperless-ngx (scan → OCR → archive) with paperless-gpt
# filing every new document by itself: title, tags, correspondent, type and
# date come from an LLM through agentgateway. paperless-ngx is tier 1
# (nixpkgs' services.paperless, cached); paperless-gpt is tier 2 (official
# image, pinned in pins/oci-images.json).
#
#   imports = [ ../../modules/paperless ];
#   services.paperless-stack = {
#     enable = true;
#     url = "https://paperless.example.org";
#   };
#
# Logging in: paperless through Authelia (OIDC, plus its own password form
# until you turn it off); paperless-gpt has no auth at all, so it is only
# reachable through the proxy's forward-auth. See docs/wiki/jupiter-paperless.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.paperless-stack;
  pin = (lib.importJSON ../../pins/oci-images.json).paperless-gpt;
  ph = config.sops.placeholder;
  local = "http://127.0.0.1:${toString config.services.paperless.port}";
in
{
  options.services.paperless-stack = {
    enable = lib.mkEnableOption "paperless-ngx with LLM auto-filing (paperless-gpt)";

    url = lib.mkOption {
      type = lib.types.str;
      example = "https://paperless.example.org";
      description = "Public URL of paperless-ngx.";
    };

    oidc = lib.mkOption {
      default = null;
      description = "Log in through Authelia (modules/authelia), client id `paperless`.";
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            issuer = lib.mkOption {
              type = lib.types.str;
              example = "https://auth.example.org";
            };
            clientSecretSecret = lib.mkOption {
              type = lib.types.str;
              default = "authelia-paperless-client-secret";
            };
          };
        }
      );
    };

    gpt = {
      port = lib.mkOption {
        type = lib.types.port;
        default = 8095;
        description = "paperless-gpt's web UI on 127.0.0.1 (review queue, prompts).";
      };
      image = lib.mkOption {
        type = lib.types.str;
        default = "${pin.image}:${pin.tag}@${pin.digest}";
        defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
      };
      llmUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:${toString config.services.agentgateway.port}/v1";
        defaultText = lib.literalExpression "agentgateway on 127.0.0.1";
        description = "OpenAI-compatible endpoint.";
      };
      llmKeySecret = lib.mkOption {
        type = lib.types.str;
        default = config.services.agentgateway.clientKeySecret;
        defaultText = lib.literalExpression "config.services.agentgateway.clientKeySecret";
      };
      model = lib.mkOption {
        type = lib.types.str;
        example = "venice/deepseek-v4-1-flash";
        description = "Model that files the documents (through agentgateway: <provider>/<model>).";
      };
      language = lib.mkOption {
        type = lib.types.str;
        default = "Italian";
        description = "Most likely language of the documents (goes into the prompt).";
      };
      apiTokenSecret = lib.mkOption {
        type = lib.types.str;
        default = "paperless-gpt-api-token";
        description = "Sops secret with a paperless-ngx API token (made in its UI, see the wiki).";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services.paperless = {
      enable = true;
      address = "127.0.0.1";
      # Nightly full export (documents + metadata) to /var/lib/paperless/export:
      # the format document_importer reads, so it is both backup and migration
      exporter.enable = true;
      settings = {
        PAPERLESS_URL = cfg.url;
        PAPERLESS_OCR_LANGUAGE = "ita+eng";
        PAPERLESS_TIME_ZONE = config.time.timeZone;
        PAPERLESS_CONSUMER_RECURSIVE = true;
        PAPERLESS_CONSUMER_SUBDIRS_AS_TAGS = true;
        # Born-digital PDFs keep their text; scans get a text layer
        PAPERLESS_OCR_MODE = "skip";
      }
      // lib.optionalAttrs (cfg.oidc != null) {
        PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
        # Existing accounts are linked from Profile → Connect, never created
        PAPERLESS_SOCIAL_AUTO_SIGNUP = false;
      };
      environmentFile = lib.mkIf (cfg.oidc != null) config.sops.templates."paperless.env".path;
    };
    # Office documents (docx, odt, eml) through Tika and Gotenberg
    services.paperless.configureTika = true;

    sops.secrets = lib.genAttrs (
      [
        cfg.gpt.apiTokenSecret
        cfg.gpt.llmKeySecret
      ]
      ++ lib.optional (cfg.oidc != null) cfg.oidc.clientSecretSecret
    ) (_: { });

    sops.templates."paperless.env" = lib.mkIf (cfg.oidc != null) {
      owner = config.services.paperless.user;
      restartUnits = [ "paperless-web.service" ];
      content = "PAPERLESS_SOCIALACCOUNT_PROVIDERS=${
        builtins.toJSON {
          openid_connect = {
            OAUTH_PKCE_ENABLED = true;
            APPS = [
              {
                provider_id = "authelia";
                name = "Authelia";
                client_id = "paperless";
                secret = ph.${cfg.oidc.clientSecretSecret};
                settings.server_url = cfg.oidc.issuer;
              }
            ];
          };
        }
      }\n";
    };

    sops.templates."paperless-gpt.env" = {
      restartUnits = [ "podman-paperless-gpt.service" ];
      content = ''
        PAPERLESS_API_TOKEN=${ph.${cfg.gpt.apiTokenSecret}}
        OPENAI_API_KEY=${ph.${cfg.gpt.llmKeySecret}}
      '';
    };

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.paperless-gpt = {
      inherit (cfg.gpt) image;
      # Host network: reaches paperless and agentgateway on 127.0.0.1
      extraOptions = [ "--network=host" ];
      # Prompts and AI workflows you edit in its UI survive restarts
      volumes = [ "/var/lib/paperless-gpt/prompts:/app/prompts" ];
      environment = {
        LISTEN_INTERFACE = "127.0.0.1:${toString cfg.gpt.port}";
        PAPERLESS_BASE_URL = local;
        PAPERLESS_PUBLIC_URL = cfg.url;
        LLM_PROVIDER = "openai";
        OPENAI_BASE_URL = cfg.gpt.llmUrl;
        LLM_MODEL = cfg.gpt.model;
        LLM_LANGUAGE = cfg.gpt.language;
        # Every new document gets this tag (a paperless workflow, see the
        # wiki); paperless-gpt files it and swaps it for -auto-done
        AUTO_TAG = "paperless-gpt-auto";
        AUTO_TAG_COMPLETE = "paperless-gpt-auto-done";
        FAIL_TAG = "paperless-gpt-failed";
        MANUAL_TAG = "paperless-gpt";
        AUTO_GENERATE_TITLE = "true";
        AUTO_GENERATE_TAGS = "true";
        AUTO_GENERATE_CORRESPONDENTS = "true";
        AUTO_GENERATE_DOCUMENT_TYPE = "true";
        AUTO_GENERATE_CREATED_DATE = "true";
        # Only tags you already use (the solaris taxonomy): no tag sprawl
        CREATE_NEW_TAGS = "false";
        LLM_REQUESTS_PER_MINUTE = "30";
      };
      environmentFiles = [ config.sops.templates."paperless-gpt.env".path ];
    };
    systemd.tmpfiles.rules = [ "d /var/lib/paperless-gpt/prompts 0750 root root -" ];
    systemd.services.podman-paperless-gpt = {
      after = [
        "paperless-web.service"
        "podman-agentgateway.service"
      ];
      wants = [ "paperless-web.service" ];
    };
  };
}
