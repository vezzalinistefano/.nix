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

    forwardAuth.upstream = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "http://127.0.0.1:9091";
      description = ''
        Authelia (modules/authelia sets this). When set, every host asks it first
        (nginx auth_request) unless the host sets forwardAuth.enable = false.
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
            streaming = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                For an API that streams tokens or thinks for minutes (an LLM
                gateway): pass each chunk on at once instead of buffering, and
                wait 10 minutes for the upstream instead of nginx's 60 seconds.
              '';
            };
            maxBodySize = lib.mkOption {
              type = lib.types.str;
              default = "100m";
              description = "client_max_body_size (uploads).";
            };
            forwardAuth = {
              enable = lib.mkOption {
                type = lib.types.bool;
                default = cfg.forwardAuth.upstream != null;
                defaultText = lib.literalExpression "forwardAuth.upstream != null";
                description = ''
                  Log in at Authelia before reaching the upstream. On by default, so a
                  new host is never left open by mistake; turn it off for apps that
                  log in through Authelia themselves (OIDC) and for Authelia itself.
                '';
              };
              bypassPaths = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                example = [
                  "webhook"
                  "api/v1"
                ];
                description = ''
                  First path segments served without Authelia (machine clients with
                  their own auth: webhooks, API keys, MCP tokens).
                '';
              };
              allowNetworks = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                example = [ "10.88.0.0/14" ];
                description = "Source networks let through without Authelia (e.g. this host's containers).";
              };
              skipWithAuthorizationHeader = lib.mkOption {
                type = lib.types.bool;
                default = false;
                description = ''
                  Requests that carry an Authorization header skip Authelia and are left
                  to the upstream, which must check it itself (opencode's server password).
                '';
              };
            };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = lib.mapAttrsToList (name: h: {
      assertion = !h.forwardAuth.enable || cfg.forwardAuth.upstream != null;
      message = "services.reverse-proxy.hosts.${name}.forwardAuth needs forwardAuth.upstream (modules/authelia).";
    }) cfg.hosts;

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
        let
          fa = h.forwardAuth;
          upstream = {
            proxyPass = h.upstream;
            proxyWebsockets = h.websockets;
          };
        in
        lib.nameValuePair (if name == "@" then cfg.domain else "${name}.${cfg.domain}") {
          useACMEHost = cfg.domain;
          forceSSL = true;
          http2 = true;
          extraConfig = ''
            client_max_body_size ${h.maxBodySize};
          ''
          + lib.optionalString h.streaming ''
            proxy_buffering off;
            proxy_read_timeout 600s;
            proxy_send_timeout 600s;
          '';
          locations = {
            "/" = upstream // {
              extraConfig = lib.optionalString fa.enable (
                lib.optionalString (fa.allowNetworks != [ ]) ''
                  # Either a listed network or an Authelia login
                  satisfy any;
                  ${lib.concatMapStrings (n: "allow ${n};\n") fa.allowNetworks}deny all;
                ''
                + ''
                  auth_request /internal/authelia/authz;
                  # Not logged in: Authelia answers 401 with the portal URL to go to
                  auth_request_set $redirection_url $upstream_http_location;
                  error_page 401 =302 $redirection_url;
                  # Who logged in, for upstreams that trust the proxy (Grafana's
                  # auth.proxy). Always set, so a client cannot send its own.
                  auth_request_set $authelia_user $upstream_http_remote_user;
                  auth_request_set $authelia_groups $upstream_http_remote_groups;
                  auth_request_set $authelia_name $upstream_http_remote_name;
                  auth_request_set $authelia_email $upstream_http_remote_email;
                  proxy_set_header Remote-User $authelia_user;
                  proxy_set_header Remote-Groups $authelia_groups;
                  proxy_set_header Remote-Name $authelia_name;
                  proxy_set_header Remote-Email $authelia_email;
                ''
              );
            };
          }
          // lib.optionalAttrs (fa.enable && fa.bypassPaths != [ ]) {
            # No login here, so no identity either: drop whatever the client sent
            "~ ^/(${lib.concatStringsSep "|" fa.bypassPaths})(/|$)" = upstream // {
              extraConfig = ''
                proxy_set_header Remote-User "";
                proxy_set_header Remote-Groups "";
                proxy_set_header Remote-Name "";
                proxy_set_header Remote-Email "";
              '';
            };
          }
          // lib.optionalAttrs fa.enable {
            # Asked by auth_request above; Authelia gets the original URL and method
            "/internal/authelia/authz".extraConfig = ''
              internal;
              ${lib.optionalString fa.skipWithAuthorizationHeader "if ($http_authorization) { return 200; }"}
              proxy_pass ${cfg.forwardAuth.upstream}/api/authz/auth-request;
              proxy_pass_request_body off;
              proxy_http_version 1.1;
              proxy_set_header Content-Length "";
              proxy_set_header Connection "";
              proxy_set_header X-Original-Method $request_method;
              proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
              proxy_set_header X-Forwarded-For $remote_addr;
            '';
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
