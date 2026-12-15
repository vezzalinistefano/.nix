# Reverse proxy on jupiter (nginx + ACME, declared in Nix)

Every web UI on jupiter is served as `https://<name>.jupiter.vezzalini.org` by
nginx, with one wildcard Let's Encrypt certificate obtained through a Cloudflare
DNS-01 challenge. Hosts and certificate are plain NixOS config: no admin UI, no
database. Nothing is forwarded from the router: on the LAN, or from anywhere
through Tailscale ([jupiter-remote-access.md](jupiter-remote-access.md)).

| Name | Goes to | Notes |
| --- | --- | --- |
| `chat.jupiter.vezzalini.org` | `http://127.0.0.1:8080` | Open WebUI ([jupiter-chat.md](jupiter-chat.md)) |
| `code.jupiter.vezzalini.org` | `http://127.0.0.1:4096` | opencode web UI ([jupiter-opencode.md](jupiter-opencode.md)) |
| `n8n.jupiter.vezzalini.org` | `http://127.0.0.1:5678` | n8n ([jupiter-n8n.md](jupiter-n8n.md)) |
| `gateway.jupiter.vezzalini.org` | `http://127.0.0.1:3100` | agentgateway's API: its own key, no Authelia ([jupiter-gateway.md](jupiter-gateway.md)) |
| `gateway-ui.jupiter.vezzalini.org` | `http://127.0.0.1:15000` | agentgateway's admin UI, read-only; Authelia ([jupiter-gateway.md](jupiter-gateway.md)) |
| `credits.jupiter.vezzalini.org` | `http://127.0.0.1:8091` | credit left with each LLM provider; Authelia, except for the chat's own containers ([jupiter-credits.md](jupiter-credits.md)) |
| `health.jupiter.vezzalini.org` | `http://127.0.0.1:3010` | Grafana: Garmin, OMRON and TrainerDay on one timeline, login `admin` ([jupiter-health.md](jupiter-health.md)) |

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.reverse-proxy`: nginx vhosts, wildcard cert, firewall 80/443 | `modules/reverse-proxy/default.nix` |
| Domain, ACME e-mail, the list of hosts | `services.reverse-proxy` in `hosts/jupiter/default.nix` |
| Cloudflare token | `cloudflare-dns-api-token` in `secrets/jupiter.yaml` (sops) |

Tier 1 of [adding-software.md](adding-software.md): nixpkgs' `services.nginx`
and `security.acme` (lego). The certificate is `jupiter.vezzalini.org` +
`*.jupiter.vezzalini.org`, renewed by `acme-renew-jupiter.vezzalini.org.timer`; nginx
reloads by itself after a renewal. Requests for any other name, or the bare IP,
get the connection dropped (`444`).

## 1. Cloudflare (once)

1. **API token**: Cloudflare → My Profile → API Tokens → Create Token → template
   *Edit zone DNS*, Zone Resources: *Include → Specific zone → vezzalini.org*.
   Store it (typed hidden, saved encrypted):
   ```bash
   scripts/set-secret.sh jupiter cloudflare-dns-api-token
   ```
   **Before the first deploy with the proxy**: the sops template needs the key
   to exist.
2. **DNS records**, *DNS only* (grey cloud; a private IP cannot be proxied).
   The zone has a wildcard `*.vezzalini.org` → `192.168.8.154` (the other
   machine); these more specific ones win over it:

   | Type | Name | Content |
   | --- | --- | --- |
   | A | `jupiter` | `192.168.8.182` |
   | A | `*.jupiter` | `192.168.8.182` |

   Make the address stable first: **DHCP reservation** for
   `e0:d5:5e:ae:b3:a1` → `192.168.8.182` in the router
   ([jupiter-setup.md §6](jupiter-setup.md#6-manual-steps-after-the-install)).

Check: `dig +short chat.jupiter.vezzalini.org` → `192.168.8.182`, then after the
deploy `systemctl status acme-order-renew-jupiter.vezzalini.org` on jupiter (the
real order; `acme-jupiter.vezzalini.org` only puts a self-signed placeholder in
place, which is what the browser warns about until the order succeeds).

**The LAN router intercepts DNS**: every port-53 query, even one addressed to
Cloudflare's nameservers, is answered by the router, which returns SERVFAIL for
the challenge record. lego's propagation check therefore never passes, so
jupiter sets `dnsPropagationWait = "60s"`: lego skips the checks and waits a
fixed minute before asking Let's Encrypt to validate (which happens from the
internet, unaffected). If an order fails with "time limit exceeded" or
"incorrect TXT record", raise the wait.

## 2. Adding a service

1. Install it following [adding-software.md](adding-software.md), listening on
   `127.0.0.1:<port>` only (a container: `ports = [ "127.0.0.1:<port>:<inner>" ]`;
   podman's port mappings bypass the NixOS firewall).
2. One line in `hosts/jupiter/default.nix`:
   ```nix
   services.reverse-proxy.hosts.<name>.upstream = "http://127.0.0.1:<port>";
   ```
   Options per host: `websockets` (default on), `maxBodySize` (default `100m`),
   `streaming` (off; on for `gateway`: no buffering and a 10 minute timeout,
   for token streams and slow models).
   The name `"@"` is the bare domain (`https://jupiter.vezzalini.org`, the home page).
3. Deploy. No DNS or certificate change: the wildcard covers it.
4. Add a row to the table at the top of this page, and the service to the home
   page ([jupiter-home.md](jupiter-home.md)).

## 3. Maintenance

```bash
systemctl status nginx acme-renew-jupiter.vezzalini.org.timer   # on jupiter
journalctl -u acme-order-renew-jupiter.vezzalini.org -e         # last order/renewal
sudo systemctl start acme-order-renew-jupiter.vezzalini.org     # order/renew now
```

The health check flags `nginx` or the ACME unit if they fail. Most likely cause
of a failed renewal: the Cloudflare token expired or lost its zone permission →
new token, `scripts/set-secret.sh jupiter cloudflare-dns-api-token`, deploy.
Certificates live in `/var/lib/acme`; nothing to back up (they are re-issued).
