{
  config,
  pkgs,
  ...
}:
let
  user = config.system.primaryUser;

  # Apps symlinked by home-manager are not registered with LaunchServices, so
  # `open -a Ghostty` can't find the nix build: open it by store path instead.
  # The Homebrew cask lives in /Applications and is found by name.
  ghostty =
    if config.apps.ghostty.source == "nix" then
      ''"${pkgs.ghostty-bin}/Applications/Ghostty.app"''
    else
      "Ghostty";

  # Focus Ghostty if a herdr client is already attached, otherwise open a new
  # Ghostty window running herdr (it attaches to the persistent session, or starts it).
  # herdr comes from home-manager (modules/herdr), so use its per-user profile path.
  ghostty-herdr = pkgs.writeShellScript "ghostty-herdr" ''
    herdr="/etc/profiles/per-user/${user}/bin/herdr"

    # herdr is exec'd without a login shell, so TERMINFO_DIRS (set by /etc/zshrc) is
    # missing and it can't find xterm-ghostty ("missing or unsuitable terminal")
    export TERMINFO_DIRS="/etc/profiles/per-user/${user}/share/terminfo:/run/current-system/sw/share/terminfo"

    # A client's command line ends in "herdr"; the background server's ends in "server"
    if /bin/ps -axo command= | /usr/bin/grep -Eq '(^|/)herdr$'; then
      exec /usr/bin/open -a ${ghostty}
    fi

    exec /usr/bin/open -na ${ghostty} --args -e "$herdr"
  '';

  # Minimal app launcher, the macOS stand-in for fuzzel: list the .app bundles, pick
  # one in choose (a bare fuzzy picker, https://github.com/chipsenkbeil/choose), open it.
  # Opened by path, not by name, so nix-installed apps (not registered with
  # LaunchServices, see above) start too.
  launcher = pkgs.writeShellScript "launcher" ''
    dirs=(
      /Applications /Applications/Utilities
      /System/Applications /System/Applications/Utilities
      "/Applications/Nix Apps" "$HOME/Applications" "$HOME/Applications/Home Manager Apps"
    )
    apps=$(/usr/bin/find "''${dirs[@]}" -maxdepth 1 -name '*.app' 2>/dev/null)

    pick=$(printf '%s\n' "$apps" | /usr/bin/sed 's|.*/||; s|\.app$||' | /usr/bin/sort -u \
      | ${pkgs.choose-gui}/bin/choose)
    [ -n "$pick" ] || exit 0

    # First path ending in "/<pick>.app" (awk, so names with regex characters match literally)
    path=$(printf '%s\n' "$apps" | /usr/bin/awk -v n="/$pick.app" \
      'substr($0, length($0) - length(n) + 1) == n { print; exit }')
    exec /usr/bin/open "$path"
  '';
in
{
  services = {
    skhd = {
      enable = true;
      # skhd needs Accessibility permission: System Settings > Privacy & Security
      # > Accessibility > allow skhd (prompted on first launch).
      skhdConfig = ''
        # Ghostty running herdr
        cmd + alt - return : ${ghostty-herdr}

        # App launcher (choose). On trial next to Raycast, which keeps cmd - space
        alt - space : ${launcher}
      '';
    };
  };
}
