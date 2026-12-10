# Wispr Flow: voice dictation with AI editing (https://wisprflow.ai).
# Not in nixpkgs and macOS/Windows only (no Linux build), so it is a cask on the Macs.
# Cloud service: needs an account, and Microphone + Accessibility permission on first launch.
_: {
  homebrew.casks = [ "wispr-flow" ];
}
