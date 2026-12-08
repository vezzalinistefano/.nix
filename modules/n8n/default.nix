# NixOS module: n8n workflow automation, behind the reverse proxy.
#
#   imports = [ ../../modules/n8n ];
#   services.n8n-container = { enable = true; url = "https://n8n.example.org"; };
#
# Tier 2 of docs/wiki/adding-software.md: nixpkgs' n8n is unfree (Sustainable
# Use License), so cache.nixos.org does not build it; this runs the official
# image, pinned by tag and digest in pins/oci-images.json. The pin tracks n8n's
# `stable` channel: higher version numbers can be `next` (beta) builds.
# See docs/wiki/jupiter-n8n.md.
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.n8n-container;
  pin = (lib.importJSON ../../pins/oci-images.json).n8n;
  stateDir = "/var/lib/n8n";
  # The image runs as `node` (1000:1000); the data directory must be its own
  uid = "1000";
in
{
  options.services.n8n-container = {
    enable = lib.mkEnableOption "n8n workflow automation (container)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 5678;
      description = "Port on 127.0.0.1 (the reverse proxy forwards to it).";
    };

    url = lib.mkOption {
      type = lib.types.str;
      example = "https://n8n.jupiter.example.org";
      description = "Public URL (editor links, webhook and OAuth callback URLs).";
    };

    encryptionKeySecret = lib.mkOption {
      type = lib.types.str;
      default = "n8n-encryption-key";
      description = ''
        Sops secret with N8N_ENCRYPTION_KEY, which encrypts stored credentials.
        Losing it makes them unreadable; never change it on an existing install.
      '';
    };

    image = lib.mkOption {
      type = lib.types.str;
      default = "${pin.image}:${pin.tag}@${pin.digest}";
      defaultText = lib.literalExpression "image:tag@digest from pins/oci-images.json";
      description = "Container image; always a fixed tag and digest, never `latest`.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(lib.hasSuffix ":latest" cfg.image) && lib.hasInfix "@sha256:" cfg.image;
        message = "services.n8n-container.image must be pinned by tag and digest, never latest.";
      }
    ];

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.n8n = {
      inherit (cfg) image;
      # Localhost only: podman's mappings bypass the firewall; nginx publishes it
      ports = [ "127.0.0.1:${toString cfg.port}:5678" ];
      volumes = [ "${stateDir}:/home/node/.n8n" ];
      environment =
        let
          u = builtins.match "(https?)://([^/:]+).*" cfg.url;
        in
        {
          N8N_PROTOCOL = builtins.elemAt u 0;
          N8N_HOST = builtins.elemAt u 1;
          N8N_EDITOR_BASE_URL = "${cfg.url}/";
          WEBHOOK_URL = "${cfg.url}/";
          # Behind exactly one proxy (nginx): trust its X-Forwarded-* headers
          N8N_PROXY_HOPS = "1";
          GENERIC_TIMEZONE = config.time.timeZone;
          TZ = config.time.timeZone;
          N8N_DIAGNOSTICS_ENABLED = "false";
          N8N_VERSION_NOTIFICATIONS_ENABLED = "false";
          N8N_PERSONALIZATION_ENABLED = "false";
          N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS = "true";
        };
      environmentFiles = [ config.sops.templates."n8n.env".path ];
    };

    systemd.tmpfiles.rules = [ "d ${stateDir} 0700 ${uid} ${uid} -" ];

    sops.secrets.${cfg.encryptionKeySecret} = { };
    sops.templates."n8n.env" = {
      content = ''
        N8N_ENCRYPTION_KEY=${config.sops.placeholder.${cfg.encryptionKeySecret}}
      '';
      restartUnits = [ "podman-n8n.service" ];
    };
  };
}
