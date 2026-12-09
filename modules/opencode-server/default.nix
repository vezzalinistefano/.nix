# Always-on opencode server: `opencode serve --service` as a systemd user
# service, on a fixed port on localhost. It is the "background service" the
# opencode CLI looks for, so `opencode` in any shell on the host attaches to it,
# and the reverse proxy publishes its web UI (https://code.<domain>).
# Linux only; needs `users.users.<name>.linger = true` to start at boot.
#
# Access is by pairing: `opencode pair --url https://code.<domain>` on the host
# prints a one-time link (5 min) for a browser or the app; the API answers 401
# without it. See docs/wiki/jupiter-opencode.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.opencode-server;
in
{
  imports = [ ../opencode ];

  options.services.opencode-server = {
    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/run/secrets/rendered/opencode-server.env";
      description = ''
        File with OPENCODE_PASSWORD=<password>, the server password that terminal
        clients on other machines send (`opencode --server <url>`); browsers pair
        instead. Without it opencode generates one. Rendered by sops on the host.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 4096;
      description = "Port on 127.0.0.1 (the reverse proxy forwards to it).";
    };
  };

  config.systemd.user.services.opencode = {
    Unit = {
      Description = "opencode server (sessions and web UI)";
      # Same reasoning as herdr: a home-manager switch must not cut running
      # agent sessions. A new opencode takes over at the next reboot or with
      # `systemctl --user restart opencode`.
      X-RestartIfChanged = false;
    };
    Service = {
      # The wrapper from ../opencode, which loads the provider keys from sops
      ExecStart = "${config.home.profileDirectory}/bin/opencode serve --service --hostname 127.0.0.1 --port ${toString cfg.port}";
      WorkingDirectory = "%h";
      EnvironmentFile = lib.mkIf (cfg.environmentFile != null) cfg.environmentFile;
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
