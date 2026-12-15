{ ... }:
{
  imports = [ ../common ];

  networking.hostName = "SWS000135";

  # Remote Login, key-only (modules/openssh): callisto attaches to this Mac's herdr
  # with `herdr machine add stefanovezzalini@SWS000135.local --label SWS000135`
  services.openssh.enable = true;
}
