# Dictation (a home-made Wispr Flow)

Speak, and the text is typed where the cursor is. The audio is transcribed by
Whisper on jupiter and tidied by jupiter's local LLM: nothing leaves home.

| Where | Key |
| --- | --- |
| callisto | hold **Super+D**, talk, release |
| Macs | **Ctrl+Alt+D** to start, again to stop |
| Open WebUI | the microphone button |

## 0. How it is built

| Piece | Where |
| --- | --- |
| `services.whisper-server`: whisper.cpp, model large-v3-turbo (q5_0, pinned) on `127.0.0.1:8178` | `modules/whisper-server/default.nix` |
| Published as `/whisper/v1` behind the gateway key | `services.agentgateway.routes` ([jupiter-gateway.md](jupiter-gateway.md)) |
| `dictate start\|stop\|toggle`: record, transcribe, tidy (`local/qwen3-vl-4b`), type | `modules/dictate/default.nix` |
| Keys | `modules/hyprland/hyprland.lua`, `modules/skhd/default.nix` |
| The chat's microphone | `services.llm-chat.stt` |

Tier 1: nixpkgs' `whisper-cpp`, `pipewire`, `wtype`, `ffmpeg`.

## 1. Once

- callisto: nothing; the key comes from `secrets/callisto.yaml`.
- Macs: the gateway key in the Keychain (see [jupiter-gateway.md](jupiter-gateway.md) §1).
  The first recording asks for microphone access for skhd, and the paste needs
  skhd in Accessibility (already there). The Macs reach jupiter on the LAN only.
- Open WebUI already existed, so its audio settings live in the database: Admin
  Panel → Settings → Audio → Speech-to-Text: OpenAI, URL
  `https://gateway.jupiter.vezzalini.org/whisper/v1`, the gateway key.

## 2. Tuning

- Faster tidy-up, at the cost of privacy: `cleanupModel = "venice/deepseek-v4-1-flash"`
  in `modules/dictate`.
- No tidy-up: whatever the LLM fails to return, the raw transcript is typed instead.
- Logs: `journalctl -u whisper-server` on jupiter.
