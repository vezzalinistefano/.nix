#!/usr/bin/env bash
# Read-only health check of a NixOS host over SSH (no sudo, changes nothing).
# Usage: scripts/server-health.sh [ssh-destination]   (default: sv@jupiter.vezzalini.org)
# Exit code: 0 all OK, 1 at least one WARN, 2 at least one FAIL / unreachable.
# Runbook: docs/wiki/jupiter-maintenance.md
set -euo pipefail

dest=${1:-sv@jupiter.vezzalini.org}

if ! ssh -o BatchMode=yes -o ConnectTimeout=5 "$dest" true 2>/dev/null; then
  echo "FAIL  ssh $dest: unreachable (see the runbook, 'Unreachable')"
  exit 2
fi

ssh -o BatchMode=yes "$dest" bash -s <<'REMOTE'
set -u
worst=0
ok()   { printf 'OK    %s\n' "$*"; }
warn() { printf 'WARN  %s\n' "$*"; (( worst < 1 )) && worst=1; }
fail() { printf 'FAIL  %s\n' "$*"; worst=2; }

up=$(cut -d. -f1 /proc/uptime)
echo "== $(hostname) · $(nixos-version) · up $((up / 86400))d $((up % 86400 / 3600))h"

# 1. Units
failed=$(systemctl --failed --no-legend --plain | awk '{print $1}' | xargs)
[[ -z $failed ]] && ok "no failed units" || fail "failed units: $failed"

# 2. Last upgrade (run by hand with `nsync`; >14 days means it is time to update)
last=$(journalctl -u nixos-upgrade -o short-unix --no-pager -g 'Finished NixOS Upgrade|Failed to start NixOS Upgrade' 2>/dev/null | tail -1)
if [[ -z $last ]]; then
  warn "nixos-upgrade: no run in the journal"
else
  age=$(( ($(date +%s) - ${last%%.*}) / 3600 ))
  if [[ $last == *Failed* ]]; then fail "nixos-upgrade: last run failed ${age}h ago (journalctl -u nixos-upgrade -e)"
  elif (( age > 336 )); then warn "nixos-upgrade: last success $((age / 24)) days ago, run nsync"
  else ok "nixos-upgrade: last success ${age}h ago"; fi
fi

# 3. Reboot pending: the upgrade switches but never reboots, so a new kernel waits
booted=$(readlink /run/booted-system/kernel); current=$(readlink /run/current-system/kernel)
if [[ $booted == "$current" ]]; then ok "running the current kernel ($(uname -r))"
else warn "reboot pending: booted $(uname -r), current system has $(basename "$(dirname "$current")" | cut -d- -f2-)"; fi

# 4. Garbage collection and store optimisation (weekly / daily timers)
for u in nix-gc nix-optimise fstrim; do
  # Result is reset for oneshot units, so read the exit status of the last run
  code=$(systemctl show "$u" -p ExecMainStatus --value)
  when=$(systemctl show "$u" -p ExecMainExitTimestamp --value)
  if [[ -z $when ]]; then warn "$u: not run since boot"
  elif [[ $code == 0 ]]; then ok "$u: last run OK ($when)"
  else fail "$u: last run exited $code ($when; journalctl -u $u -e)"; fi
done

# 5. Disk space (/ >80% warn, >90% fail; /boot holds the systemd-boot generations)
while read -r pct mnt; do
  p=${pct%\%}
  if (( p >= 90 )); then fail "disk $mnt at $pct"
  elif (( p >= 80 )); then warn "disk $mnt at $pct"
  else ok "disk $mnt at $pct"; fi
done < <(df --output=pcent,target / /boot | tail -n +2)
ok "nix store $(du -sh /nix/store 2>/dev/null | cut -f1), $(ls -d /nix/var/nix/profiles/system-*-link | wc -l) system generations"

# 6. Memory and load
read -r _ total _ _ _ _ avail < <(free -m | sed -n 2p)
(( avail * 100 / total < 10 )) && warn "memory: ${avail} MiB available of ${total}" || ok "memory: ${avail} MiB available of ${total}"
load=$(cut -d' ' -f3 /proc/loadavg); cores=$(nproc)
awk -v l="$load" -v c="$cores" 'BEGIN{exit !(l > c)}' && warn "load (15m) $load on $cores cores" || ok "load (15m) $load on $cores cores"

# 7. Temperatures (any sensor >70 °C warn, >85 °C fail)
for h in /sys/class/hwmon/hwmon*; do
  [[ -r $h/temp1_input ]] || continue
  t=$(( $(cat "$h/temp1_input") / 1000 )); n=$(cat "$h/name")
  if (( t > 85 )); then fail "temp $n ${t}°C"
  elif (( t > 70 )); then warn "temp $n ${t}°C"
  else ok "temp $n ${t}°C"; fi
done

# 8. Disk health (smartd logs and mails nothing yet; it writes to the journal)
if systemctl is-active -q smartd; then
  bad=$(journalctl -u smartd --since -7d --no-pager -o cat | grep -ciE 'fail|error|warning|prefail|usage attribute' || true)
  (( bad == 0 )) && ok "smartd: nothing reported in 7 days" || warn "smartd: $bad messages in 7 days (journalctl -u smartd)"
else
  warn "smartd is not running: disk health is not watched"
fi

# 9. Firmware (metadata is refreshed by fwupd-refresh.timer)
if fw=$(timeout 30 fwupdmgr get-updates --no-unreported-check 2>&1); then
  grep -q 'No updates available' <<<"$fw" && ok "firmware: no updates" || warn "firmware: updates available (fwupdmgr update)"
else
  grep -q 'No updates available\|No updatable devices' <<<"$fw" && ok "firmware: no updates" || warn "firmware: check failed ($(tail -1 <<<"$fw"))"
fi

# 10. Errors this boot (known noise filtered: dbus duplicate names, amdgpu EEPROM)
errs=$(journalctl -p err -b --no-pager -o cat \
  | grep -vE 'Ignoring duplicate name|smu_v11_0_i2c_xfer|Failed to read EEPROM table header' || true)
n=$(grep -c . <<<"$errs" || true)
(( n == 0 )) && ok "no unexpected errors this boot" || { warn "$n unexpected error lines this boot:"; sed 's/^/        /' <<<"$errs" | tail -5; }

# 11. SSH: rejected logins in 7 days (key-only, so any number is someone knocking)
r=$(journalctl -u sshd --since -7d --no-pager -o cat | grep -ciE 'invalid user|authentication failure|Connection closed by authenticating' || true)
(( r < 20 )) && ok "sshd: $r rejected attempts in 7 days" || warn "sshd: $r rejected attempts in 7 days"

# 12. Always-on user services (herdr, opencode); skipped where not set up
for u in herdr opencode; do
  systemctl --user cat "$u" >/dev/null 2>&1 || continue
  if systemctl --user is-active -q "$u"; then
    ok "$u server running (user service)"
  else
    fail "$u server not running (systemctl --user start $u; journalctl --user -u $u -e)"
  fi
done

# 13. Tailscale (remote access, docs/wiki/jupiter-remote-access.md); skipped where not set up
if command -v tailscale >/dev/null; then
  if ! tailscale status --peers=false >/dev/null 2>&1; then
    fail "tailscale not connected (sudo tailscale login; journalctl -u tailscaled -e)"
  elif ! tailscale status --json 2>/dev/null | grep -q '"PrimaryRoutes"'; then
    warn "tailscale connected but no route serving: approve it in the admin console"
  else
    ok "tailscale connected, route served"
  fi
fi

exit $worst
REMOTE
