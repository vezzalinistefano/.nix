# jupiter's home page at https://jupiter.vezzalini.org: every web UI on the
# host with an up/down check, the host's CPU, memory, disk and temperature, and
# what is left with each LLM provider.
#
# nixpkgs' Homepage (gethomepage.dev) and its NixOS module: tier 1 of
# docs/wiki/adding-software.md. It listens on 127.0.0.1; nginx publishes it on
# the bare domain (`hosts."@"`). Checks and widgets run server-side, against
# the services' local ports. See docs/wiki/jupiter-home.md.
#
# A new service: add it to `services` below (and its proxy host in default.nix).
# Every proxy host must have a tile linking to it: evaluation fails otherwise
# (the assertion at the bottom), so CI catches a forgotten one.
{
  config,
  lib,
  username,
  ...
}:
let
  domain = config.services.reverse-proxy.domain;
  port = 8082;
  local = p: "http://127.0.0.1:${toString p}";
  site = name: "https://${name}.${domain}";
  opencodePort = config.home-manager.users.${username}.services.opencode-server.port;
  creditsPort = config.services.ai-credits.port;
  # A media app: its page and an up/down check on its local port (modules/media-stack)
  app = a: {
    href = site a.host;
    description = a.text;
    inherit (a) icon;
    siteMonitor = local config.services.media-stack.ports.${a.host};
  };
  # The credits page's /balances, in its provider order (hosts/jupiter/default.nix)
  balance = i: name: {
    field = "providers.${toString i}.balances.0.amount";
    label = name;
    format = "float";
  };
in
{
  services.homepage-dashboard = {
    enable = true;
    listenPort = port;
    # Homepage refuses requests whose Host it does not know
    allowedHosts = "${domain},127.0.0.1:${toString port}";

    settings = {
      title = "jupiter";
      description = "home server";
      theme = "dark";
      color = "slate";
      headerStyle = "clean";
      hideVersion = true;
      layout = {
        AI = {
          style = "row";
          columns = 3;
        };
        Tools = {
          style = "row";
          columns = 3;
        };
        Media = {
          style = "row";
          columns = 4;
        };
        Health = {
          style = "row";
          columns = 3;
        };
      };
    };

    widgets = [
      {
        resources = {
          label = "jupiter";
          cpu = true;
          memory = true;
          cputemp = true;
          tempmin = 30;
          tempmax = 90;
          uptime = true;
          disk = "/";
          units = "metric";
        };
      }
      {
        resources = {
          label = "pool";
          disk = config.services.nas.poolPath;
          units = "metric";
        };
      }
      {
        datetime = {
          text_size = "md";
          format = {
            dateStyle = "long";
            timeStyle = "short";
            hour12 = false;
          };
        };
      }
    ];

    services = [
      {
        AI = [
          {
            Chat = {
              href = site "chat";
              description = "Open WebUI: DeepSeek, Venice, OpenRouter";
              icon = "open-webui.png";
              siteMonitor = local config.services.llm-chat.port;
            };
          }
          {
            Credits = {
              href = site "credits";
              description = "What is left with each provider";
              icon = "mdi-cash-multiple";
              siteMonitor = local creditsPort;
              widget = {
                type = "customapi";
                url = "${local creditsPort}/balances";
                refreshInterval = 600000; # 10 min: each refresh asks the providers
                mappings = [
                  (balance 0 "DeepSeek")
                  (balance 1 "Venice")
                  (balance 2 "OpenRouter")
                ];
              };
            };
          }
          {
            Gateway = {
              # The tile opens the admin UI; the API is a machine endpoint, named in
              # the description (which is what the assertion below looks for)
              href = site "gateway-ui";
              description = "gateway.${domain}: LLMs, MCP, Whisper behind one key";
              icon = "mdi-api";
              siteMonitor = "${local config.services.agentgateway.readinessPort}/healthz/ready";
            };
          }
          {
            "Local LLM" = {
              description = "Qwen3-VL-4B on the CPU, for private text";
              icon = "mdi-chip";
              siteMonitor = "${local config.services.local-llm.port}/health";
            };
          }
          {
            opencode = {
              href = site "code";
              description = "Coding agent sessions (pair the browser first)";
              icon = "mdi-code-braces";
              siteMonitor = local opencodePort;
            };
          }
        ];
      }
      {
        Tools = [
          {
            n8n = {
              href = site "n8n";
              description = "Workflow automation, with n8n Assistant";
              icon = "n8n.png";
              siteMonitor = local config.services.n8n-container.port;
            };
          }
          {
            Paperless = {
              href = site "paperless";
              description = "Documents, filed by the local LLM";
              icon = "paperless-ngx.png";
              siteMonitor = local config.services.paperless-stack.port;
            };
          }
          {
            "paperless-gpt" = {
              href = site "paperless-gpt";
              description = "Auto-filing queue, review and prompts";
              icon = "mdi-robot-outline";
              siteMonitor = local config.services.paperless-stack.gpt.port;
            };
          }
          {
            Authelia = {
              href = site "auth";
              description = "One login for everything here: passkeys, TOTP";
              icon = "authelia.png";
              siteMonitor = local config.services.authelia-sso.port;
            };
          }
          {
            Webmail = {
              href = site "webmail";
              description = "Home mailbox: Authelia codes, notifications";
              icon = "roundcube.png";
            };
          }
        ];
      }
      {
        Health = [
          {
            Grafana = {
              href = site "health";
              description = "Garmin, OMRON and TrainerDay on one timeline";
              icon = "grafana.png";
              siteMonitor = local config.services.health-hub.grafanaPort;
            };
          }
        ];
      }
      {
        Media = map (a: { ${a.name} = app a; }) [
          {
            name = "Jellyfin";
            host = "jellyfin";
            text = "Films and series, hardware transcoding";
            icon = "jellyfin.png";
          }
          {
            name = "Sonarr";
            host = "sonarr";
            text = "Series";
            icon = "sonarr.png";
          }
          {
            name = "Radarr";
            host = "radarr";
            text = "Films";
            icon = "radarr.png";
          }
          {
            name = "Bazarr";
            host = "bazarr";
            text = "Subtitles";
            icon = "bazarr.png";
          }
          {
            name = "Prowlarr";
            host = "prowlarr";
            text = "Indexers";
            icon = "prowlarr.png";
          }
          {
            name = "SABnzbd";
            host = "sabnzbd";
            text = "Usenet downloads";
            icon = "sabnzbd.png";
          }
          {
            name = "qBittorrent";
            host = "qbittorrent";
            text = "Torrents";
            icon = "qbittorrent.png";
          }
        ];
      }
    ];
  };

  services.reverse-proxy.hosts."@".upstream = local port;

  # Rule (AGENTS.md): every proxy host has a tile. Tiles link with `site name`;
  # a machine-only endpoint names its host in the description instead.
  assertions =
    let
      tiles = lib.concatMap (
        group: lib.concatMap (lib.concatMap lib.attrValues) (lib.attrValues group)
      ) config.services.homepage-dashboard.services;
      linked =
        name:
        lib.any (
          t: (t.href or "") == site name || lib.hasPrefix "${name}.${domain}" (t.description or "")
        ) tiles;
      missing = lib.filter (n: n != "@" && !linked n) (lib.attrNames config.services.reverse-proxy.hosts);
    in
    [
      {
        assertion = missing == [ ];
        message = "hosts/jupiter/homepage.nix: no home page tile for ${lib.concatStringsSep ", " missing}. Add one to services.homepage-dashboard.services.";
      }
    ];
}
