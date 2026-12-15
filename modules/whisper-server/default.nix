# NixOS module: local speech-to-text with whisper.cpp's `whisper-server`, on
# the CPU. Tier 1 of docs/wiki/adding-software.md (nixpkgs' whisper-cpp,
# cached); the model is a fixed file from Hugging Face, pinned by commit and
# sha256, so it is fetched once and never changes under us.
#
#   imports = [ ../../modules/whisper-server ];
#   services.whisper-server.enable = true;
#
# It listens on 127.0.0.1 only and has no auth of its own: clients reach it
# through agentgateway (modules/agentgateway), which checks their key. The API
# is OpenAI's: POST <path> with a multipart `file`, returns {"text": ...}.
# See docs/wiki/jupiter-dictation.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.whisper-server;
  # ggml-large-v3-turbo, 5-bit: near large-v3 accuracy, Italian and English,
  # ~550 MB and a few seconds per short clip on jupiter's 6 cores
  hfRev = "5359861c739e955e79d9a303bcbc70fb988958b1";
  defaultModel = pkgs.fetchurl {
    name = "ggml-large-v3-turbo-q5_0.bin";
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/${hfRev}/ggml-large-v3-turbo-q5_0.bin";
    sha256 = "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2";
  };
in
{
  options.services.whisper-server = {
    enable = lib.mkEnableOption "whisper.cpp speech-to-text server";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8178;
      description = "Port on 127.0.0.1.";
    };

    path = lib.mkOption {
      type = lib.types.str;
      default = "/whisper/v1/audio/transcriptions";
      description = ''
        Where the transcription endpoint is served. Under /whisper so that
        agentgateway can route it next to the LLM's own /v1 paths; clients use
        the base URL https://gateway.<domain>/whisper/v1.
      '';
    };

    model = lib.mkOption {
      type = lib.types.path;
      default = defaultModel;
      defaultText = lib.literalMD "ggml-large-v3-turbo-q5_0.bin, pinned";
      description = "ggml model file.";
    };

    threads = lib.mkOption {
      type = lib.types.int;
      default = 6;
      description = "CPU threads (jupiter: Ryzen 5 2600, 6 cores).";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.whisper-server = {
      description = "whisper.cpp speech-to-text server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      # --convert turns any audio (webm from browsers, m4a from the Mac) into wav
      path = [ pkgs.ffmpeg-headless ];
      serviceConfig = {
        ExecStart = lib.escapeShellArgs [
          "${pkgs.whisper-cpp}/bin/whisper-server"
          "--host"
          "127.0.0.1"
          "--port"
          (toString cfg.port)
          "--model"
          cfg.model
          "--threads"
          (toString cfg.threads)
          "--language"
          "auto"
          "--inference-path"
          cfg.path
          "--convert"
        ];
        DynamicUser = true;
        # --convert writes temporary files in the working directory
        StateDirectory = "whisper-server";
        WorkingDirectory = "/var/lib/whisper-server";
        Restart = "on-failure";
        RestartSec = 5;
        # Never let a long recording starve the other services
        Nice = 5;
        MemoryMax = "4G";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
      };
    };
  };
}
