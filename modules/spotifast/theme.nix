# Modus theme for Spotifast (a Homebrew cask, so stylix cannot reach it).
# The two JSON files use the palettes of modules/stylix/schemes. Spotifast has one
# custom-theme slot, not a light/dark pair: the Macs use Vivendi; Operandi is
# installed too and can be picked in Settings.
{ lib, pkgs, ... }:
let
  dir = "$HOME/Library/Application Support/me.paolino.spotifast";
in
{
  # Real files, not symlinks, like herdr's config; settings.json is the app's own
  # file, so only the two theme keys are touched, and only while the app is closed
  # (it rewrites the file on exit).
  home.activation.spotifastTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    spDir="${dir}"
    if [ -d "$spDir" ]; then
      run mkdir -p "$spDir/themes"
      run install -m 644 ${./modus-vivendi.json} "$spDir/themes/Modus Vivendi.json"
      run install -m 644 ${./modus-operandi.json} "$spDir/themes/Modus Operandi.json"
      if [ -f "$spDir/settings.json" ] && ! /usr/bin/pgrep -xq Spotifast; then
        cur=$(${pkgs.jq}/bin/jq -r '.custom_theme // ""' "$spDir/settings.json")
        if [ "$cur" != "Modus Vivendi.json" ]; then
          tmp=$(mktemp "$spDir/.settings.XXXXXX")
          # the cache holds the old palette; the app rebuilds it from the file
          ${pkgs.jq}/bin/jq '.custom_theme = "Modus Vivendi.json" | del(.custom_theme_cache)' \
            "$spDir/settings.json" > "$tmp" && run mv "$tmp" "$spDir/settings.json" || rm -f "$tmp"
        fi
      else
        verboseEcho "spotifast: settings.json missing or app running, theme not selected"
      fi
    fi
  '';
}
