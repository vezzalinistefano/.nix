# Headless herdr server, always on: a systemd user service, so panes and agents
# keep running with nobody logged in. Linux only (needs systemd and, to start at
# boot, `users.users.<name>.linger = true` in the host config).
#
# Clients attach over SSH, the herdr binary here is the one ../herdr installs:
#   herdr machine add sv@jupiter.local --label jupiter   # once per client
#   herdr --remote sv@jupiter.local                       # or a one-off attach
# See docs/wiki/jupiter-herdr.md.
{
  inputs,
  pkgs,
  ...
}:
let
  herdr = inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.herdr;
in
{
  imports = [ ../herdr ];

  systemd.user.services.herdr = {
    Unit = {
      Description = "herdr server (persistent panes and agents)";
      # A home-manager switch (every auto-upgrade that touches this unit or bumps
      # herdr) must not restart it: that would kill every pane and agent. The
      # running server keeps its version; the new one takes over at the next
      # reboot or after `systemctl --user restart herdr`. Clients and servers of
      # different versions negotiate compatibility.
      X-RestartIfChanged = false;
    };
    Service = {
      ExecStart = "${herdr}/bin/herdr server";
      # Panes open a login zsh in $HOME, like an SSH session
      Environment = [ "SHELL=${pkgs.zsh}/bin/zsh" ];
      WorkingDirectory = "%h";
      # `herdr server stop` exits cleanly and stays stopped; a crash comes back
      Restart = "on-failure";
      RestartSec = 5;
      # Stopping the unit ends the server and every process in its panes
      KillMode = "control-group";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
