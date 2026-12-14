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
{
  config,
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
}
