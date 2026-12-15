# Home mail (jupiter)

A mail server for the house only. jupiter's services send notifications to
`sv@jupiter.vezzalini.org`, starting with Authelia's one-time codes
([jupiter-auth.md](jupiter-auth.md)).

**To read it, open https://webmail.jupiter.vezzalini.org** in any browser, phone
included. Log in as `sv` with the mailbox password (§1). It works on the LAN, or
anywhere over Tailscale. The webmail has its own login, not Authelia, so the codes
that fix a broken Authelia stay readable.
Nothing goes through Google, nothing leaves jupiter and nothing comes in from the
internet:

- **Sending:** SMTP on `127.0.0.1:25` only, with no login. It delivers to the local
  mailboxes and rejects every other address. There is no relay to the internet.
- **Reading:** IMAPS on `mail.jupiter.vezzalini.org:993`. It works on the LAN, and
  from anywhere over Tailscale ([jupiter-remote-access.md](jupiter-remote-access.md)).
  It uses the reverse proxy's wildcard certificate, so there are no certificate
  warnings.
- **Writing:** you can't write from this mailbox to the outside world. It is
  receive-only by design.

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.home-mail`: maddy (nixpkgs, tier 1), mailboxes `<name>@jupiter.vezzalini.org` | `modules/home-mail/default.nix` |
| Mailbox password | sops secret `home-mail-<name>-password` in `secrets/jupiter.yaml` |
| Certificate | `/var/lib/acme/jupiter.vezzalini.org`; maddy reloads on renewal |
| Webmail: Roundcube (nixpkgs, tier 1) at `webmail.jupiter.vezzalini.org`, local PostgreSQL | `services.home-mail.webmail` |
| Authelia → mail | `services.authelia-sso.smtp`: `smtp://127.0.0.1:25`, STARTTLS checked against `mail.jupiter.vezzalini.org` |

## 1. The mailbox password

Webmail and Mail apps both log in with it. Get it on a machine that can decrypt
the secrets, and keep it in your password manager:

```bash
sops -d --extract '["home-mail-sv-password"]' secrets/jupiter.yaml
```

### Optional: in Mail instead of the browser

Mail apps can't find the settings by themselves for a home-only domain. On
macOS/iOS, choose *Add Account → Other → Mail account*; when it fails, enter the
servers by hand, IMAP:

| Field | Value |
| --- | --- |
| E-mail / user name | `sv@jupiter.vezzalini.org` |
| Password | the one above |
| Incoming (IMAP) | `mail.jupiter.vezzalini.org`, port 993, SSL on |
| Outgoing (SMTP) | none. If the app insists, use `mail.jupiter.vezzalini.org`; sending fails, which is expected |

On the phone, Tailscale must be on when you are away from home.

## 2. More mailboxes, more senders

- **A new mailbox:** add the name to `services.home-mail.accounts`, then set a
  password with `scripts/set-secret.sh jupiter home-mail-<name>-password`.
- **Another service that sends mail:** any service on jupiter can use
  `smtp://127.0.0.1:25` with no login. The sender can be anything
  `@jupiter.vezzalini.org`.
- **Changing a password:** `maddyctl` only sets a password when it creates the
  account. After you change the secret, run
  `ssh jupiter.local 'sudo -u maddy maddyctl creds password -p "<new>" sv@jupiter.vezzalini.org'`.

## 3. Troubleshooting

- **Logs:** `journalctl -u maddy`, plus `journalctl -u maddy-ensure-accounts`
  for account creation.
- **Mail refuses the login:** check that the account exists with
  `ssh jupiter.local 'sudo -u maddy maddyctl creds list'`.
- **Authelia says it sent a code but nothing arrived:** check `journalctl -u authelia-main`
  for the SMTP error, then the delivery lines in `journalctl -u maddy`.
