# home-manager module: push-to-talk dictation against jupiter's Whisper, a
# home-made Wispr Flow. `dictate start` records the microphone, `dictate stop`
# sends the clip to https://gateway.<domain>/whisper/v1 (modules/whisper-server
# behind modules/agentgateway), lets a cheap LLM remove filler words and fix
# punctuation, and types the result where the cursor is.
#   callisto: hold Super+D (modules/hyprland), release to type
#   Macs:     ctrl+alt+D to start, again to stop (modules/skhd)
# The gateway key: /run/secrets/agentgateway-client-key on callisto (sops), the
# login Keychain on the Macs (service "agentgateway"). See
# docs/wiki/jupiter-dictation.md.
{
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  gateway = "https://gateway.jupiter.vezzalini.org";
  # jupiter's own CPU model (modules/local-llm): what you dictate stays home.
  # A few seconds slower than a cloud model; "venice/deepseek-v4-1-flash" is
  # the fast alternative if that ever matters more than privacy.
  cleanupModel = "local/qwen3-vl-4b";
  prompt = ''
    You clean up dictated text. Remove filler words, false starts and
    repetitions; fix punctuation, capitalisation and obvious mis-hearings.
    Keep the speaker's language (Italian or English, sometimes mixed), words
    and meaning; never answer, summarise or add anything. Reply with the
    cleaned text only.
  '';

  dictate = pkgs.writeShellApplication {
    name = "dictate";
    runtimeInputs =
      with pkgs;
      [
        curl
        jq
        coreutils
      ]
      ++ (
        if isDarwin then
          [ ffmpeg-headless ]
        else
          [
            pipewire
            wtype
            libnotify
          ]
      );
    text = ''
      dir="''${XDG_RUNTIME_DIR:-''${TMPDIR:-/tmp}}/dictate"
      mkdir -p "$dir"
      wav="$dir/clip.wav"
      pidf="$dir/rec.pid"

      say() {
        ${
          if isDarwin then
            ''/usr/bin/osascript -e "display notification \"$1\" with title \"Dictation\"" >/dev/null 2>&1 || true''
          else
            ''notify-send -t 1500 -h string:x-canonical-private-synchronous:dictate Dictation "$1" || true''
        }
      }

      key() {
        ${
          if isDarwin then
            "/usr/bin/security find-generic-password -s agentgateway -w"
          else
            "cat /run/secrets/agentgateway-client-key"
        }
      }

      start() {
        [ -e "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null && return 0
        rm -f "$wav"
        ${
          if isDarwin then
            ''ffmpeg -loglevel quiet -f avfoundation -i ":default" -ac 1 -ar 16000 "$wav" </dev/null &''
          else
            ''pw-record --rate 16000 --channels 1 "$wav" &''
        }
        echo $! >"$pidf"
        say "Listening…"
      }

      stop() {
        [ -e "$pidf" ] || return 0
        pid=$(cat "$pidf")
        rm -f "$pidf"
        kill -INT "$pid" 2>/dev/null || true
        # Wait for the recorder to finish the file
        while kill -0 "$pid" 2>/dev/null; do sleep 0.05; done
        # Under ~0.3 s: a stray tap, nothing to send
        [ "$(stat -c %s "$wav" 2>/dev/null || echo 0)" -gt 10000 ] || exit 0

        k=$(key)
        raw=$(curl -sf --max-time 60 -H "Authorization: Bearer $k" \
          -F file=@"$wav" -F response_format=json \
          "${gateway}/whisper/v1/audio/transcriptions" | jq -r '.text // empty' | sed 's/^ *//')
        [ -n "$raw" ] || { say "Nothing heard (or jupiter unreachable)"; exit 1; }

        # Cleanup is a nicety: on any failure, type the raw text
        text=$(jq -n --arg m "${cleanupModel}" --arg p "${prompt}" --arg t "$raw" \
          '{model: $m, temperature: 0, messages: [{role: "system", content: $p}, {role: "user", content: $t}]}' |
          curl -sf --max-time 30 -H "Authorization: Bearer $k" -H "Content-Type: application/json" \
            -d @- "${gateway}/v1/chat/completions" | jq -r '.choices[0].message.content // empty') || true
        [ -n "$text" ] || text=$raw

        ${
          if isDarwin then
            ''
              printf '%s' "$text" | /usr/bin/pbcopy
              /usr/bin/osascript -e 'tell application "System Events" to keystroke "v" using command down'
            ''
          else
            ''wtype -- "$text"''
        }
      }

      case "''${1:-toggle}" in
        start) start ;;
        stop) stop ;;
        toggle) if [ -e "$pidf" ]; then stop; else start; fi ;;
        *) echo "usage: dictate [start|stop|toggle]" >&2; exit 2 ;;
      esac
    '';
  };
in
{
  home.packages = [ dictate ];
}
