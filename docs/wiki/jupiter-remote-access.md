# Remote access to jupiter (Tailscale)

jupiter is LAN only: nothing is forwarded from the router. To use its web UIs
(opencode, chat, n8n, home page) and SSH from anywhere, it joins a Tailscale
tailnet and **advertises its own LAN address, `192.168.8.182/32`, as a subnet
route**. Any device on the tailnet then reaches that address from any network,
so nothing else changes:

- the names stay the same: `*.jupiter.vezzalini.org` → `192.168.8.182` in public
  Cloudflare DNS ([jupiter-proxy.md](jupiter-proxy.md)), resolvable from anywhere;
- the wildcard Let's Encrypt certificate stays valid (same names);
- the logins stay the same: opencode password or pairing
  ([jupiter-opencode.md](jupiter-opencode.md)), Open WebUI accounts, key-only SSH.

Nothing is exposed to the internet: the traffic goes through WireGuard between
your own devices, and only tailnet members can use the route.

## 0. How it is built

| Piece | Where |
| --- | --- |
| jupiter: `services.tailscale`, `--advertise-routes=192.168.8.182/32`, `--accept-dns=false` | `hosts/jupiter/default.nix` |
| callisto: `services.tailscale`, `--accept-routes`, `--accept-dns=false` | `hosts/callisto/default.nix` |
| The Macs: `services.tailscale` (nix-darwin: `tailscaled` daemon and CLI, no menu bar app), same two flags | `hosts/common/tailscale.nix` |
| Phone, other devices | the Tailscale app, logged in to the same account |
| Health check line | `scripts/server-health.sh` (§13) |

Tier 1 of [adding-software.md](adding-software.md): nixpkgs' `tailscale`
package and NixOS module. The flags go through `extraSetFlags` (`tailscale set`
at every start of `tailscaled`), so they are declarative; the login is not.
nix-darwin's module has no `extraSetFlags`, so on the Macs a small launchd daemon
(`tailscaled-set`, log in `/var/log/tailscaled-set.log`) runs the same
`tailscale set` at boot and after every switch.

No MagicDNS (`--accept-dns=false` on both): the public names already resolve, and
callisto has no systemd-resolved, so tailscaled and NetworkManager would fight
over `/etc/resolv.conf`.

Only jupiter's address goes through Tailscale: no client uses an exit node, so
on every device the only routes added are `192.168.8.182/32` and the tailnet's
own `100.x` addresses. Everything else, and all DNS, stays on the network the
device is on. This is what makes it acceptable on the Macs, which are work
machines.

## 1. Setup (once)

1. Deploy (`nsync`). Both hosts now run `tailscaled`, logged out.
2. On jupiter, over SSH from the LAN:
   ```bash
   sudo tailscale login     # prints a URL; open it and log in
   ```
   Use `login`, not `up`: `tailscale up` without repeating every flag refuses
   to run because the flags were already set by `tailscale set`.
3. In the [admin console](https://login.tailscale.com/admin/machines), on the
   jupiter machine:
   - **Edit route settings** → enable `192.168.8.182/32`;
   - **Disable key expiry** (a server must not drop off after 180 days).
4. On callisto and on each Mac (after `darwin-rebuild switch`):
   `sudo tailscale login`.
5. On the phone: install Tailscale, log in. On iOS and Android subnet routes are
   accepted by default.

Check, away from home (e.g. phone on mobile data):
`https://code.jupiter.vezzalini.org` opens. From callisto or a Mac on another network:
`tailscale ping jupiter`, then `ssh sv@jupiter.vezzalini.org`.

## 2. At home

The route is used at home too: callisto and the phone reach `192.168.8.182`
through Tailscale, which finds the direct LAN path (`tailscale ping jupiter`
says `via 192.168.8.x`), so speed is the same. Devices without Tailscale still
use the LAN directly.

## 3. Troubleshooting

- **The page does not open away from home**: `tailscale status` on the client
  (logged in? jupiter online?); in the admin console the route must be approved.
  On jupiter: `tailscale status --json | grep -A2 PrimaryRoutes`.
- **The name does not resolve**: some networks' DNS drops answers with private
  addresses (DNS rebinding protection). callisto is immune: it has every
  `*.jupiter.vezzalini.org` name in `/etc/hosts` (`networking.hosts` in
  `hosts/callisto/default.nix`, generated from jupiter's
  `services.reverse-proxy.hosts`), so it never asks DNS for them. The Macs are
  not (nix-darwin has no `networking.hosts`) and behave like the phone. On the phone,
  try `dig @1.1.1.1 code.jupiter.vezzalini.org` from another device; if that
  works, the network's resolver is the problem: switch the phone's DNS (Private
  DNS on Android, a DNS profile on iOS) or use mobile data.
- **The other network is also `192.168.8.0/24`**: the route is a single `/32`, so
  it only shadows that one address there; if a local device has it, that device
  is unreachable while Tailscale is on.
- **`health check` FAIL "tailscale not connected"** on jupiter: the node key
  expired (key expiry not disabled) or it was removed from the tailnet;
  `sudo tailscale login` again.
- Logs: `journalctl -u tailscaled -e`.
