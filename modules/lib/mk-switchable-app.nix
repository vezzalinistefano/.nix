# Builds the two halves of an app that can be installed either by nix or by Homebrew.
# The switch is the darwin option `apps.<name>.source`; override it per host with
#   apps.<name>.source = "nix" | "homebrew" | "external";
# "external" installs nothing: something else (the company MDM) puts the app in /Applications,
# and a second copy with the same bundle ID breaks its macOS notifications.
#
# `home`   -> home-manager module, installs the nixpkgs package when source == "nix"
# `darwin` -> nix-darwin module, declares the option and adds the cask when source == "homebrew"
{
  name,
  package ? name,
  cask ? name,
  default ? "nix",
}:
{
  darwin =
    { config, lib, ... }:
    {
      options.apps.${name}.source = lib.mkOption {
        type = lib.types.enum [
          "nix"
          "homebrew"
          "external"
        ];
        inherit default;
        description = "Where ${name} is installed from; \"external\" means not by this flake (e.g. the company MDM).";
      };

      config = lib.mkIf (config.apps.${name}.source == "homebrew") {
        homebrew.casks = [ cask ];
      };
    };

  home =
    {
      pkgs,
      lib,
      osConfig,
      ...
    }:
    {
      # `apps.<name>` only exists on nix-darwin; elsewhere this half installs nothing
      home.packages = lib.optional (
        pkgs.stdenv.hostPlatform.isDarwin && osConfig.apps.${name}.source == "nix"
      ) pkgs.${package};
    };
}
