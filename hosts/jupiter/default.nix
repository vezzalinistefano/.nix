# jupiter: x86_64 physical server (Giga-byte board, Ryzen 5 2600, 15 GiB RAM)
# that used to run Proxmox 9 on the NVMe (hostname `solaris`, 192.168.1.35).
# Headless: SSH and avahi, no desktop; upgraded with `nsync`. Also the home NAS and
# media server (modules/nas, modules/media-stack). Installed with nixos-anywhere, see
# docs/wiki/jupiter-setup.md; upkeep in docs/wiki/jupiter-maintenance.md.
{
  config,
  inputs,
  pkgs,
  username,
  ...
}:
let
  media = name: "http://127.0.0.1:${toString config.services.media-stack.ports.${name}}";
in
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.sops-nix.nixosModules.sops
    ./disko.nix
    ./hardware-configuration.nix
    # The home page at https://jupiter.vezzalini.org
    ./homepage.nix
    ../../modules/ai-credits
    ../../modules/agentgateway
    ../../modules/authelia
    ../../modules/health-hub
    ../../modules/home-mail
    ../../modules/llm-chat
    ../../modules/local-llm
    ../../modules/media-stack
    ../../modules/n8n
    ../../modules/nas
    ../../modules/paperless
    ../../modules/reverse-proxy
    ../../modules/whisper-server
  ];

  networking.hostName = "jupiter";

  # Secrets live encrypted in secrets/jupiter.yaml (who can read them: .sops.yaml).
  # jupiter decrypts them with its SSH host key when the system is activated.
  sops = {
    defaultSopsFile = ../../secrets/jupiter.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    gnupg.sshKeyPaths = [ ];
    # API keys for opencode (modules/opencode), readable by the user only.
    # Set them with: scripts/set-secret.sh jupiter <name>
    secrets."deepseek-api-key".owner = username;
    secrets."venice-api-key".owner = username;
    secrets."openrouter-api-key".owner = username;
    # opencode server password, for terminal clients on other machines
    # (modules/opencode-server, docs/wiki/jupiter-opencode.md)
    secrets."opencode-server-password" = { };
    templates."opencode-server.env" = {
      owner = username;
      content = "OPENCODE_PASSWORD=${config.sops.placeholder."opencode-server-password"}\n";
    };
  };
  home-manager.users.${username} = {
    services.opencode-server.environmentFile = config.sops.templates."opencode-server.env".path;
    # opencode's only provider is the gateway, straight on localhost: every
    # request is logged there with its cost (docs/wiki/jupiter-gateway.md)
    programs.opencode-agent.gateway = {
      enable = true;
      only = true;
      url = "http://127.0.0.1:${toString config.services.agentgateway.port}/v1";
      model = "venice/deepseek-v4-1-flash-1017-uncensored";
      # Not in pins/llm-catalog.json: DeepSeek's come with agentgateway, the local one is ours
      extraModels = {
        "deepseek/deepseek-flash".name = "DeepSeek V4.1 Flash";
        "deepseek/deepseek-v4-pro".name = "DeepSeek V4 Pro";
        "local/qwen3-vl-4b".name = "Qwen3 VL 4B (jupiter, private)";
      };
    };
  };
  # The gateway's client key, for opencode above (the gateway and the chat get
  # it through sops templates, whoever owns the file)
  sops.secrets."agentgateway-client-key".owner = username;

  # HTTPS for every web UI: <name>.jupiter.vezzalini.org, nginx + one wildcard
  # Let's Encrypt certificate via Cloudflare DNS-01, all declared here
  # (modules/reverse-proxy, docs/wiki/jupiter-proxy.md)
  services.reverse-proxy = {
    enable = true;
    domain = "jupiter.vezzalini.org";
    acmeEmail = "ste.vezzalini@gmail.com";
    # The LAN router answers every port-53 query itself (even ones sent to
    # Cloudflare's nameservers) and returns SERVFAIL for the challenge record,
    # so lego's propagation check never passes: wait instead (Let's Encrypt
    # validates from the internet, unaffected).
    dnsPropagationWait = "60s";
    # Every host below asks Authelia first (services.authelia-sso) unless it
    # says otherwise in forwardAuth
    hosts.chat = {
      upstream = "http://127.0.0.1:${toString config.services.llm-chat.port}";
      # Open WebUI logs in through Authelia itself (OIDC, services.llm-chat.oidc)
      forwardAuth.enable = false;
    };
    # n8n workflow automation (modules/n8n, docs/wiki/jupiter-n8n.md)
    hosts.n8n = {
      upstream = "http://127.0.0.1:${toString config.services.n8n-container.port}";
      # Callers with n8n's own auth or none by design: webhooks and forms,
      # the public API (API key) and the MCP server (token)
      forwardAuth.bypassPaths = [
        "webhook"
        "webhook-test"
        "webhook-waiting"
        "form"
        "form-test"
        "form-waiting"
        "api/v1"
        "mcp-server"
      ];
    };
    # Credit left with each provider (modules/ai-credits, docs/wiki/jupiter-credits.md)
    hosts.credits = {
      upstream = "http://127.0.0.1:${toString config.services.ai-credits.port}";
      # Open WebUI's backend calls it as a tool from its container (podman's
      # address pools), with no login of its own
      forwardAuth.allowNetworks = [ "10.88.0.0/14" ];
    };
    # opencode's web UI (modules/opencode-server, docs/wiki/jupiter-opencode.md)
    hosts.code = {
      upstream = "http://127.0.0.1:${
        toString config.home-manager.users.${username}.services.opencode-server.port
      }";
      # `opencode --server` clients send OPENCODE_PASSWORD; opencode checks it
      forwardAuth.skipWithAuthorizationHeader = true;
    };
    # agentgateway checks its own key on every request
    hosts.gateway = {
      upstream = "http://127.0.0.1:${toString config.services.agentgateway.port}";
      forwardAuth.enable = false;
      # Token streams, and a CPU model that can think for minutes
      streaming = true;
    };
    # agentgateway's admin UI (config, request log, playground): Authelia only.
    # It shows the provider keys' config, so never turn forwardAuth off here.
    hosts.gateway-ui.upstream = "http://127.0.0.1:${toString config.services.agentgateway.adminPort}";
    # paperless logs in through Authelia itself (OIDC); its mobile app and the
    # API use paperless tokens
    hosts.paperless = {
      upstream = "http://127.0.0.1:${toString config.services.paperless-stack.port}";
      forwardAuth.enable = false;
    };
    # paperless-gpt has no auth of its own: Authelia only
    hosts.paperless-gpt.upstream = "http://127.0.0.1:${toString config.services.paperless-stack.gpt.port}";
    # Health dashboard: Grafana over Garmin + OMRON + TrainerDay (modules/health-hub)
    hosts.health.upstream = "http://127.0.0.1:${toString config.services.health-hub.grafanaPort}";
    # Media server and downloaders (modules/media-stack, docs/wiki/jupiter-media.md)
    # Jellyfin keeps its own login: its TV and phone apps cannot pass Authelia
    hosts.jellyfin = {
      upstream = media "jellyfin";
      forwardAuth.enable = false;
    };
    hosts.sonarr.upstream = media "sonarr";
    hosts.radarr.upstream = media "radarr";
    hosts.prowlarr.upstream = media "prowlarr";
    hosts.bazarr.upstream = media "bazarr";
    hosts.qbittorrent.upstream = media "qbittorrent";
    hosts.sabnzbd.upstream = media "sabnzbd";
  };

  # NAS: mixed disks in one mergerfs pool at /data, Samba share `data`, SnapRAID
  # once a parity disk is listed (modules/nas, docs/wiki/jupiter-nas.md).
  # A new disk: format it ext4 (see the wiki), add its by-id partition here.
  services.nas = {
    enable = true;
    users = [ username ];
    dataDisks = {
      # disk1: the 4 TB Seagate from solaris, once moved (its data stays as is)
      # Seagate Barracuda 1 TB (ST1000DM003), SATA
      disk2 = "/dev/disk/by-id/ata-ST1000DM003-1ER162_W4Y3S8GF-part1";
    };
    # The biggest disk to come becomes parity (>= the biggest data disk)
    parityDisks = { };
    # Samsung 860 EVO 500 GB, once it is detected again: downloads in progress
    # fastDisk = "/dev/disk/by-id/ata-Samsung_SSD_860_EVO_500GB_<serial>-part1";
  };

  # Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, qBittorrent, SABnzbd on the pool
  # (modules/media-stack, docs/wiki/jupiter-media.md)
  services.media-stack.enable = true;

  # One health database from TrainerDay (via intervals.icu), OMRON connect and
  # Garmin Connect, Grafana at https://health.jupiter.vezzalini.org; the 07:00
  # Telegram brief is the n8n workflow "Health brief" (docs/wiki/jupiter-health.md)
  services.health-hub = {
    enable = true;
    url = "https://health.${config.services.reverse-proxy.domain}";
    # No second login: Grafana takes the user from Authelia (the proxy host below)
    proxyLogin = true;
  };

  # One login for all of the above at https://auth.jupiter.vezzalini.org:
  # password plus passkey (YubiKey) or TOTP (modules/authelia, docs/wiki/jupiter-auth.md)
  services.authelia-sso = {
    enable = true;
    users.${username} = {
      displayName = "Stefano";
      # The house's own mailbox (services.home-mail below): codes never leave jupiter
      email = "${username}@${config.services.home-mail.domain}";
    };
    # One-time codes by e-mail, through the local mail server (STARTTLS on
    # 127.0.0.1, checked against the wildcard certificate)
    smtp = {
      sender = "Authelia <authelia@${config.services.home-mail.domain}>";
      tlsServerName = config.services.home-mail.hostname;
    };
    oidcClients.open-webui.redirectUris = [
      "${config.services.llm-chat.url}/oauth/oidc/callback"
    ];
    oidcClients.paperless.redirectUris = [
      "${config.services.paperless-stack.url}/accounts/oidc/authelia/login/callback/"
    ];
  };

  # Mail for the house only: sv@jupiter.vezzalini.org, read over IMAPS at
  # mail.jupiter.vezzalini.org:993; nothing in or out of the internet
  # (modules/home-mail, docs/wiki/jupiter-mail.md)
  services.home-mail = {
    enable = true;
    accounts = [ username ];
  };

  # One entry point for agents: LLM providers, MCP servers and local models
  # behind one key, at https://gateway.jupiter.vezzalini.org
  # (modules/agentgateway, docs/wiki/jupiter-gateway.md)
  services.agentgateway = {
    enable = true;
    # Venice's and OpenRouter's models with their prices, so every request has a
    # cost. DeepSeek's are built in. This file seeds /var/lib/llm-catalog; the
    # n8n workflow "LLM catalog" rewrites it there every day (n8n runs as uid 1000).
    modelCatalog = ../../pins/llm-catalog.json;
    catalogOwner = "1000";
    providers = [
      # On jupiter's CPU: for anything private (documents, dictation)
      {
        name = "local";
        url = "http://127.0.0.1:${toString config.services.local-llm.port}/v1";
        # Free, and listed in /v1/models
        prices."qwen3-vl-4b" = {
          input = "0";
          output = "0";
        };
      }
      {
        name = "deepseek";
        url = "https://api.deepseek.com/v1";
        keySecret = "deepseek-api-key";
      }
      {
        name = "venice";
        url = "https://api.venice.ai/api/v1";
        keySecret = "venice-api-key";
      }
      {
        name = "openrouter";
        url = "https://openrouter.ai/api/v1";
        keySecret = "openrouter-api-key";
      }
    ];
    mcpServers = [
      {
        name = "n8n";
        url = "http://127.0.0.1:${toString config.services.n8n-container.port}/mcp-server/http";
        # n8n → Settings → MCP access → access token
        tokenSecret = "n8n-mcp-token";
      }
      {
        name = "credits";
        url = "http://127.0.0.1:${toString config.services.ai-credits.port}";
        openapi = true;
      }
    ];
    routes = [
      {
        pathPrefix = "/whisper/";
        upstream = "127.0.0.1:${toString config.services.whisper-server.port}";
      }
    ];
  };

  # Local speech-to-text on the CPU, for dictation and the chat's microphone
  # (modules/whisper-server, docs/wiki/jupiter-dictation.md)
  services.whisper-server.enable = true;

  # A small LLM on the CPU, so private text never leaves jupiter: it files the
  # paperless documents and tidies dictation (modules/local-llm,
  # docs/wiki/jupiter-local-llm.md)
  services.local-llm.enable = true;

  # Documents: paperless-ngx, filed by an LLM (paperless-gpt), at
  # https://paperless.jupiter.vezzalini.org (modules/paperless, docs/wiki/jupiter-paperless.md)
  services.paperless-stack = {
    enable = true;
    url = "https://paperless.${config.services.reverse-proxy.domain}";
    oidc.issuer = "https://auth.${config.services.reverse-proxy.domain}";
    # Local only: medical and other private documents never leave jupiter
    gpt.model = "local/qwen3-vl-4b";
  };

  # n8n at https://n8n.jupiter.vezzalini.org (container, modules/n8n)
  services.n8n-container = {
    enable = true;
    url = "https://n8n.${config.services.reverse-proxy.domain}";
    # No second login: whoever passed Authelia is n8n's owner (the proxy host above)
    proxyLogin = true;
    # n8n Assistant's code sandbox (privileged runner, see the module)
    sandbox.enable = true;
    # n8n Assistant's default model: DeepSeek V4.1 Flash on Venice
    assistant = {
      url = "https://api.venice.ai/api/v1";
      model = "deepseek-v4-1-flash";
      keySecret = "venice-api-key";
    };
    # Where the "LLM catalog" workflow writes agentgateway's models and prices
    fileDirs.llm-catalog = config.services.agentgateway.catalogDir;
    # Web search for n8n Assistant: the chat's SearXNG, on its network
    extraNetworks = [ "llm-chat" ];
    searxngUrl = "http://searxng:8080";
  };
  systemd.services."podman-n8n" = {
    requires = [ "podman-network-llm-chat.service" ];
    after = [ "podman-network-llm-chat.service" ];
  };

  # Browser chat with the providers above, at https://chat.jupiter.vezzalini.org
  # (modules/llm-chat, docs/wiki/jupiter-chat.md)
  services.llm-chat = {
    enable = true;
    url = "https://chat.${config.services.reverse-proxy.domain}";
    # Only through the proxy: the container listens on 127.0.0.1:8080
    openFirewall = false;
    # Venice's own default model (trait `default` in https://api.venice.ai/api/v1/models),
    # under the name the gateway gives it: <provider>/<model>
    defaultModel = "venice/deepseek-v4-1-flash-1017-uncensored";
    # Titles, tags and search queries: the same cheap model, whatever the chat uses
    taskModel = "venice/deepseek-v4-1-flash-1017-uncensored";
    # The models can search the web (SearXNG) and run code in a sandbox (Open Terminal)
    webSearch.enable = true;
    terminal.enable = true;
    # Venice's default image model (trait `default` in /models?type=image)
    imageGeneration = {
      url = "https://api.venice.ai/api/v1";
      keySecret = "venice-api-key";
      model = "venice-sd35";
    };
    # Log in with Authelia (the account with the same e-mail is taken over)
    oidc.providerUrl = "https://auth.${config.services.reverse-proxy.domain}/.well-known/openid-configuration";
    # The microphone button transcribes on jupiter (Whisper via agentgateway)
    stt = {
      url = "https://gateway.${config.services.reverse-proxy.domain}/whisper/v1";
      keySecret = "agentgateway-client-key";
    };
    # "How much credit do I have left?" in any chat
    toolServers = [
      {
        url = "https://credits.${config.services.reverse-proxy.domain}";
        name = "Provider credits";
        description = "Remaining credit with DeepSeek, Venice and OpenRouter";
      }
    ];
    # One provider: agentgateway, which holds the real provider keys, serves every
    # model as <provider>/<model> and logs what each request cost
    # (docs/wiki/jupiter-gateway.md)
    providers = [
      {
        url = "https://gateway.${config.services.reverse-proxy.domain}/v1";
        keySecret = "agentgateway-client-key";
      }
    ];
  };

  # https://credits.jupiter.vezzalini.org: what is left with each provider, with
  # the keys above. OpenRouter only shows the account balance to a management
  # key: point its keySecret at one to see it (docs/wiki/jupiter-credits.md).
  services.ai-credits = {
    enable = true;
    providers = [
      {
        name = "DeepSeek";
        kind = "deepseek";
        keySecret = "deepseek-api-key";
      }
      {
        name = "Venice";
        kind = "venice";
        # The balance needs an Admin key (an inference key gets HTTP 401). It can
        # manage the account's keys, so only this service gets it.
        keySecret = "venice-admin-api-key";
      }
      {
        name = "OpenRouter";
        kind = "openrouter";
        keySecret = "openrouter-api-key";
      }
    ];
  };

  # The machine boots in UEFI mode, so systemd-boot on the ESP from disko.nix.
  # (Its Windows disk has its own ESP; firmware entries survive untouched.)
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  # Server: no swap partition and no disk passphrase, so a reboot needs nothing
  # typed on a keyboard. See ./disko.nix for what to change to add LUKS.
  zramSwap.enable = true;
  boot.tmp.cleanOnBoot = true;
  services.fstrim.enable = true;

  # Wired DHCP or Wi-Fi (on the console: `nmtui`)
  networking.networkmanager.enable = true;

  # Announces jupiter.local on the LAN (`nrs`/`nsync` use jupiter.vezzalini.org instead).
  # A DHCP reservation in the router is still worth it.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    settings.publish = {
      disable-publishing = false;
      publish-addresses = true;
    };
  };

  # Remote access through Tailscale (docs/wiki/jupiter-remote-access.md). jupiter
  # advertises its own LAN address as a /32 route, so the existing names
  # (*.jupiter.vezzalini.org → 192.168.8.182 in public DNS), the certificate and
  # SSH work unchanged from any device on the tailnet, at home or away. Nothing
  # is opened on the router. One-time: `sudo tailscale login`, then approve the
  # route and disable key expiry for jupiter in the admin console.
  services.tailscale = {
    enable = true;
    openFirewall = true;
    # IP forwarding, so tailscaled does not warn about the advertised route
    useRoutingFeatures = "server";
    extraSetFlags = [
      "--advertise-routes=192.168.8.182/32"
      # jupiter needs no tailnet names; keep its DNS as the LAN gives it
      "--accept-dns=false"
    ];
  };

  time.timeZone = "Europe/Rome";
  # Containers start in UTC; give every podman container the host's zone, so code
  # run by the chat models (Open Terminal) and n8n's sandbox sees local time
  virtualisation.containers.containersConf.settings.containers.tz = "local";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "it";

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # Lets `nrs jupiter` copy the closure in and build it here as this user
  nix.settings.trusted-users = [ username ];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 7d";
  };
  nix.optimise.automatic = true;

  nixpkgs.config.allowUnfree = true;

  users.users.${username} = {
    isNormalUser = true;
    description = username;
    extraGroups = [
      "wheel"
      "networkmanager"
    ];
    shell = pkgs.zsh;
    # Start the user's systemd services at boot, not at first login, and keep
    # them after logout: the herdr server (modules/herdr-server) lives there.
    linger = true;
    # `passwd` on the machine: the hash stays in /etc/shadow, never in the repo
    # (jupiter has no sops yet, so there is nowhere to put a hashedPasswordFile).
    # SSH stays key-only; the password is only for sudo and the physical console.
    # Machines allowed to log in and deploy (one entry per client device)
    openssh.authorizedKeys.keys = [
      # SWS000135
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG1Pp4h+E9om/+f2f9iFksK+KVFWnX4RVyLkr6OUHEbY"
      # callisto (this machine, for nrs/nixos-anywhere from here)
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK7L0TDuzEqJew/LHoD1qFaFwiS/yUsjxy5gmj+DLDUi sv@callisto"
    ];
  };
  programs.zsh.enable = true;

  # sudo asks for the password of `sv` (set with `passwd`, kept in /etc/shadow).
  # It is the same password that a reboot-free deploy needs, so a stolen session
  # or a compromised script cannot become root on its own.
  security.sudo.wheelNeedsPassword = true;

  # Key-only SSH, limited to the one user; this is how the Macs deploy
  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [ username ];
    };
  };

  # No automatic upgrades, like callisto: the timer is off. autoUpgrade stays enabled
  # only for its service, nixos-upgrade, which builds `main` from GitHub and switches
  # to it: `nsync` runs it, or here `sudo systemctl start nixos-upgrade`. Never reboots.
  system.autoUpgrade = {
    enable = true;
    flake = "github:vezzalinistefano/.nix/main#${config.networking.hostName}";
    operation = "switch";
    allowReboot = false;
  };
  systemd.timers.nixos-upgrade.enable = false;

  # Firmware updates: `fwupdmgr refresh && fwupdmgr update`
  services.fwupd.enable = true;

  # Disk health: smartd watches every disk (NVMe and the NAS disks, self-tests
  # set in modules/nas) and logs failures to the journal; scripts/server-health.sh
  # reads them. By hand: `sudo smartctl -a /dev/nvme0n1`
  services.smartd.enable = true;

  environment.systemPackages = with pkgs; [
    neovim
    git
    smartmontools
  ];
  environment.variables.EDITOR = "nvim";

  system.stateVersion = "26.05";
}
