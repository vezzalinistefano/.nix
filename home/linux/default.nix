# Linux desktop user configuration (on top of ../common): Hyprland and the few
# pieces around it, plus the GUI apps the Macs get through the switchable apps.
{ config, pkgs, ... }:
{
  imports = [
    ../../modules/awww
    ../../modules/update-reminder
    ../../modules/claude-code
    ../../modules/dictate
    ../../modules/direnv
    ../../modules/feather
    ../../modules/fuzzel
    ../../modules/gpg-agent
    ../../modules/gpg-tui
    ../../modules/hyprland
    ../../modules/hyprpolkitagent
    ../../modules/hyprlock
    ../../modules/librewolf
    ../../modules/mako
    ../../modules/nautilus
    ../../modules/opencode
    # `opencode-jupiter`: the terminal UI against jupiter's opencode server
    ../../modules/opencode-jupiter
    ../../modules/spotifast
    ../../modules/udiskie
    ../../modules/vscodium
    ../../modules/waybar
    ../../modules/yubikey
  ];

  # One pointer theme and size everywhere (otherwise each toolkit picks its own)
  stylix.cursor = {
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 24;
  };
  gtk.iconTheme = {
    package = pkgs.adwaita-icon-theme;
    name = "Adwaita";
  };
  # Tell apps and websites whether the desktop is dark; the "light" specialisation
  # (hosts/callisto/theme.nix) flips stylix.polarity, so follow it here
  dconf.settings."org/gnome/desktop/interface".color-scheme =
    if config.stylix.polarity == "light" then "prefer-light" else "prefer-dark";

  # Notification at 15% battery, again at 8%. -i: the removable BAT1 reports no
  # energy_full while it is empty, which otherwise aborts the daemon at start.
  services.batsignal = {
    enable = true;
    extraArgs = [
      "-i"
      "-w"
      "15"
      "-c"
      "8"
      "-d"
      "4"
    ];
  };

  home.packages = with pkgs; [
    btop
    # Hardware: firmware updates through fwupd, battery health and history through
    # upower, and a whole-system overview (sensors, BIOS, devices)
    gnome-firmware
    gnome-power-manager
    hardinfo2
    pavucontrol
    signal-desktop
    sioyek
    telegram-desktop
  ];

  home.stateVersion = "26.05";
}
