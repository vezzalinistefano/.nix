{
  config,
  pkgs,
  lib,
  ...
}:
let
  # Wallpapers live in the home directory, not in the repo: they are megabytes of
  # copyrighted art, not configuration. Drop any 16:9 image in here (stills or gifs).
  dir = "${config.home.homeDirectory}/Pictures/Wallpapers";

  # Put the image the cache remembers back on every output. awww does not repaint
  # outputs that appear after an image was sent (its README says so), so this is
  # also what the hotplug watcher below runs.
  apply = pkgs.writeShellApplication {
    name = "wallpaper-apply";
    runtimeInputs = [
      pkgs.awww
      pkgs.coreutils
    ];
    text = ''
      cache="''${XDG_CACHE_HOME:-$HOME/.cache}/wallpaper"
      pick=$(cat "$cache" 2>/dev/null || true)
      if [ -z "$pick" ] || [ ! -f "$pick" ]; then
        echo "wallpaper-apply: nothing remembered in $cache" >&2
        exit 1
      fi

      # Right after login the daemon has the socket but no output yet: wait for it
      for _ in $(seq 20); do
        awww query >/dev/null 2>&1 && break
        sleep 0.25
      done

      awww img "$pick" \
        --transition-type grow \
        --transition-pos 0.5,1.0 \
        --transition-duration 1.4 \
        --transition-fps 60
    '';
  };

  # Pick one at random, with a transition, and remember it so a re-run moves on
  next = pkgs.writeShellApplication {
    name = "wallpaper-next";
    runtimeInputs = [
      pkgs.coreutils
      apply
    ];
    text = ''
      dir=${lib.escapeShellArg dir}

      shopt -s nullglob nocaseglob
      files=("$dir"/*.jpg "$dir"/*.jpeg "$dir"/*.png "$dir"/*.webp "$dir"/*.gif)
      if [ "''${#files[@]}" -eq 0 ]; then
        echo "wallpaper-next: no images in $dir" >&2
        exit 1
      fi

      cache="''${XDG_CACHE_HOME:-$HOME/.cache}/wallpaper"
      last=$(cat "$cache" 2>/dev/null || true)
      pick=$last
      while [ "$pick" = "$last" ] && [ "''${#files[@]}" -gt 1 ]; do
        pick="''${files[RANDOM % ''${#files[@]}]}"
      done

      mkdir -p "$(dirname "$cache")"
      printf '%s\n' "$pick" > "$cache"
      echo "$pick"
      exec wallpaper-apply
    '';
  };

  # Hyprland announces hotplugged outputs on its second socket. The daemon only
  # paints the outputs that exist when an image arrives, so a monitor connected
  # later stays black until the next rotation: put the remembered image back.
  watch = pkgs.writeShellApplication {
    name = "wallpaper-watch-outputs";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.socat
      apply
      next
    ];
    text = ''
      runtime=''${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set}

      # Hyprland imports its signature into the user manager; fall back to the most
      # recent socket under the runtime directory if it is not there
      if [ -n "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
        sock="$runtime/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock"
      else
        sock=$(find "$runtime/hypr" -mindepth 2 -maxdepth 2 -name .socket2.sock \
          -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n1 | cut -d' ' -f2-)
      fi

      if [ ! -S "$sock" ]; then
        echo "wallpaper-watch-outputs: no Hyprland socket at ''${sock:-<none>}" >&2
        exit 1
      fi

      socat -U - "UNIX-CONNECT:$sock" | while IFS= read -r event; do
        case "$event" in
          monitoradded*)
            # Give the daemon a moment to see the new wl_output, then repaint all
            sleep 1
            wallpaper-apply || wallpaper-next || true
            ;;
        esac
      done
    '';
  };

  # Browse the folder and pick one: wallpaper-pick (Super+Shift+W). Images that were
  # quarantined into _out/ stay listed and move back into rotation when picked.
  pick = pkgs.writeShellApplication {
    name = "wallpaper-pick";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.fuzzel
      apply
    ];
    text = ''
      dir=${lib.escapeShellArg dir}
      cache="''${XDG_CACHE_HOME:-$HOME/.cache}/wallpaper"

      shopt -s nullglob nocaseglob
      list=()
      for f in "$dir"/*.jpg "$dir"/*.jpeg "$dir"/*.png "$dir"/*.webp "$dir"/*.gif \
        "$dir"/_out/*.jpg "$dir"/_out/*.jpeg "$dir"/_out/*.png "$dir"/_out/*.webp "$dir"/_out/*.gif; do
        list+=("''${f#"$dir"/}")
      done
      if [ "''${#list[@]}" -eq 0 ]; then
        echo "wallpaper-pick: no images in $dir" >&2
        exit 1
      fi

      choice=$(printf '%s\n' "''${list[@]}" | fuzzel --dmenu --prompt 'wallpaper> ' --width 50) || exit 0
      [ -n "$choice" ] || exit 0

      case "$choice" in
        _out/*)
          mv "$dir/$choice" "$dir/"
          choice="''${choice#_out/}"
          ;;
      esac

      file="$dir/$choice"
      if [ ! -f "$file" ]; then
        echo "wallpaper-pick: $file is gone" >&2
        exit 1
      fi

      mkdir -p "$(dirname "$cache")"
      printf '%s\n' "$file" > "$cache"
      exec wallpaper-apply
    '';
  };

  # Grow the collection: wallpaper-fetch "snowy mountains" 10
  #
  # Defaults stay away from the pin-up look: general/digital art instead of the
  # anime category (which even at purity=100 is mostly blushing girls in lingerie),
  # most-favourited-of-the-hotlist sorted, 16:9, full HD at least.
  #
  #   -c categories  Wallhaven bitmask General/Anime/People: 100 general (default),
  #                  010 anime, 001 people, 101 general+people, 110 general+anime
  #   -p purity      100 safe (default), 110 safe+sketchy, 111 everything,
  #                  010 sketchy, 001 nsfw
  #   -s sorting     toplist (default), favorites, hot, views, random, date_added
  #   -r topRange    toplist window, default 3M (1d, 1w, 1M, 3M, 6M, 1y)
  fetch = pkgs.writeShellApplication {
    name = "wallpaper-fetch";
    runtimeInputs = [
      pkgs.curl
      pkgs.jq
    ];
    text = ''
      dir=${lib.escapeShellArg dir}
      categories=100
      purity=100
      sorting=toplist
      topRange=3M

      usage() {
        echo "usage: wallpaper-fetch [-c categories] [-p purity] [-s sorting] [-r topRange] <search terms> [count]" >&2
      }

      while getopts ':c:p:s:r:' opt; do
        case "$opt" in
          c) categories=$OPTARG ;;
          p) purity=$OPTARG ;;
          s) sorting=$OPTARG ;;
          r) topRange=$OPTARG ;;
          *) usage; exit 1 ;;
        esac
      done
      shift $((OPTIND - 1))

      query="''${1:-}"
      if [ -z "$query" ]; then
        usage
        exit 1
      fi
      count="''${2:-8}"

      url="https://wallhaven.cc/api/v1/search?categories=$categories&purity=$purity"
      [ "$sorting" = toplist ] && url="$url&topRange=$topRange"
      url="$url&sorting=$sorting"

      echo "wallpaper-fetch: $query (categories=$categories purity=$purity sorting=$sorting)"
      mkdir -p "$dir"
      encoded=$(jq -rn --arg q "$query" '$q|@uri')
      curl -sf "$url&q=$encoded&atleast=1920x1080&ratios=16x9" \
        | jq -r --argjson n "$count" '.data[:$n][] | .path' \
        | while read -r url; do
            echo "-> ''${url##*/}"
            curl -sfL -O --output-dir "$dir" "$url"
          done
    '';
  };
