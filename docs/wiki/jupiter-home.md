# jupiter's home page

**<https://jupiter.vezzalini.org>**: one page with every web UI on jupiter, whether
each one is up, the machine's CPU, memory, disk, temperature and uptime, the NAS
pool's free space, and the credit left with each LLM provider. The Media group
lists Jellyfin and the downloaders ([jupiter-media.md](jupiter-media.md)).

## 0. How it is built

| Piece | Where |
| --- | --- |
| Homepage (gethomepage.dev), nixpkgs package and NixOS module, on `127.0.0.1:8082` | `hosts/jupiter/homepage.nix` |
| The bare domain → `127.0.0.1:8082` | `services.reverse-proxy.hosts."@"` (set in `homepage.nix`) |
| Credits widget | reads `http://127.0.0.1:8091/balances` ([jupiter-credits.md](jupiter-credits.md)) |
| Health group | the Grafana tile, up/down on `127.0.0.1:3010` ([jupiter-health.md](jupiter-health.md)) |

Tier 1 of [adding-software.md](adding-software.md): in nixpkgs, free, on
cache.nixos.org.

**Every proxy host must have a tile**: an assertion in `homepage.nix` fails
evaluation (and so CI) when a `services.reverse-proxy.hosts.<name>` has no tile
linking to `https://<name>.jupiter.vezzalini.org`. A machine-only endpoint (the
gateway's API; its tile opens the admin UI, `gateway-ui`) names its host in the
tile's description instead. The rule is in
`AGENTS.md` ("Web services on jupiter").

Everything is declared in `homepage.nix`; there is nothing to edit in the
browser. The up/down dots and the widgets are fetched by Homepage on jupiter,
from the services' local ports, so they work even if nginx does not.

The credits widget refreshes every 10 minutes (each refresh asks the providers'
APIs) and shows the first balance of each provider; the credits page has the
details.

## 1. Adding a service

Add an entry to `services` in `hosts/jupiter/homepage.nix` (name, `href`,
`description`, `icon`, `siteMonitor` with its local port), next to the service's
proxy host in `hosts/jupiter/default.nix`. Icons: a name from
[dashboard-icons](https://github.com/homarr-labs/dashboard-icons) (`n8n.png`) or
`mdi-<name>` from Material Design Icons. Service widgets:
<https://gethomepage.dev/widgets/>.

## 2. Maintenance

```bash
systemctl status homepage-dashboard     # on jupiter
journalctl -u homepage-dashboard -e
```

It moves with nixpkgs (the weekly flake.lock PR).
