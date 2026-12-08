# Bug bounty recon tools (ProjectDiscovery), all tier 1 of
# docs/wiki/adding-software.md: in nixpkgs, free, cached.
# nixpkgs' `httpx` is ProjectDiscovery's HTTP prober, not the Python library
# (that one is python3Packages.httpx and does not ship this binary).
# nuclei downloads its templates to ~/nuclei-templates on first run
# (`nuclei -update-templates` to refresh them).
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    subfinder
    httpx
    nuclei
  ];
}