in
{
  # Wallpaper daemon; the ExecStartPost below puts a random one up when it starts.
  # `-` so an empty folder warns instead of taking the daemon down with it.
  services.awww.enable = true;
  systemd.user.services.awww.Service.ExecStartPost = [ "-${lib.getExe next}" ];

  # Repaint the wallpaper when a monitor is plugged in, instead of leaving it black
  # until the next rotation. PartOf the session so it dies with Hyprland; the daemon
  # is started first by awww.service, and the script waits for it anyway.
  systemd.user.services.wallpaper-watch = {
    Unit = {
      Description = "Put the wallpaper on hotplugged monitors";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    Service = {
      ExecStart = lib.getExe watch;
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Move on to another wallpaper every five minutes (and once five minutes
  # after login, since the daemon already picked one at start).
  systemd.user.services.wallpaper-rotate = {
    Unit.Description = "Pick the next wallpaper";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe next;
    };
  };

  systemd.user.timers.wallpaper-rotate = {
    Unit.Description = "Rotate the wallpaper every five minutes";
    Timer = {
      OnBootSec = "5min";
      OnUnitActiveSec = "5min";
      Unit = "wallpaper-rotate.service";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  home.activation.awwwWallpapers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p ${lib.escapeShellArg dir}
  '';

  home.packages = [
    next
    pick
    fetch
  ];
}
