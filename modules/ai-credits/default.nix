# NixOS module: how much credit is left with each LLM provider, as a small web
# page (put it behind the reverse proxy), as JSON, and as an OpenAPI tool the
# chat models can call ("how much credit do I have left?").
#
#   imports = [ ../../modules/ai-credits ];
#   services.ai-credits = {
#     enable = true;
#     providers = [
#       { name = "DeepSeek"; kind = "deepseek"; keySecret = "deepseek-api-key"; }
#     ];
#   };
#   services.reverse-proxy.hosts.credits.upstream =
#     "http://127.0.0.1:${toString config.services.ai-credits.port}";
#
# Our own ~200-line Python script (./credits.py, standard library only) run by
# nixpkgs' python3: tier 1 of docs/wiki/adding-software.md. The keys are the
# sops secrets the chat already uses, handed to the service by systemd
# (LoadCredential); the page shows amounts only. See docs/wiki/jupiter-credits.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.ai-credits;
in
{
  options.services.ai-credits = {
    enable = lib.mkEnableOption "the LLM provider credits page";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8091;
      description = "Port on 127.0.0.1 (the reverse proxy forwards to it).";
    };

    providers = lib.mkOption {
      description = "Accounts to show, in page order.";
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption {
              type = lib.types.str;
              example = "DeepSeek";
              description = "Name shown on the page.";
            };
            kind = lib.mkOption {
              type = lib.types.enum [
                "deepseek"
                "venice"
                "openrouter"
              ];
              description = "Which balance API to ask (each provider has its own).";
            };
            keySecret = lib.mkOption {
              type = lib.types.str;
              example = "deepseek-api-key";
              description = ''
                Name of the sops secret holding the API key. For OpenRouter a
                normal key only reports its own spending: the account balance
                needs a management key.
              '';
            };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    # Merges with whatever owner the host sets for other users of the same key
    sops.secrets = lib.genAttrs (map (p: p.keySecret) cfg.providers) (_: { });

    systemd.services.ai-credits = {
      description = "LLM provider credits page";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      environment = {
        CREDITS_PORT = toString cfg.port;
        CREDITS_PROVIDERS = builtins.toJSON (
          map (p: {
            inherit (p) name kind;
            credential = p.keySecret;
          }) cfg.providers
        );
      };
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${./credits.py}";
        # systemd (root) reads the secrets and gives this service its own copies
        LoadCredential = map (p: "${p.keySecret}:${config.sops.secrets.${p.keySecret}.path}") (
          cfg.providers
        );
        Restart = "on-failure";
        RestartSec = 5;
        DynamicUser = true;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
        ];
      };
    };
  };
}
