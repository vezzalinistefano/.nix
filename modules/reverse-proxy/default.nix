# NixOS module: HTTPS reverse proxy for every web UI on the host, the Nix way:
# nginx virtual hosts <name>.<domain> plus one wildcard Let's Encrypt
# certificate (DNS-01 through Cloudflare), all declared here and renewed by
# systemd timers. Tier 1 of docs/wiki/adding-software.md (nixpkgs' nginx and
# security.acme, both cached).
#
#   imports = [ ../../modules/reverse-proxy ];
#   services.reverse-proxy = {
#     enable = true;
#     domain = "jupiter.example.org";
#     acmeEmail = "me@example.org";
#     hosts.chat.upstream = "http://127.0.0.1:8080";   # → https://chat.jupiter.example.org
#     hosts."@".upstream = "http://127.0.0.1:8082";    # → https://jupiter.example.org
#   };
#
# The Cloudflare API token (Edit zone DNS, limited to the zone) is a sops secret
# in the host's defaultSopsFile. See docs/wiki/jupiter-proxy.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.reverse-proxy;
in
{
  options.services.reverse-proxy = {
    enable = lib.mkEnableOption "nginx reverse proxy with a wildcard ACME certificate";

    domain = lib.mkOption {
      type = lib.types.str;
      example = "jupiter.example.org";
      description = "Base domain: the certificate covers it and *.<domain>; hosts are <name>.<domain>.";
    };

    acmeEmail = lib.mkOption {
      type = lib.types.str;
      description = "Let's Encrypt account e-mail.";
    };

    cloudflareTokenSecret = lib.mkOption {
      type = lib.types.str;
      default = "cloudflare-dns-api-token";
      description = "Sops secret with a Cloudflare API token allowed to edit the zone's DNS.";
    };

    dnsPropagationWait = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "60s";
      description = ''
        Skip lego's DNS propagation checks and wait this long after creating the
        challenge record instead. Needed on networks whose router intercepts all
        port-53 traffic: lego's checks then query the router instead of the
        authoritative nameservers and never see the record.
      '';
    };

    hosts = lib.mkOption {
      default = { };
      description = ''
        Virtual hosts: <name> becomes https://<name>.<domain>; the name "@" is the
        bare domain itself.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            upstream = lib.mkOption {
              type = lib.types.str;
              example = "http://127.0.0.1:8080";
              description = "Where requests go (a service listening on the host).";
            };
            websockets = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Pass websocket upgrades through (most web UIs need it).";
            };
            maxBodySize = lib.mkOption {
              type = lib.types.str;
              default = "100m";
              description = "client_max_body_size (uploads).";
            };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    security.acme = {
      acceptTerms = true;
      defaults.email = cfg.acmeEmail;
      certs.${cfg.domain} = {
        extraDomainNames = [ "*.${cfg.domain}" ];
        dnsProvider = "cloudflare";
        environmentFile = config.sops.templates."acme-cloudflare.env".path;
        group = config.services.nginx.group;
      }
      // lib.optionalAttrs (cfg.dnsPropagationWait != null) (
        let
          wait = [
            "--dns.propagation.wait"
            cfg.dnsPropagationWait
          ];
        in
        {
          extraLegoRunFlags = wait;
          extraLegoRenewFlags = wait;
        }
      );
    };

    sops.secrets.${cfg.cloudflareTokenSecret} = { };
    sops.templates."acme-cloudflare.env".content = ''
      CF_DNS_API_TOKEN=${config.sops.placeholder.${cfg.cloudflareTokenSecret}}
    '';

    services.nginx = {
      enable = true;
      recommendedProxySettings = true;
      recommendedTlsSettings = true;
      recommendedOptimisation = true;
      recommendedGzipSettings = true;

      virtualHosts = {
        # Anything not declared below (other names, bare IP): drop the connection
        "_" = {
          default = true;
          rejectSSL = true;
          locations."/".return = "444";
        };
      }
      // lib.mapAttrs' (
        name: h:
        lib.nameValuePair (if name == "@" then cfg.domain else "${name}.${cfg.domain}") {
          useACMEHost = cfg.domain;
          forceSSL = true;
          http2 = true;
          extraConfig = "client_max_body_size ${h.maxBodySize};";
          locations."/" = {
            proxyPass = h.upstream;
            proxyWebsockets = h.websockets;
          };
        }
      ) cfg.hosts;
    };

    networking.firewall.allowedTCPPorts = [
      80
      443
    ];
  };
}
