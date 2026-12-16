# Single sign-on on jupiter (Authelia)

One login for every web UI on jupiter: password plus a second factor, a passkey
(YubiKey, phone) or a TOTP code. The portal is `https://auth.jupiter.vezzalini.org`.
The login cookie covers `jupiter.vezzalini.org` and every `*.jupiter.vezzalini.org`,
so you log in once and every app accepts it.

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.authelia-sso`: Authelia, user file, OIDC clients, the `auth` proxy host | `modules/authelia/default.nix` |
| Forward-auth in nginx (`auth_request`), per host `forwardAuth` | `modules/reverse-proxy/default.nix` |
| Open WebUI's OIDC login | `services.llm-chat.oidc` (`modules/llm-chat`) |
| Users, clients, per-host exceptions | `hosts/jupiter/default.nix` |
| Secrets `authelia-*` | `secrets/jupiter.yaml`, created by `scripts/authelia-secrets.sh` |

Tier 1 of [adding-software.md](adding-software.md): nixpkgs' `services.authelia`.
State (2FA devices, sessions) is kept in `/var/lib/authelia-main/db.sqlite3`.

| Host | How it is protected |
| --- | --- |
| `jupiter.vezzalini.org` (home page) | forward-auth |
| `chat` | Open WebUI logs in through Authelia (OIDC); no forward-auth |
| `n8n` | forward-auth, except `webhook*`, `form*`, `api/v1` (API key), `mcp-server` (token); n8n then signs in its owner by itself (`proxyLogin`), with no second login ([jupiter-n8n.md](jupiter-n8n.md)) |
| `code` | forward-auth; requests with an `Authorization` header (`opencode --server` with `OPENCODE_PASSWORD`) go straight to opencode, which checks the password |
| `credits` | forward-auth, except from podman's networks (`10.88.0.0/14`): Open WebUI calls it as a tool |
| `paperless` | paperless logs in through Authelia itself (OIDC); the app and API use paperless tokens |
| `paperless-gpt` | forward-auth (it has no login of its own) |
| `health` | forward-auth; Grafana then signs in the Authelia user by itself (`auth.proxy`), with no second login ([jupiter-health.md](jupiter-health.md)) |
| `gateway` | no forward-auth: agentgateway checks its own key ([jupiter-gateway.md](jupiter-gateway.md)) |
| `gateway-ui` | forward-auth: agentgateway's admin UI has no login of its own and shows the provider keys |
| `auth` | the portal itself |

**New hosts are protected by default**: `services.reverse-proxy.hosts.<name>`
asks Authelia unless it sets `forwardAuth.enable = false`. For machine
clients, list the first path segment in `forwardAuth.bypassPaths`.

After a login nginx passes the user on to the upstream as `Remote-User`,
`Remote-Groups`, `Remote-Name` and `Remote-Email` (always overwritten, so a
client cannot send its own; emptied on bypass paths). An app that can trust a
proxy header, like Grafana, needs no login of its own. Grafana listens on
127.0.0.1 only; n8n is also reachable by other containers, so there nginx adds
a secret header as well.

## 1. First setup (once)

Authelia e-mails its one-time codes to `sv@jupiter.vezzalini.org`, a mailbox on
jupiter's own mail server: nothing goes through Google. Add that mailbox to Mail
first ([jupiter-mail.md](jupiter-mail.md)).

```bash
scripts/authelia-secrets.sh jupiter sv   # clients open-webui + paperless; asks for your new password; makes the mailbox password
git add secrets/jupiter.yaml && git commit -m "chore(secrets): authelia" && git push
nsync
```

The script only creates the secrets that are missing, so you can run it again safely.

1. Open `https://auth.jupiter.vezzalini.org` and log in as `sv`.
2. Register the YubiKey: Settings → Two-Factor Authentication → WebAuthn → Add.
   Authelia first e-mails you a one-time code. That only happens for this first
   device: once you have logged in with a second factor, adding or removing
   devices needs no code (`skip_second_factor`).
3. Add TOTP the same way, as the backup factor.
4. Open WebUI: log out, then click **Continue with Authelia**. The existing
   account with the same e-mail is taken over. Once that works, turn the
   password form off in Admin Panel → Settings → General (it is left on so that a
   broken Authelia cannot lock you out).

## 2. Day to day

- One login per browser covers every jupiter page. You stay logged in for a
  day of inactivity and a week at most, or 3 months if you tick **Remember me**
  (`services.authelia-sso.session`). Sessions live in Redis, so a deploy does
  not log you out.
- Change your password: run `scripts/set-secret.sh` with a new argon2 hash
  (`nix run nixpkgs#authelia -- crypto hash generate argon2`), commit and deploy.
  The portal cannot do it, because the user file is read-only.
- Lost the YubiKey: log in with TOTP and remove it in Settings. If you have lost
  both factors, wipe Authelia's state and register again as in §1. This only
  removes devices and sessions; the password is kept in sops:
  `ssh jupiter.local 'sudo systemctl stop authelia-main && sudo rm /var/lib/authelia-main/db.sqlite3 && sudo systemctl start authelia-main'`
- Logs: `journalctl -u authelia-main`.

## 3. Troubleshooting

- **No e-mail arrives**: Authelia starts even when mail fails; the error is in
  `journalctl -u authelia-main`, the delivery in `journalctl -u maddy`
  ([jupiter-mail.md](jupiter-mail.md)).
- **Redirect loop or 401 on every page**: check that the clock is right and that the
  cookie domain is `jupiter.vezzalini.org` (an IP or `jupiter.local` cannot use it).
- **The chat says the credits tool fails**: Open WebUI's requests do not come from
  `10.88.0.0/14`. Look at the source address in `/var/log/nginx/access.log` and
  fix `hosts.credits.forwardAuth.allowNetworks`.
- **An n8n webhook or the n8n MCP returns the login page**: add its first path
  segment to `hosts.n8n.forwardAuth.bypassPaths`.
