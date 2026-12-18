# callisto: ThinkPad T480 running NixOS with Hyprland. Installed and updated
# remotely from the Macs, see docs/wiki/nixos-host-setup.md.
{
  config,
  inputs,
  pkgs,
  username,
  ...
}:
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.nixos-hardware.nixosModules.lenovo-thinkpad-t480
    inputs.sops-nix.nixosModules.sops
    ../../modules/fingerprint
    ../../modules/yubikey/nixos.nix
    ./disko.nix
    ./hardware-configuration.nix
    ./theme.nix
  ];

  networking.hostName = "callisto";

  # Secrets live encrypted in secrets/callisto.yaml (who can read them: .sops.yaml).
  # callisto decrypts them with its SSH host key when the system is activated.
  sops = {
    defaultSopsFile = ../../secrets/callisto.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    gnupg.sshKeyPaths = [ ];
    secrets."${username}-password".neededForUsers = true;
    # API keys for opencode (modules/opencode), readable by the user only.
    # Set them with: scripts/set-secret.sh callisto <name>
    secrets."deepseek-api-key".owner = username;
    secrets."venice-api-key".owner = username;
    secrets."openrouter-api-key".owner = username;
    # jupiter's agentgateway key, for dictation (modules/dictate); the same
    # value as in secrets/jupiter.yaml, both set by scripts/authelia-secrets.sh
    secrets."agentgateway-client-key".owner = username;
    # Backup credentials (services.restic.backups), readable by root only
    secrets."restic-password".sopsFile = ../../secrets/restic.yaml;
    secrets."restic-env".sopsFile = ../../secrets/restic.yaml;
  };
  networking.networkmanager.enable = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  # Compressed swap in RAM; there is no swap partition
  zramSwap.enable = true;

  # Battery/power info on D-Bus for apps. throttled (from nixos-hardware's T480 module)
  # talks to upower and is in a crash loop without it.
  services.upower.enable = true;

  # Removable media: udiskie mounts it, Nautilus and GVfs browse it (smb, mtp, trash…)
  services.udisks2.enable = true;
  services.gvfs.enable = true;

  # ext4 on an SSD: trim weekly and drop /tmp at boot
  services.fstrim.enable = true;
  boot.tmp.cleanOnBoot = true;

  # Nightly encrypted backup of the home directory to Backblaze B2 (bucket "callisto",
  # region eu-central-003, one app key for it). Restic dedupes and encrypts client-side,
  # the passphrase and key come from secrets/restic.yaml. Retention stays above B2's
  # 30-day minimum before data can be deleted. Restore: see docs/wiki/nixos-host-setup.md
  services.restic.backups.b2 = {
    initialize = true;
    repository = "s3:https://s3.eu-central-003.backblazeb2.com/callisto";
    passwordFile = config.sops.secrets."restic-password".path;
    environmentFile = config.sops.secrets."restic-env".path;
    paths = [ config.users.users.${username}.home ];
    # Rebuildable or huge, and reproducible from the flake: not worth the upload
    exclude = [
      "/home/${username}/.cache"
      "/home/${username}/.local/share/Trash"
      "/home/${username}/.local/share/containers"
      "/home/${username}/.direnv"
      "/home/${username}/.mozilla/firefox/*/cache2"
      "/home/${username}/.config/BraveSoftware/*/Cache"
      "/home/${username}/.local/share/Steam"
      "**/node_modules"
      "**/target"
      "**/.direnv"
      "**/result"
      "**/result-*"
    ];
    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "1h";
      Persistent = true;
    };
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 5"
      "--keep-monthly 12"
    ];
  };

  time.timeZone = "Europe/Rome";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "it";

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # Lets `nrs callisto` copy the closure in and build it here as this user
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
      "video"
    ];
    shell = pkgs.zsh;
    # Password given to the account when it is first created (a reinstall); afterwards
    # `passwd` changes it. Set the stored one with scripts/set-user-password.sh
    hashedPasswordFile = config.sops.secrets."${username}-password".path;
    # Machines allowed to log in and deploy (one entry per client device)
    openssh.authorizedKeys.keys = [
      # SWS000135
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG1Pp4h+E9om/+f2f9iFksK+KVFWnX4RVyLkr6OUHEbY"
    ];
  };
  programs.zsh.enable = true;

  # Key-only SSH, limited to the one user; this is how the Macs deploy
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [ username ];
    };
  };

  # Announces callisto.local on the LAN, so no fixed IP is needed
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    settings.publish = {
      disable-publishing = false;
      publish-addresses = true;
    };
  };

  # Tailscale client: reaches jupiter's LAN address (and so every
  # *.jupiter.vezzalini.org name and `ssh sv@jupiter.vezzalini.org`) from any
  # network through the route jupiter advertises. docs/wiki/jupiter-remote-access.md
  # One-time: `sudo tailscale login`.
  services.tailscale = {
    enable = true;
    openFirewall = true;
    # Loose reverse-path filtering, needed to accept subnet routes
    useRoutingFeatures = "client";
    extraSetFlags = [
      "--accept-routes"
      # No MagicDNS: callisto has no systemd-resolved, and tailscaled would fight
      # NetworkManager over /etc/resolv.conf. jupiter's names come from networking.hosts below.
      "--accept-dns=false"
    ];
  };

  # jupiter's names in /etc/hosts, so they resolve on any network: some DNS
  # servers (hotels, offices, some routers) drop answers pointing to private
  # addresses (DNS rebinding protection), which would break them away from home.
  # The list is jupiter's own nginx hosts, so a new service is added here by itself.
  networking.hosts =
    let
      proxy = inputs.self.nixosConfigurations.jupiter.config.services.reverse-proxy;
    in
    {
      "192.168.8.182" = map (name: if name == "@" then proxy.domain else "${name}.${proxy.domain}") (
        builtins.attrNames proxy.hosts
      );
    };

  # Desktop: Hyprland here, its configuration in modules/hyprland (home-manager)
  programs.hyprland.enable = true;

  # The disk passphrase is the login: boot straight into Hyprland as the user.
  # Logging out lands on a text greeter.
  services.greetd = {
    enable = true;
    settings = {
      initial_session = {
        command = "${config.programs.hyprland.package}/bin/start-hyprland";
        user = username;
      };
      default_session.command = "${pkgs.tuigreet}/bin/tuigreet --time --cmd ${config.programs.hyprland.package}/bin/start-hyprland";
    };
  };

  # Plugged in, closing the lid does not suspend: the laptop stays reachable over SSH and
  # keeps driving an external monitor. On battery the lid still suspends it.
  services.logind.settings.Login = {
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };

  # Power: balanced/power-saver/performance profiles (`powerprofilesctl`) and Intel thermal control
  services.power-profiles-daemon.enable = true;
  services.thermald.enable = true;

  # Lets GTK apps and browsers read the dark-mode preference and open GTK file dialogs
  programs.dconf.enable = true;
  xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-gtk ];

  # Password store for apps (Secret Service): browsers and other apps keep sign-ins here.
  # With auto-login nothing unlocks it at boot: give the keyring an empty password
  # when it first asks, the disk encryption already protects it.
  services.gnome.gnome-keyring.enable = true;

  # Lets hyprlock (modules/hyprlock) check the password
  security.pam.services.hyprlock = { };

  # Fingerprint for sudo, polkit prompts, TTY logins and the lock screen. The chip is a
  # Synaptics 06cb:009a, which libfprint cannot drive, hence the driver flake; passwords
  # still work everywhere, and `enable = false` takes it all back out. See
  # modules/fingerprint and docs/wiki/nixos-host-setup.md
  services.fingerprint-auth.enable = true;
  # python-validity until a fingerprint is enrolled: the libfprint-tod backend needs the
  # calib-data.bin that only enrollment produces (see the wiki page).

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  hardware.bluetooth.enable = true;
  # No automatic upgrades: the timer is off, and a weekly notification reminds to update
  # (modules/update-reminder). autoUpgrade stays enabled only for its service,
  # nixos-upgrade, which builds `main` from GitHub and switches to it: `nsync` runs it,
  # or here `sudo systemctl start nixos-upgrade`.
  system.autoUpgrade = {
    enable = true;
    flake = "github:vezzalinistefano/.nix/main#${config.networking.hostName}";
    operation = "switch";
    allowReboot = false;
  };
  systemd.timers.nixos-upgrade.enable = false;

  # Firmware updates: `fwupdmgr refresh && fwupdmgr update`
  services.fwupd.enable = true;

  # Say it out loud when an upgrade fails, instead of leaving it in the journal
  systemd.services.nixos-upgrade.onFailure = [ "nixos-upgrade-failed.service" ];
  systemd.services.nixos-upgrade-failed = {
    description = "Report a failed nixos-upgrade";
    serviceConfig.Type = "oneshot";
    script = ''
      msg="nixos-upgrade failed on $(hostname): journalctl -u nixos-upgrade"
      ${pkgs.util-linux}/bin/wall "$msg" || true
      bus=/run/user/$(id -u ${username})/bus
      ${pkgs.util-linux}/bin/runuser -u ${username} -- \
        env DBUS_SESSION_BUS_ADDRESS=unix:path="$bus" \
        ${pkgs.libnotify}/bin/notify-send "NixOS upgrade failed" "journalctl -u nixos-upgrade" || true
    '';
  };

  fonts.packages = with pkgs; [
    jetbrains-mono
    inter
    ibm-plex
    noto-fonts
    noto-fonts-color-emoji
  ];

  environment.systemPackages = with pkgs; [
    neovim
    git
  ];
  environment.variables.EDITOR = "nvim";

  system.stateVersion = "26.05";

  # opencode: jupiter's gateway as a provider (logged there with its cost). Not
  # the only one: away from home without Tailscale the direct keys still work.
  home-manager.users.${username}.programs.opencode-agent.gateway.enable = true;
}
