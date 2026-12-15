# A mail server for the house only: mailboxes <name>@<domain> on jupiter, so
# notifications (Authelia's one-time codes first) never go through Google.
#
#   services.home-mail = { enable = true; accounts = [ "sv" ]; };
#
# - Sending: SMTP on 127.0.0.1:25, no login. It delivers to the local mailboxes
#   and rejects everything else: nothing is ever sent to the internet, and
#   nothing from the internet comes in (port 25 is not open).
# - Reading: IMAPS on port 993 at mail.<domain>, with the reverse proxy's
#   wildcard certificate. Password: the sops secret home-mail-<name>-password.
#
# - Webmail: Roundcube at webmail.<domain>, for any browser (phone included).
#   Its own login (the mailbox password), not Authelia: the codes that fix a
#   broken Authelia must stay readable.
#
# maddy and Roundcube are in nixpkgs and cached (tier 1). docs/wiki/jupiter-mail.md
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.home-mail;
  certDir = config.security.acme.certs.${cfg.domain}.directory;
  address = name: "${name}@${cfg.domain}";
in
{
  options.services.home-mail = {
    enable = lib.mkEnableOption "a local-only mail server for home notifications";

    domain = lib.mkOption {
      type = lib.types.str;
      default = config.services.reverse-proxy.domain;
      defaultText = lib.literalExpression "config.services.reverse-proxy.domain";
      description = "Mail domain; also the name of the reverse proxy's wildcard certificate.";
    };

    hostname = lib.mkOption {
      type = lib.types.str;
      default = "mail.${cfg.domain}";
      defaultText = lib.literalExpression ''"mail.''${domain}"'';
      description = "Name mail apps connect to; covered by the wildcard certificate.";
    };

    accounts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "sv" ];
      description = "Mailboxes <name>@<domain>; each logs in with the secret home-mail-<name>-password.";
    };

    webmail = {
      enable = lib.mkEnableOption "Roundcube webmail at webmail.<domain>" // {
        default = true;
      };
      hostName = lib.mkOption {
        type = lib.types.str;
        default = "webmail.${cfg.domain}";
        defaultText = lib.literalExpression ''"webmail.''${domain}"'';
      };
    };

    smtpPort = lib.mkOption {
      type = lib.types.port;
      default = 25;
      description = "Local SMTP port on 127.0.0.1, for services that send mail.";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = lib.listToAttrs (
      map (
        n: lib.nameValuePair "home-mail-${n}-password" { owner = config.services.maddy.user; }
      ) cfg.accounts
    );

    services.maddy = {
      enable = true;
      inherit (cfg) hostname;
      primaryDomain = cfg.domain;
      tls = {
        loader = "file";
        certificates = [
          {
            certPath = "${certDir}/fullchain.pem";
            keyPath = "${certDir}/key.pem";
          }
        ];
      };
      ensureAccounts = map address cfg.accounts;
      ensureCredentials = lib.listToAttrs (
        map (
          n:
          lib.nameValuePair (address n) {
            passwordFile = config.sops.secrets."home-mail-${n}-password".path;
          }
        ) cfg.accounts
      );
      config = ''
        auth.pass_table local_authdb {
          table sql_table {
            driver sqlite3
            dsn credentials.db
            table_name passwords
          }
        }

        storage.imapsql local_mailboxes {
          driver sqlite3
          dsn imapsql.db
        }

        # From jupiter itself only; offers STARTTLS with the same certificate
        smtp tcp://127.0.0.1:${toString cfg.smtpPort} {
          limits {
            all rate 20 1s
            all concurrency 10
          }
          destination $(local_domains) {
            deliver_to &local_mailboxes
          }
          default_destination {
            reject 550 5.1.1 "Local delivery only"
          }
        }

        imap tls://0.0.0.0:993 {
          auth &local_authdb
          storage &local_mailboxes
        }
      '';
    };

    # The wildcard certificate belongs to nginx's group; maddy reads it too
    users.users.${config.services.maddy.user}.extraGroups = [
      config.security.acme.certs.${cfg.domain}.group
    ];
    security.acme.certs.${cfg.domain}.reloadServices = [ "maddy.service" ];
    systemd.services.maddy = {
      wants = [ "acme-${cfg.domain}.service" ];
      after = [ "acme-${cfg.domain}.service" ];
    };

    networking.firewall.allowedTCPPorts = [ 993 ];

    # On jupiter the mail name is jupiter itself, so local clients (Authelia,
    # Roundcube) check the real certificate over loopback
    networking.hosts."127.0.0.1" = [ cfg.hostname ];

    services.roundcube = lib.mkIf cfg.webmail.enable {
      enable = true;
      inherit (cfg.webmail) hostName;
      extraConfig = ''
        $config['imap_host'] = 'ssl://${cfg.hostname}:993';
        // Sending works to the house mailboxes only (see the SMTP endpoint)
        $config['smtp_host'] = 'tls://${cfg.hostname}:${toString cfg.smtpPort}';
        $config['smtp_user'] = "";
        $config['smtp_pass'] = "";
        // Log in as "sv": Roundcube adds the domain
        $config['username_domain'] = '${cfg.domain}';
        $config['mail_domain'] = '${cfg.domain}';
        $config['product_name'] = 'Home mail';
      '';
    };
    # The reverse proxy's wildcard certificate, not a certificate of its own
    services.nginx.virtualHosts.${cfg.webmail.hostName} = lib.mkIf cfg.webmail.enable {
      enableACME = false;
      useACMEHost = cfg.domain;
    };
  };
}
