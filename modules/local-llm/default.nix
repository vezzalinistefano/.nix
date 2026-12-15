# NixOS module: a small LLM on the host's CPU (llama.cpp's llama-server), for
# work whose text must never leave the machine: filing paperless documents
# (medical receipts and the like) and tidying dictation. Tier 1 of
# docs/wiki/adding-software.md (nixpkgs' services.llama-cpp, cached); the
# model files are pinned by Hugging Face commit and sha256.
#
#   imports = [ ../../modules/local-llm ];
#   services.local-llm.enable = true;
#
# OpenAI-compatible on 127.0.0.1; agentgateway serves it as local/<anything>.
# See docs/wiki/jupiter-local-llm.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.local-llm;
  # Qwen3-VL-4B-Instruct, Qwen's own GGUF build: good at structured
  # extraction (titles, tags, dates) in Italian and English, ~2.5 GB in Q4_K_M,
  # and it reads images (the mmproj file), for local OCR of hard scans later
  rev = "1cd86afb9a95c410a6038ab3b40d8b578c892266";
  hf =
    file: sha256:
    pkgs.fetchurl {
      name = file;
      url = "https://huggingface.co/Qwen/Qwen3-VL-4B-Instruct-GGUF/resolve/${rev}/${file}";
      inherit sha256;
    };
  model = hf "Qwen3VL-4B-Instruct-Q4_K_M.gguf" "66358cb18bb6b3b1b6675aa412c7a88ef01d228f481184d13668e5201c730a0a";
  mmproj = hf "mmproj-Qwen3VL-4B-Instruct-Q8_0.gguf" "30ba2c7dd3127a4561b6cba9d13d0f711c91bdb38742e2f56d73c8cb596bd06d";
in
{
  options.services.local-llm = {
    enable = lib.mkEnableOption "a local CPU LLM (llama.cpp) for private documents";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8180;
      description = "Port on 127.0.0.1.";
    };

    contextSize = lib.mkOption {
      type = lib.types.int;
      default = 16384;
      description = "Tokens of context: a long document plus the filing prompt.";
    };

    idleSleepSeconds = lib.mkOption {
      type = lib.types.int;
      default = 300;
      description = ''
        Unload the model after this many seconds without a request (it held
        about 6 GB of RAM around the clock). The next request loads it again,
        which adds some seconds to it. Health checks do not count as requests.
        -1 keeps it loaded.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.llama-cpp = {
      enable = true;
      settings = {
        host = "127.0.0.1";
        inherit (cfg) port;
        model = "${model}";
        mmproj = "${mmproj}";
        alias = "qwen3-vl-4b";
        ctx-size = cfg.contextSize;
        threads = 6;
        # One request at a time: the CPU is the limit, a queue is fairer
        parallel = 1;
        sleep-idle-seconds = cfg.idleSleepSeconds;
        # Qwen's recommended sampling for instruct use
        temp = 0.7;
        top-p = 0.8;
        top-k = 20;
      };
    };
    systemd.services.llama-cpp.serviceConfig = {
      # Background work: the chat, n8n and Whisper keep their CPU
      Nice = 10;
      MemoryMax = "6G";
      # The default 5 min wait after a crash is long for a small model
      RestartSec = lib.mkForce 10;
    };
  };
}
