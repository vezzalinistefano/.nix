# Local LLM on jupiter (private text stays home)

A small model on jupiter's CPU for anything private: paperless files medical
receipts and other documents with it, and dictation is tidied with it. Nothing
it reads leaves jupiter. The chat (Open WebUI) still talks to DeepSeek, Venice and
OpenRouter; pick `local/qwen3-vl-4b` there when a conversation is private.

| Piece | Where |
| --- | --- |
| `services.local-llm`: llama.cpp `llama-server` on `127.0.0.1:8180` | `modules/local-llm/default.nix` |
| Model: Qwen3-VL-4B-Instruct Q4_K_M + vision projector, pinned by HF commit and sha256 | same file |
| Served to clients as `local/<anything>` | `services.agentgateway.providers` ([jupiter-gateway.md](jupiter-gateway.md)) |

Tier 1 of [adding-software.md](adding-software.md): nixpkgs' `services.llama-cpp`.
It runs at `Nice=10` with at most 6 GB of RAM, one request at a time, so the chat,
n8n and Whisper keep their CPU. The model is not kept in memory: after 5 minutes
without a request (`services.local-llm.idleSleepSeconds`, llama-server's
`--sleep-idle-seconds`) it is unloaded, and the next request loads it again, which
adds some seconds to that request. The home page's health check does not wake it. Expect roughly half a minute to a couple of minutes
to file a long document, and a few seconds to tidy a dictated sentence.

- Logs: `journalctl -u llama-cpp`
- Try it: `curl -s 127.0.0.1:8180/v1/models` on jupiter
- A different model: change the two `hf` lines (file, sha256 from
  `https://huggingface.co/api/models/<repo>?blobs=true`) and the `rev`.
