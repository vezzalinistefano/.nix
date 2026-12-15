# NixOS module: Authelia, one login (password + passkey/TOTP) for every web UI
# behind modules/reverse-proxy. Tier 1 of docs/wiki/adding-software.md
# (nixpkgs' services.authelia, cached).
#
#   imports = [ ../../modules/authelia ];
#   services.authelia-sso = {
#     enable = true;
#     users.sv = { displayName = "Stefano"; email = "me@example.org"; };
#     oidcClients.open-webui.redirectUris = [ "https://chat.<domain>/oauth/oidc/callback" ];
#   };
#
# It publishes the portal at https://auth.<domain> and points the reverse proxy
# at itself, so every proxy host asks Authelia first (forward-auth) unless it
# opts out. Apps that speak OpenID Connect log in through it instead
# (oidcClients). Secrets are sops secrets in the host's defaultSopsFile; create
# them all with scripts/authelia-secrets.sh. See docs/wiki/jupiter-auth.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.authelia-sso;
  instance = "main";
  # The user and state directory the nixpkgs module creates for the instance
  user = "authelia-${instance}";
  stateDir = "/var/lib/${user}";
  portal = "${cfg.subdomain}.${cfg.domain}";
  secret = {
    owner = user;
    restartUnits = [ "${user}.service" ];
  };
  path = name: config.sops.secrets.${name}.path;
  ph = config.sops.placeholder;
