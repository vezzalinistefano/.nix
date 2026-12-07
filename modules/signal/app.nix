{
  name = "signal";
  package = "signal-desktop";
  cask = "signal";
  # nixpkgs builds Signal from source on Darwin (no binary cache, and the package
  # force-expires sending 90 days after release), so take the signed,
  # self-updating .app from Homebrew by default.
  default = "homebrew";
}
