# Keeps a Mac in step with `release`, like system.autoUpgrade does on the NixOS hosts, for
# edits made somewhere else (callisto, GitHub). nix-darwin has no autoUpgrade, so a launchd
# daemon does it: once a day it fast-forwards the local clone to `release` and rebuilds.
#
# The clone is also where you edit, so it never touches work in progress: it skips the run
# when tracked files have changes, when another branch is checked out, or when local `main`
# has commits `release` does not (not pushed yet, or CI still running). Untracked files are
# ignored, as the flake does not see them either. Log: /var/log/darwin-auto-upgrade.log
{ config, pkgs, ... }:
let
  user = config.system.primaryUser;
  repo = "/Users/${user}/.nix";
  # Public repo over HTTPS: the daemon has no SSH agent, and fetching needs no credentials.
  remote = "https://github.com/vezzalinistefano/.nix";

  autoUpgrade = pkgs.writeShellScript "darwin-auto-upgrade" ''
    set -euo pipefail
    export PATH=/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin
    git() { /usr/bin/sudo -u ${user} ${pkgs.git}/bin/git -C ${repo} "$@"; }

    echo "== $(date '+%F %T')"
    if [ "$(git symbolic-ref --short HEAD)" != main ]; then
      echo "skip: ${repo} is not on main"; exit 0
    fi
    if ! git diff --quiet HEAD; then
      echo "skip: ${repo} has uncommitted changes"; exit 0
    fi

    # A connection that stalls (sleep, VPN, captive Wi-Fi) would otherwise hang the fetch
    # for days, and launchd starts no new run while this one is alive.
    if ! ${pkgs.coreutils}/bin/timeout --kill-after=10 120 \
      /usr/bin/sudo -u ${user} ${pkgs.git}/bin/git -C ${repo} fetch --quiet ${remote} release; then
      echo "skip: could not fetch release within 2 minutes"; exit 0
    fi
    if [ "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)" ]; then
      echo "up to date at $(git rev-parse --short HEAD)"; exit 0
    fi
    if ! git merge-base --is-ancestor HEAD FETCH_HEAD; then
      echo "skip: local main has commits release does not"; exit 0
    fi

    git merge --quiet --ff-only FETCH_HEAD
    echo "fast-forwarded to $(git rev-parse --short HEAD), rebuilding"
    darwin-rebuild switch --flake ${repo}#${config.networking.hostName}
    echo "done"
  '';
in
{
  launchd.daemons.darwin-auto-upgrade.serviceConfig = {
    ProgramArguments = [ "${autoUpgrade}" ];
    # A Mac asleep at this time runs the job when it wakes up. One that was shut down does
    # not, so the job also runs at every boot; the checks above make extra runs harmless.
    RunAtLoad = true;
    StartCalendarInterval = [
      {
        Hour = 13;
        Minute = 0;
      }
    ];
    StandardOutPath = "/var/log/darwin-auto-upgrade.log";
    StandardErrorPath = "/var/log/darwin-auto-upgrade.log";
    LowPriorityIO = true;
    ProcessType = "Background";
  };
}