in
{
  options.services.authelia-sso = {
    enable = lib.mkEnableOption "Authelia single sign-on for the reverse proxy";

    domain = lib.mkOption {
      type = lib.types.str;
      default = config.services.reverse-proxy.domain;
      defaultText = lib.literalExpression "config.services.reverse-proxy.domain";
      description = "The login cookie covers this domain and every <name>.<domain>.";
    };

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "auth";
      description = "The portal is https://<subdomain>.<domain>.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 9091;
      description = "Port on 127.0.0.1 (only nginx talks to it).";
    };

    users = lib.mkOption {
      description = ''
        Accounts. The password hash is the sops secret authelia-<name>-password-hash
        (argon2id, made by scripts/authelia-secrets.sh). Passwords change through
        sops, not the portal: the user file is rendered read-only.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            displayName = lib.mkOption { type = lib.types.str; };
            email = lib.mkOption {
              type = lib.types.str;
              description = "Also how OIDC apps match an existing account.";
            };
            groups = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ "admins" ];
            };
          };
        }
      );
    };

    smtp = lib.mkOption {
      description = ''
        Where Authelia e-mails its one-time codes (registering a 2FA device).
        Null writes them to /var/lib/authelia-main/notification.txt instead.
      '';
      default = null;
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            address = lib.mkOption {
              type = lib.types.str;
              default = "smtp://127.0.0.1:25";
              description = "The house's own mail server by default (modules/home-mail).";
            };
            username = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "SMTP login; null sends without one (the local server).";
            };
            sender = lib.mkOption {
              type = lib.types.str;
              example = "Authelia <authelia@example.org>";
            };
            passwordSecret = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Sops secret with the SMTP password, when username is set.";
            };
            tlsServerName = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              example = "mail.example.org";
              description = "Name to check the server's certificate against, when the address is an IP.";
            };
          };
        }
      );
    };

    session = {
      inactivity = lib.mkOption {
        type = lib.types.str;
        default = "1 day";
        description = "Logged out after this long without using any jupiter page.";
      };
      expiration = lib.mkOption {
        type = lib.types.str;
        default = "1 week";
        description = "Logged out after this long at most (without Remember me).";
      };
      rememberMe = lib.mkOption {
        type = lib.types.str;
        default = "3 months";
        description = "Session length when Remember me is ticked at login.";
      };
    };

    oidcClients = lib.mkOption {
      default = { };
      description = ''
        Apps that log in through Authelia with OpenID Connect. The client secret is
        the sops secret authelia-<id>-client-secret (plain, for the app) and its
        pbkdf2 digest authelia-<id>-client-digest (for Authelia).
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            redirectUris = lib.mkOption { type = lib.types.listOf lib.types.str; };
            scopes = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [
                "openid"
                "profile"
                "email"
                "groups"
              ];
            };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = {
      "authelia-jwt-secret" = secret;
      "authelia-session-secret" = secret;
      "authelia-storage-key" = secret;
      "authelia-oidc-hmac-secret" = secret;
      "authelia-oidc-issuer-key" = secret;
    }
    // lib.mapAttrs' (n: _: lib.nameValuePair "authelia-${n}-password-hash" secret) cfg.users
    // lib.mapAttrs' (n: _: lib.nameValuePair "authelia-${n}-client-digest" secret) cfg.oidcClients
    // lib.optionalAttrs (cfg.smtp != null && cfg.smtp.passwordSecret != null) {
      ${cfg.smtp.passwordSecret} = secret;
    };

    # Rendered at activation, so no hash or digest ever lands in the store
    sops.templates."authelia-users.yml" = {
      owner = user;
      restartUnits = [ "${user}.service" ];
      content = lib.generators.toYAML { } {
        users = lib.mapAttrs (n: u: {
          displayname = u.displayName;
          inherit (u) email groups;
          password = ph."authelia-${n}-password-hash";
        }) cfg.users;
      };
    };
    sops.templates."authelia-oidc-clients.yml" = {
      owner = user;
      restartUnits = [ "${user}.service" ];
      content = lib.generators.toYAML { } {
        identity_providers.oidc.clients = lib.mapAttrsToList (id: c: {
          client_id = id;
          client_name = id;
          client_secret = ph."authelia-${id}-client-digest";
          public = false;
          authorization_policy = "two_factor";
          redirect_uris = c.redirectUris;
          inherit (c) scopes;
          token_endpoint_auth_method = "client_secret_basic";
          userinfo_signed_response_alg = "none";
        }) cfg.oidcClients;
      };
    };

    services.authelia.instances.${instance} = {
      enable = true;
      secrets = {
        jwtSecretFile = path "authelia-jwt-secret";
        sessionSecretFile = path "authelia-session-secret";
        storageEncryptionKeyFile = path "authelia-storage-key";
        oidcHmacSecretFile = path "authelia-oidc-hmac-secret";
        oidcIssuerPrivateKeyFile = path "authelia-oidc-issuer-key";
      };
      environmentVariables = lib.optionalAttrs (cfg.smtp != null && cfg.smtp.passwordSecret != null) {
        AUTHELIA_NOTIFIER_SMTP_PASSWORD_FILE = path cfg.smtp.passwordSecret;
      };
      settingsFiles = lib.optional (
        cfg.oidcClients != { }
      ) config.sops.templates."authelia-oidc-clients.yml".path;
      settings = {
        theme = "auto";
        default_2fa_method = "webauthn";
        server.address = "tcp://127.0.0.1:${toString cfg.port}/";
        log.level = "info";

        authentication_backend = {
          file = {
            path = config.sops.templates."authelia-users.yml".path;
            watch = false;
          };
          # The user file is read-only (sops): no reset or change from the portal
          password_reset.disable = true;
          password_change.disable = true;
        };

        # One login per browser for every page under the domain. Sessions live in
        # Redis, so restarting Authelia (every deploy) does not log anyone out
        session = {
          inherit (cfg.session) inactivity expiration;
          remember_me = cfg.session.rememberMe;
          redis.host = config.services.redis.servers.authelia.unixSocket;
          cookies = [
            {
              inherit (cfg) domain;
              authelia_url = "https://${portal}";
              default_redirection_url = "https://${cfg.domain}";
            }
          ];
        };

        # Everything needs password + second factor; per-path exceptions live in
        # the proxy (services.reverse-proxy.hosts.<name>.forwardAuth)
        access_control = {
          default_policy = "deny";
          rules = [
            {
              domain = [
                cfg.domain
                "*.${cfg.domain}"
              ];
              policy = "two_factor";
            }
          ];
        };

        webauthn = {
          display_name = cfg.domain;
          # Log in with the passkey alone (YubiKey PIN or phone biometrics)
          enable_passkey_login = true;
        };
        totp.issuer = cfg.domain;

        # Once logged in with a second factor, adding or removing a device needs
        # no e-mailed code: only the very first device does
        identity_validation.elevated_session.skip_second_factor = true;

        storage.local.path = "${stateDir}/db.sqlite3";
        notifier =
          if cfg.smtp != null then
            {
              # A broken mail login must not take every login down with it:
              # Authelia starts anyway and only the e-mails fail (see the journal)
              disable_startup_check = true;
              smtp = {
                inherit (cfg.smtp) address sender;
              }
              // lib.optionalAttrs (cfg.smtp.username != null) { inherit (cfg.smtp) username; }
              // lib.optionalAttrs (cfg.smtp.tlsServerName != null) {
                tls.server_name = cfg.smtp.tlsServerName;
              };
            }
          else
            { filesystem.filename = "${stateDir}/notification.txt"; };
      };
    };

    services.redis.servers.authelia = {
      enable = true;
      port = 0; # unix socket only
    };
    users.users.${config.services.authelia.instances.main.user}.extraGroups = [
      config.services.redis.servers.authelia.group
    ];
    systemd.services.authelia-main = {
      requires = [ "redis-authelia.service" ];
      after = [ "redis-authelia.service" ];
      # The Redis socket is reached through the redis-authelia group, which a
      # private user namespace would not map; the rest of the hardening stays
      serviceConfig.PrivateUsers = lib.mkForce false;
    };

    services.reverse-proxy = {
      forwardAuth.upstream = "http://127.0.0.1:${toString cfg.port}";
      hosts.${cfg.subdomain} = {
        upstream = "http://127.0.0.1:${toString cfg.port}";
        forwardAuth.enable = false;
      };
    };
  };
}
