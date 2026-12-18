{
  description = "NixOS & MacOs configuration of Stefano Vezzalini";

  inputs = {

    # This is the standard format for flake.nix. `inputs` are the dependencies of the flake,
    # Each item in `inputs` will be passed as a parameter to the `outputs` function after being pulled and built.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    # For MacOs
    darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };

    # home-manager, used for managing user configuration
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Manage neovim configurations and plugins from nix
    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Prebuilt, weekly nix-index database: programs.nix-index alone never builds one, so
    # the shell's command-not-found handler failed on a missing ~/.cache/nix-index/files
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative disk partitioning, used by nixos-anywhere to install NixOS hosts remotely
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Decrypts the secrets kept in ./secrets when a NixOS host is activated
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Hardware quirks per laptop model (callisto is a ThinkPad T480)
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Native Spotify client, not in nixpkgs. The Macs get it from the Homebrew tap
    # (modules/spotifast/darwin.nix); callisto builds this from source.
    spotifast = {
      url = "github:crmne/spotifast/v0.18.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Terminal workspace manager for AI coding agents, not packaged in nixpkgs.
    # nixpkgs is not followed: upstream needs zig_0_16 and a pinned rust toolchain
    herdr = {
      url = "github:herdrdev/herdr/v0.9.5";
    };

    # OMRON connect → Garmin Connect bridge (modules/health-hub), not in nixpkgs.
    # Upstream publishes no release tags: pinned to a commit, moved by hand.
    omramin = {
      url = "github:bugficks/omramin/f6b6623d640cbfd78dac0e2dcbf5e908e30ab93f";
      flake = false;
    };

    # Modus themes (WCAG AAA) for Neovim, my own port (modus-operandi/vivendi + variants).
    # Loaded by modules/nixvim/plugins/default.nix. Not a flake: plain plugin source.
    modus-nvim = {
      url = "github:vezzalinistefano/modus.nvim/v0.1.0";
      flake = false;
    };

    # Synaptics 06cb:009a fingerprint reader (callisto): libfprint has no driver for it.
    # Ships python-validity/open-fprintd and a TOD driver fork. nixpkgs is followed so the
    # TOD driver is built against the same libfprint the system loads it into.
    fingerprint-sensor = {
      url = "github:ahbnr/nixos-06cb-009a-fingerprint-sensor";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      darwin,
      home-manager,
      ...
    }:
    let
      # Everything below that is not a host exists for both platforms: the Macs cannot
      # build Linux, but they still evaluate, format and lint (and the reverse).
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # Every host shares ./home/common. The Macs also share ./hosts/common, and
      # ./hosts/<hostname> only holds their machine-specific overrides.
      mkDarwinHost =
        {
          hostname,
          system ? "aarch64-darwin",
          username ? "stefanovezzalini",
        }:
        darwin.lib.darwinSystem {
          inherit system;
          modules = [
            ./hosts/${hostname}
            inputs.nix-index-database.darwinModules.nix-index
            home-manager.darwinModules.home-manager
            {
              home-manager.useUserPackages = true;
              home-manager.users.${username}.imports = [
                ./home/common
                ./home/darwin
                ./home/work
              ];
              home-manager.backupFileExtension = "backup";
              home-manager.extraSpecialArgs = { inherit inputs; };
            }
          ];
        };

      # NixOS hosts keep their whole system configuration in ./hosts/<hostname>.
      # `desktop = false` is for headless servers: home/common plus home/server
      # instead of the Hyprland layer in home/linux.
      mkNixosHost =
        {
          hostname,
          system ? "x86_64-linux",
          username ? "sv",
          desktop ? true,
        }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs username; };
          modules = [
            ./hosts/${hostname}
            home-manager.nixosModules.home-manager
            {
              home-manager.useUserPackages = true;
              home-manager.users.${username}.imports = [
                ./home/common
              ]
              ++ (if desktop then [ ./home/linux ] else [ ./home/server ]);
              home-manager.backupFileExtension = "backup";
              home-manager.extraSpecialArgs = { inherit inputs; };
            }
          ];
        };
    in
    {
      darwinConfigurations = {
        "SWS000135" = mkDarwinHost { hostname = "SWS000135"; };
      };

      nixosConfigurations = {
        "callisto" = mkNixosHost { hostname = "callisto"; };
        "jupiter" = mkNixosHost {
          hostname = "jupiter";
          desktop = false;
        };
      };

      # `nix fmt` formats every .nix file in the repo with nixfmt, on both platforms
      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);

      # What `nix flake check` runs, and what CI gates `main` on before callisto
      # installs it: nothing here builds a host, so it stays fast on a laptop.
      checks = forAllSystems (pkgs: {
        format = pkgs.runCommand "format-check" { nativeBuildInputs = [ pkgs.nixfmt-tree ]; } ''
          cp -r ${self} ./src
          chmod -R u+w ./src
          cd ./src
          treefmt --ci --tree-root .
          touch $out
        '';
        scripts = pkgs.runCommand "scripts-check" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
          shellcheck ${self}/scripts/*.sh
          touch $out
        '';
        contrast = pkgs.runCommand "contrast-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
          cp ${self}/scripts/check-aaa-contrast.py .
          cp ${self}/modules/stylix/schemes/modus-vivendi.yaml ./dark.yaml
          cp ${self}/modules/stylix/schemes/modus-operandi.yaml ./light.yaml
          python3 check-aaa-contrast.py dark.yaml light.yaml
          touch $out
        '';
      });
    };
}
