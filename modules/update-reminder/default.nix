# Weekly "remember to update" notification, every Monday at 10:00. No machine updates
# itself: what runs changes only when you say so (`drs` on a Mac, `nsync` for the NixOS
# hosts). A machine asleep or off at that time shows it when it wakes up or boots.
# Imported by home/darwin and home/linux (jupiter has no screen: `nsync` covers it).
{
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  title = "Nix: remember to update";
  body =
    if isDarwin then
      "This Mac: git pull in ~/.nix, then drs. jupiter and callisto: nsync."
    else
      "git pull in ~/.nix, then nsync (jupiter and callisto).";
in
{
  # macOS: a launchd agent in the user session, so the notification reaches the screen
  launchd.agents.update-reminder = lib.mkIf isDarwin {
    enable = true;
    config = {
      ProgramArguments = [
        "/usr/bin/osascript"
        "-e"
        ''display notification "${body}" with title "${title}"''
      ];
      StartCalendarInterval = [
        {
          Weekday = 1;
          Hour = 10;
          Minute = 0;
        }
      ];
    };
  };

  # Linux desktop: a systemd user timer, shown by the notification daemon (mako)
  systemd.user = lib.mkIf (!isDarwin) {
    services.update-reminder = {
      Unit.Description = "Weekly reminder to update the Nix hosts";
      Service = {
        Type = "oneshot";
        ExecStart = "${pkgs.libnotify}/bin/notify-send --urgency=normal ${lib.escapeShellArg title} ${lib.escapeShellArg body}";
      };
    };
    timers.update-reminder = {
      Unit.Description = "Weekly reminder to update the Nix hosts";
      Timer = {
        OnCalendar = "Mon 10:00";
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
