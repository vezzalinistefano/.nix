{
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  # Saved SSH machines, the same list on every host (each one skips itself), so
  # the herdr sidebar shows all of them next to Local. Keyed by networking.hostName.
  # A target only connects if this host's SSH key is authorized there
  # (users.users.<name>.openssh.authorizedKeys.keys in the target's host config).
  machines = {
    jupiter = "sv@jupiter.vezzalini.org"; # LAN, and anywhere through Tailscale
    callisto = "sv@callisto.local"; # avahi: LAN only
  };

  # herdr wants a 32 hex char id; derive it from the label so it never changes
  managed = lib.mapAttrsToList (label: target: {
    id = builtins.substring 0 32 (builtins.hashString "sha256" "herdr-machine:${label}");
    inherit label target;
    session = "default";
    enabled = true;
  }) (lib.filterAttrs (name: _: name != osConfig.networking.hostName) machines);

  # Merged into herdr's catalog rather than owning it: herdr rewrites the file
  # (machine add/rename/disable) and refuses to write through a symlink. A managed
  # entry replaces any profile with the same id, label or target; its enabled flag
  # survives (`herdr machine disable` sticks); profiles added by hand stay.
  mergeMachines = pkgs.writeText "herdr-merge-machines.jq" ''
    ($managed | map(.id)) as $ids
    | ($managed | map(.label)) as $labels
    | ($managed | map(.target)) as $targets
    | (.ssh // []) as $old
    | .version = 1
    | .ssh = (
        [ $old[]
          | select(.id as $x | $ids | index($x) | not)
          | select(.label as $x | $labels | index($x) | not)
          | select(.target as $x | $targets | index($x) | not) ]
        + [ $managed[] | . as $m
            | .enabled = ([ $old[] | select(.id == $m.id) | .enabled ] | if length > 0 then .[0] else true end) ]
      )
  '';
in
{
  home.packages = [
    inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.herdr
  ];

  # config.toml stays a writable file because herdr rewrites it (onboarding, Settings
  # UI), but the repo copy wins: every switch after ./config.toml changed replaces the
  # live file (the previous one is kept as config.toml.bak) and reloads a running
  # server, which keeps panes and agents. Changes made in Settings last until the
  # next change of the repo copy: put the ones worth keeping in ./config.toml.
  # Plugins are installed imperatively (pinned refs):
  #   herdr plugin install paulbkim-dev/vim-herdr-navigation --yes
  #   herdr plugin install thanhdat77/herdr-navigator --ref v0.3.6 --yes
  #   herdr plugin install persiyanov/herdr-reviewr --ref v0.52.2 --yes
  # vim-herdr-navigation's shell passthrough (Ctrl+L/K stay with the shell) comes
  # from HERDR_NAV_PASSTHROUGH_RE, set in modules/hyprland for the greetd session.
  home.activation.herdrConfigSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    herdrLive="$HOME/.config/herdr/config.toml"
    # Remembers which repo copy was installed last (its store path changes with its content)
    herdrStamp="''${XDG_STATE_HOME:-$HOME/.local/state}/herdr/config-seed"
    if [ ! -e "$herdrLive" ] || [ "$(cat "$herdrStamp" 2>/dev/null)" != "${./config.toml}" ]; then
      run mkdir -p "$HOME/.config/herdr" "$(dirname "$herdrStamp")"
      if [ -e "$herdrLive" ] && ! cmp -s "$herdrLive" ${./config.toml}; then
        run cp -p "$herdrLive" "$herdrLive.bak"
      fi
      run install -m 644 ${./config.toml} "$herdrLive"
      run sh -c 'printf "%s\n" "$1" > "$2"' sh "${./config.toml}" "$herdrStamp"
      run ${
        inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.herdr
      }/bin/herdr server reload-config >/dev/null 2>&1 || true
    fi
  '';

  # Tabs named like tmux's automatic-rename (directory at a prompt, program while it
  # runs; a name set by hand sticks). Details in autoname.zsh.
  programs.zsh.initContent = lib.mkAfter ''
    source ${pkgs.replaceVars ./autoname.zsh { jq = "${pkgs.jq}/bin/jq"; }}
  '';

  # Saved machines (`herdr machine list`), see `machines` above
  home.activation.herdrMachines = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    herdrDir="''${XDG_STATE_HOME:-$HOME/.local/state}/herdr/client"
    herdrFile="$herdrDir/endpoints.json"
    run mkdir -p "$herdrDir"
    if [ -e "$herdrFile" ]; then
      herdrOld=$(cat "$herdrFile")
    else
      herdrOld='{"version":1,"ssh":[]}'
    fi
    if herdrNew=$(printf '%s' "$herdrOld" | ${pkgs.jq}/bin/jq \
        --argjson managed ${lib.escapeShellArg (builtins.toJSON managed)} \
        -f ${mergeMachines}); then
      if [ "$herdrNew" != "$herdrOld" ]; then
        herdrTmp=$(mktemp "$herdrDir/.endpoints.XXXXXX")
        printf '%s\n' "$herdrNew" > "$herdrTmp"
        run chmod 600 "$herdrTmp"
        run mv "$herdrTmp" "$herdrFile"
      fi
    else
      warnEcho "herdr: $herdrFile is not valid JSON, saved machines left unchanged"
    fi
  '';
}
