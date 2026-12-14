{
  config,
  pkgs,
  ...
}:
let
  user = config.system.primaryUser;

  # Apps symlinked by home-manager are not registered with LaunchServices, so
  # `open -a Alacritty` can't find the nix build: open it by store path instead.
  # Alacritty comes from home-manager (modules/alacritty, programs.alacritty).
  alacritty = ''"${pkgs.alacritty}/Applications/Alacritty.app"'';

  # Focus Alacritty if a herdr client is already attached, otherwise open a new
  # Alacritty window running herdr (it attaches to the persistent session, or starts it).
  # herdr comes from home-manager (modules/herdr), so use its per-user profile path.
  alacritty-herdr = pkgs.writeShellScript "alacritty-herdr" ''
    herdr="/etc/profiles/per-user/${user}/bin/herdr"

    # herdr is exec'd without a login shell, so TERMINFO_DIRS (set by /etc/zshrc) is
    # missing and it can't find the terminal's entry ("missing or unsuitable terminal")
    export TERMINFO_DIRS="/etc/profiles/per-user/${user}/share/terminfo:/run/current-system/sw/share/terminfo"

    # A client's command line ends in "herdr"; the background server's ends in "server"
    if /bin/ps -axo command= | /usr/bin/grep -Eq '(^|/)herdr$'; then
      exec /usr/bin/open -a ${alacritty}
    fi

    exec /usr/bin/open -na ${alacritty} --args -e "$herdr"
  '';
in
{
  services = {
    skhd = {
      enable = true;
      # skhd needs Accessibility permission: System Settings > Privacy & Security
      # > Accessibility > allow skhd (prompted on first launch).
      skhdConfig = ''
        # Alacritty running herdr
        cmd + alt - return : ${alacritty-herdr}
        # Dictation to jupiter's Whisper (modules/dictate): press, talk, press again
        ctrl + alt - d : /etc/profiles/per-user/${user}/bin/dictate toggle
      '';
    };
  };
}
