_: {
  # One flat strip along the top edge: workspaces, clock, and the laptop basics as
  # plain text labels. No pills, no rounding, no icons. Everything is drawn on base00,
  # the one background the Modus palette guarantees 7:1 against (modules/stylix).
  stylix.targets.waybar.addCss = false;
  programs.waybar = {
    enable = true;
    systemd.enable = true;
    style = ''
      * {
        border: none;
        border-radius: 0;
        min-height: 0;
        box-shadow: none;
      }

      window#waybar {
        background: @base00;
        border-bottom: 1px solid @base03;
        color: @base05;
      }

      tooltip {
        background: @base00;
        border: 1px solid @base03;
        color: @base05;
      }

      #clock,
      #mpris,
      #tray,
      #language,
      #network,
      #memory,
      #disk,
      #wireplumber,
      #backlight,
      #battery {
        padding: 0 8px;
      }

      /* Thin rules between the right-hand readings instead of rounded pills */
      #language,
      #network,
      #memory,
      #disk,
      #wireplumber,
      #backlight,
      #battery {
        border-left: 1px solid @base03;
      }

      #clock {
        font-weight: bold;
      }

      #mpris {
        color: @base04;
      }
      #mpris.playing {
        color: @base05;
      }

      #language {
        color: @base0C;
      }

      #memory.warning,
      #disk.warning,
      #network.disconnected,
      #battery.warning {
        color: @base0A;
      }
      #memory.critical,
      #disk.critical,
      #battery.critical:not(.charging) {
        background: @base08;
        color: @base00;
      }
      #battery.charging,
      #battery.plugged {
        color: @base0B;
      }
      #wireplumber.muted {
        color: @base04;
      }

      #tray > .passive {
        -gtk-icon-effect: dim;
      }

      /* Workspaces: plain numbers, the active one is a solid block */
      #workspaces button {
        color: @base04;
        padding: 0 8px;
      }
      #workspaces button:hover {
        background: @base02;
        color: @base05;
      }
      #workspaces button.active,
      #workspaces button.focused {
        background: @base0D;
        color: @base00;
      }
      #workspaces button.urgent {
        background: @base08;
        color: @base00;
      }
    '';
    settings.main = {
      layer = "top";
      position = "top";
      height = 24;
      spacing = 0;
      # The song sits on the left so the clock does not move when the title changes
      modules-left = [
        "hyprland/workspaces"
        "mpris"
      ];
      modules-center = [ "clock" ];
      modules-right = [
        "tray"
        "hyprland/language"
        "network"
        "memory"
        "disk"
        "wireplumber"
        "backlight"
        "battery"
      ];

      clock = {
        format = "{:%a %d %b  %H:%M}";
        tooltip = false;
      };
      # Current song from any player that speaks MPRIS; click to play/pause
      mpris = {
        format = "{status} {artist} - {title}";
        format-stopped = "";
        max-length = 50;
        tooltip-format = "{player}: {album}";
      };
      # Icons of apps that keep running after their window is closed
      tray = {
        icon-size = 14;
        spacing = 8;
      };
      "hyprland/language" = {
        format-it = "it";
        format-en = "us";
      };
      network = {
        format-wifi = "net {essid} {signalStrength}%";
        format-ethernet = "net eth";
        format-disconnected = "net offline";
        tooltip-format = "{ifname} {ipaddr}";
        # Click: pick a Wi-Fi network
        on-click = "alacritty -e nmtui";
      };
      # RAM in use / total; swap in the tooltip. Click: btop
      memory = {
        interval = 5;
        format = "mem {used:0.1f}/{total:0.0f}G";
        tooltip-format = "ram {percentage}%, swap {swapUsed:0.1f}/{swapTotal:0.0f}G";
        states = {
          warning = 80;
          critical = 92;
        };
        on-click = "alacritty -e btop";
      };
      # The root filesystem (home lives on it); the full numbers in the tooltip
      disk = {
        interval = 60;
        paths = [ "/" ];
        format = "disk {percentage_used}%";
        tooltip-format = "{used} used of {total} on {path}, {free} free";
        states = {
          warning = 80;
          critical = 92;
        };
      };
      wireplumber = {
        format = "vol {volume}%";
        format-muted = "vol muted";
        # Click: choose outputs and per-app volume
        on-click = "pavucontrol";
      };
      # Screen brightness, so the brightness keys show their effect
      backlight = {
        format = "bri {percent}%";
        tooltip = false;
      };
      battery = {
        format = "bat {capacity}%";
        format-charging = "chg {capacity}%";
        format-plugged = "ac {capacity}%";
        states = {
          warning = 20;
          critical = 10;
        };
      };
    };
  };
}
