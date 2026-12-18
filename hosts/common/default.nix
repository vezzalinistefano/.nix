{
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ./homebrew.nix
    ./tailscale.nix
    ../../modules/skhd
    ../../modules/launcher/darwin.nix
    ../../modules/openssh
    ../../modules/brave/darwin.nix
    ../../modules/ghostty/darwin.nix
    ../../modules/dbeaver/darwin.nix
    ../../modules/rectangle/darwin.nix
    ../../modules/signal/darwin.nix
    ../../modules/sioyek/darwin.nix
    ../../modules/slack/darwin.nix
    ../../modules/spotify/darwin.nix
    ../../modules/spotifast/darwin.nix
    ../../modules/telegram-desktop/darwin.nix
    ../../modules/thunderbird/darwin.nix
    ../../modules/utm/darwin.nix
    ../../modules/wispr-flow/darwin.nix
    ../../modules/yubikey/darwin.nix
  ];

  # enable flakes globally
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nix.settings.trusted-users = [ "stefanovezzalini" ];

  nixpkgs = {
    config = {
      allowUnfree = true;
    };
  };

  # Use this instead of services.nix-daemon.enable if you
  # don't wan't the daemon service to be managed for you.
  # nix.useDaemon = true;
  nix.enable = true;

  nix.package = pkgs.nix;

  # The database comes from the nix-index-database flake input (see flake.nix)
  programs.nix-index.enable = true;

  # boot.loader.grub.configurationLimit = 10;
  # do garbage collection weekly to keep disk usage low
  nix.gc = {
    automatic = lib.mkDefault true;
    options = lib.mkDefault "--delete-older-than 7d";
  };

  # Manual optimise storage: nix-store --optimise
  # https://nixos.org/manual/nix/stable/command-ref/conf-file.html#conf-auto-optimise-store
  nix.optimise.automatic = true;

  # The application firewall is not set here: these Macs are managed, and MDM owns it
  # (socketfilterfw refuses changes with "cannot be modified ... on managed Mac computers").

  # Add ability to used TouchID for sudo authentication
  security.pam.services.sudo_local = {
    enable = true;
    touchIdAuth = true;
    reattach = true;
  };

  # macOS has one scroll setting for mouse and trackpad. Keep natural scrolling on for the
  # trackpad and let LinearMouse (modules/linearmouse) reverse the mouse only, so the wheel
  # scrolls the traditional way.
  system.defaults.NSGlobalDomain."com.apple.swipescrolldirection" = true;

  # Keep Italian - Pro and add U.S. International - PC (dead keys: ' + e = é, ` + a = à, " + u = ü).
  # Switch layouts with Ctrl+Space or the menu bar; takes effect after logging out and in.
  system.defaults.CustomUserPreferences."com.apple.HIToolbox".AppleEnabledInputSources = [
    {
      InputSourceKind = "Keyboard Layout";
      "KeyboardLayout ID" = 223;
      "KeyboardLayout Name" = "Italian - Pro";
    }
    {
      InputSourceKind = "Keyboard Layout";
      "KeyboardLayout ID" = 15000;
      "KeyboardLayout Name" = "USInternational-PC";
    }
    {
      "Bundle ID" = "com.apple.CharacterPaletteIM";
      InputSourceKind = "Non Keyboard Input Method";
    }
  ];

  # Set your time zone.
  # comment this due to the issue:
  #   https://github.com/LnL7/nix-darwin/issues/359
  # time.timeZone = "Asia/shanghai";

  # Apps
  # `home-manager` currently has issues adding them to `~/Applications`
  # Issue: https://github.com/nix-community/home-manager/issues/1341
  environment.systemPackages = with pkgs; [
    neovim
    git
  ];

  environment.variables = {
    EDITOR = "nvim";
    GOPATH = "/Users/stefanovezzalini/go";
    NIXPATH = "/etc/nix-darwin";
    GOPRIVATE = "gitlab.com/iungo/*";
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.stefanovezzalini = {
    home = "/Users/stefanovezzalini";
    description = "stefanovezzalini";

    # set user's default shell back to zsh
    #    `chsh -s /bin/zsh`
    # DO NOT change the system's default shell to nushell! it will break some apps!
    # It's better to change only starship/alacritty/vscode's shell to nushell!
  };

  # Create /etc/zshrc that loads the nix-darwin environment.
  # this is required if you want to use darwin's default shell - zsh
  programs.zsh.enable = true;
  environment.shells = [
    pkgs.zsh
  ];

  system.stateVersion = 6;
  system.primaryUser = "stefanovezzalini";
}
