{ pkgs, ... }:
{
  home.packages = with pkgs; [
    auth0-cli
  ];
}
