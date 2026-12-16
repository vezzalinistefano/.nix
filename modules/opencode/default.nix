# opencode, the terminal coding agent.
#
# Without `programs.opencode-agent.gateway`: it talks to DeepSeek, Venice and
# OpenRouter directly, with the keys sops puts in /run/secrets.
# With it: jupiter's agentgateway is a provider (`jupiter`), with every model as
# jupiter/<provider>/<model>, so requests are logged with their cost there
# (docs/wiki/jupiter-gateway.md). `only = true` leaves no other provider.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.opencode-agent;
  gw = cfg.gateway;

  # opencode finds a provider by its environment variable, so no key is written in its config.
  directKeys = {
    DEEPSEEK_API_KEY = "/run/secrets/deepseek-api-key";
    VENICE_API_KEY = "/run/secrets/venice-api-key";
    OPENROUTER_API_KEY = "/run/secrets/openrouter-api-key";
  };
  keys =
    lib.optionalAttrs (!(gw.enable && gw.only)) directKeys
    // lib.optionalAttrs gw.enable { AGENTGATEWAY_API_KEY = gw.keyFile; };

  # Only opencode sees the keys: they are read when it starts, not exported in every shell
  loadKeys = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (var: file: ''
      if [ -r ${file} ]; then export ${var}="$(cat ${file})"; fi
    '') keys
  );

  # agentgateway's catalog entry -> opencode's model entry (prices per million tokens)
  num = builtins.fromJSON;
  toModel =
    id: m:
    {
      name = m.name or id;
    }
    // lib.optionalAttrs (m ? rates && m.rates ? input && m.rates ? output) {
      cost = {
        input = num m.rates.input;
        output = num m.rates.output;
      }
      // lib.optionalAttrs (m.rates ? cacheRead) { cache_read = num m.rates.cacheRead; }
      // lib.optionalAttrs (m.rates ? cacheWrite) { cache_write = num m.rates.cacheWrite; };
    }
    // lib.optionalAttrs (m ? limits && m.limits ? context) {
      limit = {
        inherit (m.limits) context;
        output = m.limits.output or 16384;
      };
    };
  catalogModels = lib.concatMapAttrs (
    provider: p: lib.mapAttrs' (id: m: lib.nameValuePair "${provider}/${id}" (toModel id m)) p.models
  ) (lib.optionalAttrs (gw.catalog != null) (lib.importJSON gw.catalog).providers);

  gatewayConfig = pkgs.writeText "opencode-gateway.json" (
    builtins.toJSON (
      {
        "$schema" = "https://opencode.ai/config.json";
        provider.${gw.name} = {
          npm = "@ai-sdk/openai-compatible";
          name = "jupiter (agentgateway)";
          options = {
            baseURL = gw.url;
            apiKey = "{env:AGENTGATEWAY_API_KEY}";
          };
          models = catalogModels // gw.extraModels;
        };
      }
      // lib.optionalAttrs gw.only { enabled_providers = [ gw.name ]; }
      // lib.optionalAttrs (gw.model != null) {
        model = "${gw.name}/${gw.model}";
        small_model = "${gw.name}/${gw.model}";
      }
    )
  );
in
{
  options.programs.opencode-agent.gateway = {
    enable = lib.mkEnableOption "jupiter's agentgateway as an opencode provider";

    name = lib.mkOption {
      type = lib.types.str;
      default = "jupiter";
      description = "Provider name in opencode: models are <name>/<provider>/<model>.";
    };

    url = lib.mkOption {
      type = lib.types.str;
      default = "https://gateway.jupiter.vezzalini.org/v1";
      description = "The gateway's OpenAI-compatible base URL.";
    };

    keyFile = lib.mkOption {
      type = lib.types.str;
      default = "/run/secrets/agentgateway-client-key";
      description = "File with the gateway's client key, readable by the user (sops).";
    };

    only = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        The gateway is the only provider: the direct provider keys are not
        loaded and opencode's other providers are off. Leave it off on a laptop
        that must also work where jupiter is out of reach.
      '';
    };

    catalog = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = ../../pins/llm-catalog.json;
      description = ''
        Models to offer, in agentgateway's catalog format. opencode needs the
        list at build time, so it is the repo's copy, not the live one on
        jupiter: refresh with scripts/update-llm-catalog.py. A model not listed
        still works through the gateway, it is only missing from the picker.
      '';
    };

    extraModels = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
      example = {
        "local/qwen3-vl-4b".name = "Qwen3 VL 4B (jupiter)";
      };
      description = "Models the catalog file does not have (opencode's model format), as <provider>/<model>.";
    };

    model = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "venice/deepseek-v4-1-flash-1017-uncensored";
      description = "Default model (also for titles), as <provider>/<model>.";
    };
  };

  config.home.packages = [
    (pkgs.writeShellScriptBin "opencode" ''
      ${loadKeys}
      ${lib.optionalString gw.enable ''
        # Merged with ~/.config/opencode/opencode.json, which stays the user's own
        export OPENCODE_CONFIG=${gatewayConfig}
      ''}
      exec ${pkgs.opencode}/bin/opencode "$@"
    '')
  ];
}
