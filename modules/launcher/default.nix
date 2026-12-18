{ lib, ... }:
# The launcher of the Macs (Sol), user half: frees Cmd+Space for it. The app is the
# Homebrew cask in ./darwin.nix. See docs/wiki/mac-launcher.md
let
  # "Show Spotlight search" (symbolic hotkey 64) off, so Sol can take Cmd+Space
  spotlightOff = "<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>1048576</integer></array><key>type</key><string>standard</string></dict></dict>";
in
{
  # -dict-add changes this one hotkey and leaves the others as they are
  home.activation.spotlightHotkeyOff = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 64 '${spotlightOff}'
    run /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
  '';
}
