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
# Optional pieces that make it behave like the hosted chat products, each a
# container of its own on a private podman network (nothing published on the
# host): webSearch (SearXNG, a self-hosted meta search the models can call),
# terminal (Open Terminal, a sandbox where the models run real code), plus
# imageGeneration, taskModel and toolServers. The keys those containers share
# are generated on the host (/var/lib/llm-chat-keys), not kept in sops: nobody
# ever types them.
#
# Needs sops-nix imported by the host, with the secrets in its defaultSopsFile.
# The first account created becomes admin; later sign-ups stay "pending" until
# approved. See docs/wiki/jupiter-chat.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.llm-chat;
  ph = config.sops.placeholder;
  pins = lib.importJSON ../../pins/oci-images.json;
  pin = pins.open-webui;
  ref = p: "${p.image}:${p.tag}@${p.digest}";

  # Containers find each other by name on this network (podman's own DNS)
  network = "llm-chat";
  keysDir = "/var/lib/llm-chat-keys";
  podman = "${config.virtualisation.podman.package}/bin/podman";
  # Every container here starts after the network and the generated keys exist
  needs = [
    "podman-network-${network}.service"
    "llm-chat-keys.service"
  ];
  afterNeeds = {
    requires = needs;
    after = needs;
  };

  searxngSettings = (pkgs.formats.yaml { }).generate "searxng-settings.yml" {
    use_default_settings = true;
    server = {
      # Only Open WebUI talks to it, from the private network: no bot detection
      limiter = false;
      public_instance = false;
      image_proxy = false;
    };
    # Open WebUI asks for JSON; without it SearXNG answers 403
    search.formats = [
      "html"
      "json"
    ];
  };

  # What Open WebUI needs to reach the sandbox; @KEY@ is filled in on the host
  terminalConnections = builtins.toJSON [
    {
      id = "open-terminal";
      name = "Sandbox";
      url = "http://open-terminal:8000";
      key = "@KEY@";
      auth_type = "bearer";
      enabled = true;
    }
  ];

  toolServerConnections = builtins.toJSON (
    map (t: {
      inherit (t) url;
      path = "openapi.json";
      type = "openapi";
      auth_type = "none";
      key = "";
      config.enable = true;
      info = {
        inherit (t) name description;
      };
    }) cfg.toolServers
  );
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
        OpenAI-compatible providers. Only read on the first start (like every
        other setting here that Open WebUI can also change in its Admin Panel:
        the environment is the default, a value saved there wins): afterwards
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

    taskModel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "deepseek-chat";
      description = ''
        Cheap model for the background work (chat titles, tags, follow-up
        suggestions, search queries). Unset, the chat's own model does it, so
        an expensive model also pays for every title.
      '';
    };

    webSearch = {
      enable = lib.mkEnableOption "web search for the models, through a SearXNG container";
      resultCount = lib.mkOption {
        type = lib.types.ints.positive;
        default = 5;
        description = "Pages fetched and read per search.";
      };
      image = lib.mkOption {
        type = lib.types.str;
        default = ref pins.searxng;
        defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
        description = "SearXNG image; a fixed tag and digest.";
      };
    };

    terminal = {
      enable = lib.mkEnableOption ''
        a sandbox container (Open Terminal) where the models run code and
        shell commands and keep files. It has internet access (pip, git) and
        can reach what the LAN lets a machine reach; it cannot see the host's
        files or secrets
      '';
      memory = lib.mkOption {
        type = lib.types.str;
        default = "4g";
        description = "Memory limit of the sandbox.";
      };
      cpus = lib.mkOption {
        type = lib.types.str;
        default = "4";
        description = "CPU limit of the sandbox.";
      };
      image = lib.mkOption {
        type = lib.types.str;
        default = ref pins.open-terminal;
        defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
        description = "Open Terminal image; a fixed tag and digest.";
      };
    };

    imageGeneration = lib.mkOption {
      default = null;
      description = "Image generation through an OpenAI-compatible images API.";
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            url = lib.mkOption {
              type = lib.types.str;
              example = "https://api.venice.ai/api/v1";
              description = "Base URL of the API (the one serving /images/generations).";
            };
            keySecret = lib.mkOption {
              type = lib.types.str;
              description = "Name of the sops secret holding its API key.";
            };
            model = lib.mkOption {
              type = lib.types.str;
              example = "venice-sd35";
              description = "Image model ID.";
            };
            size = lib.mkOption {
              type = lib.types.str;
              default = "1024x1024";
              description = "Default image size.";
            };
          };
        }
      );
    };

    toolServers = lib.mkOption {
      default = [ ];
      description = ''
        OpenAPI tool servers every chat can call (no authentication). Open
        WebUI fetches <url>/openapi.json from inside its container, so the URL
        must resolve there: a LAN or public name, not 127.0.0.1.
      '';
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            url = lib.mkOption { type = lib.types.str; };
            name = lib.mkOption { type = lib.types.str; };
            description = lib.mkOption {
              type = lib.types.str;
              default = "";
            };
          };
        }
      );
    };

    oidc = lib.mkOption {
      default = null;
      description = ''
        Log in through an OpenID Connect provider (Authelia, modules/authelia). An
        existing account with the same e-mail is taken over. The username/password
        form stays until it is switched off in Admin Panel → Settings → General,
        so a broken provider never locks you out.
      '';
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            providerUrl = lib.mkOption {
              type = lib.types.str;
              example = "https://auth.example.org/.well-known/openid-configuration";
            };
            name = lib.mkOption {
              type = lib.types.str;
              default = "Authelia";
              description = "Shown on the login button.";
            };
            clientId = lib.mkOption {
              type = lib.types.str;
              default = "open-webui";
            };
            clientSecretSecret = lib.mkOption {
              type = lib.types.str;
              default = "authelia-open-webui-client-secret";
              description = "Sops secret with the client secret (plain).";
            };
          };
        }
      );
    };

    stt = lib.mkOption {
      default = null;
      description = ''
        Speech-to-text for the microphone button: an OpenAI-compatible
        transcription endpoint (jupiter's Whisper through agentgateway). Like the
        providers, only read on the first start; afterwards Admin Panel →
        Settings → Audio.
      '';
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            url = lib.mkOption {
              type = lib.types.str;
              example = "https://gateway.example.org/whisper/v1";
            };
            keySecret = lib.mkOption { type = lib.types.str; };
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
      {
        assertion = !(lib.hasSuffix ":latest" cfg.image) && lib.hasInfix "@sha256:" cfg.image;
        message = "services.llm-chat.image must be pinned by tag and digest, never latest.";
      }
    ]
    ++
      map
        (image: {
          assertion = !(lib.hasSuffix ":latest" image) && lib.hasInfix "@sha256:" image;
          message = "services.llm-chat: ${image} must be pinned by tag and digest, never latest.";
        })
        (
          lib.optional cfg.webSearch.enable cfg.webSearch.image
          ++ lib.optional cfg.terminal.enable cfg.terminal.image
        );

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.open-webui = {
      inherit (cfg) image;
      ports = [ "${lib.optionalString (!cfg.openFirewall) "127.0.0.1:"}${toString cfg.port}:8080" ];
      volumes = [ "/var/lib/open-webui:/app/backend/data" ];
      networks = [ network ];
      environment = {
        WEBUI_URL = cfg.url;
        ENABLE_OLLAMA_API = "False";
        OPENAI_API_BASE_URLS = lib.concatMapStringsSep ";" (p: p.url) cfg.providers;
        ANONYMIZED_TELEMETRY = "False";
        DO_NOT_TRACK = "True";
        SCARF_NO_ANALYTICS = "True";
      }
      // lib.optionalAttrs (cfg.defaultModel != null) { DEFAULT_MODELS = cfg.defaultModel; }
      // lib.optionalAttrs (cfg.taskModel != null) { TASK_MODEL_EXTERNAL = cfg.taskModel; }
      // lib.optionalAttrs cfg.webSearch.enable {
        ENABLE_WEB_SEARCH = "True";
        WEB_SEARCH_ENGINE = "searxng";
        SEARXNG_QUERY_URL = "http://searxng:8080/search";
        WEB_SEARCH_RESULT_COUNT = toString cfg.webSearch.resultCount;
        WEB_SEARCH_CONCURRENT_REQUESTS = "10";
      }
      // lib.optionalAttrs (cfg.imageGeneration != null) {
        ENABLE_IMAGE_GENERATION = "True";
        IMAGE_GENERATION_ENGINE = "openai";
        IMAGES_OPENAI_API_BASE_URL = cfg.imageGeneration.url;
        IMAGE_GENERATION_MODEL = cfg.imageGeneration.model;
        IMAGE_SIZE = cfg.imageGeneration.size;
      }
      // lib.optionalAttrs (cfg.toolServers != [ ]) { TOOL_SERVER_CONNECTIONS = toolServerConnections; }
      // lib.optionalAttrs (cfg.stt != null) {
        AUDIO_STT_ENGINE = "openai";
        AUDIO_STT_OPENAI_API_BASE_URL = cfg.stt.url;
        AUDIO_STT_MODEL = "whisper-1";
      }
      // lib.optionalAttrs (cfg.oidc != null) {
        # Unlike the settings above, the login settings always come from here
        ENABLE_OAUTH_PERSISTENT_CONFIG = "False";
        ENABLE_OAUTH_SIGNUP = "True";
        OAUTH_MERGE_ACCOUNTS_BY_EMAIL = "True";
        OPENID_PROVIDER_URL = cfg.oidc.providerUrl;
        OAUTH_PROVIDER_NAME = cfg.oidc.name;
        OAUTH_CLIENT_ID = cfg.oidc.clientId;
        OAUTH_SCOPES = "openid email profile groups";
      };
      environmentFiles = [
        config.sops.templates."open-webui.env".path
      ]
      ++ lib.optional cfg.terminal.enable "${keysDir}/open-webui-terminal.env";
    };

    # SearXNG: reachable only as http://searxng:8080 from the chat's network
    virtualisation.oci-containers.containers.searxng = lib.mkIf cfg.webSearch.enable {
      inherit (cfg.webSearch) image;
      networks = [ network ];
      volumes = [ "${searxngSettings}:/etc/searxng/settings.yml:ro" ];
      # SEARXNG_SECRET, which replaces the default secret_key SearXNG refuses to start with
      environmentFiles = [ "${keysDir}/searxng.env" ];
    };

    # Open Terminal: reachable only as http://open-terminal:8000, with the generated key
    virtualisation.oci-containers.containers.open-terminal = lib.mkIf cfg.terminal.enable {
      inherit (cfg.terminal) image;
      networks = [ network ];
      # The models' files and installed packages survive restarts and upgrades
      volumes = [ "open-terminal-home:/home/user" ];
      environmentFiles = [ "${keysDir}/open-terminal.env" ];
      extraOptions = [
        "--memory=${cfg.terminal.memory}"
        "--cpus=${cfg.terminal.cpus}"
        "--pids-limit=1024"
      ];
    };

    systemd.services."podman-network-${network}" = {
      description = "podman network shared by the chat containers";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${podman} network create --ignore ${network}";
      };
    };
    # Name resolution between the containers: podman's DNS listens on the bridge
    networking.firewall.interfaces."podman+".allowedUDPPorts = [ 53 ];

    # Keys only the containers use among themselves: made once, kept in
    # ${keysDir} (root only), handed over as env files. Delete a file and
    # restart this unit to rotate.
    systemd.services.llm-chat-keys = {
      description = "generate the keys shared by the chat containers";
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.openssl ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "llm-chat-keys";
        StateDirectoryMode = "0700";
        UMask = "0077";
      };
      script = ''
        cd ${keysDir}
        [ -s searxng.env ] || echo "SEARXNG_SECRET=$(openssl rand -hex 32)" > searxng.env
        [ -s open-terminal.env ] || echo "OPEN_TERMINAL_API_KEY=$(openssl rand -hex 32)" > open-terminal.env
        key=$(sed -n 's/^OPEN_TERMINAL_API_KEY=//p' open-terminal.env)
        connections=${lib.escapeShellArg terminalConnections}
        echo "TERMINAL_SERVER_CONNECTIONS=''${connections//@KEY@/$key}" > open-webui-terminal.env
      '';
    };

    systemd.services."podman-searxng" = lib.mkIf cfg.webSearch.enable afterNeeds;
    systemd.services."podman-open-terminal" = lib.mkIf cfg.terminal.enable afterNeeds;

    systemd.services."podman-open-webui" = afterNeeds // {
      # Chats, users, settings and the embedding model cache. StateDirectory also
      # moves a /var/lib/private/open-webui left by nixpkgs' DynamicUser service
      # back to /var/lib/open-webui, so switching from it keeps the data.
      serviceConfig.StateDirectory = "open-webui";
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];

    # Declared here too (merges with any owner the host sets for other users of
    # the same key, e.g. opencode), so the placeholders below resolve.
    sops.secrets = lib.genAttrs (
      [ cfg.secretKeySecret ]
      ++ map (p: p.keySecret) cfg.providers
      ++ lib.optional (cfg.imageGeneration != null) cfg.imageGeneration.keySecret
      ++ lib.optional (cfg.oidc != null) cfg.oidc.clientSecretSecret
      ++ lib.optional (cfg.stt != null) cfg.stt.keySecret
    ) (_: { });

    # Keys go in through an env file rendered at activation, never in the store;
    # same order as OPENAI_API_BASE_URLS
    sops.templates."open-webui.env" = {
      content = ''
        WEBUI_SECRET_KEY=${ph.${cfg.secretKeySecret}}
        OPENAI_API_KEYS=${lib.concatMapStringsSep ";" (p: ph.${p.keySecret}) cfg.providers}
      ''
      + lib.optionalString (cfg.imageGeneration != null) ''
        IMAGES_OPENAI_API_KEY=${ph.${cfg.imageGeneration.keySecret}}
      ''
      + lib.optionalString (cfg.stt != null) ''
        AUDIO_STT_OPENAI_API_KEY=${ph.${cfg.stt.keySecret}}
      ''
      + lib.optionalString (cfg.oidc != null) ''
        OAUTH_CLIENT_SECRET=${ph.${cfg.oidc.clientSecretSecret}}
      '';
      restartUnits = [ "podman-open-webui.service" ];
    };
  };
}
