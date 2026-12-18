# Nix-Darwin Personal Configuration

**ABOUTME:** Comprehensive nix-darwin configuration for macOS (plus one NixOS laptop) with home-manager integration, nixvim, and development environments.

This is Stefano Vezzalini's personal nix-darwin configuration managing macOS system settings, user environments, and development tools through Nix flakes.

## Architecture Overview

### Core Components
- **nix-darwin**: macOS system configuration management
- **home-manager**: User environment and dotfiles management  
- **nixvim**: Neovim configuration through Nix
- **stylix**: System-wide theming and aesthetics
- **flakes**: Modular development environments

### Directory Structure
```
├── flake.nix                    # Main flake configuration
├── hosts/common/                # System configuration shared by the Macs
├── hosts/<HOSTNAME>/            # Per-host overrides (hostName); one dir per machine
├── hosts/callisto/              # NixOS laptop: whole system config, disk layout, hardware scan
├── hosts/jupiter/               # NixOS home server: headless (desktop = false), same layout
├── home/common/                 # User home-manager configuration shared by all hosts
├── home/darwin/                 # macOS-only user configuration
├── home/work/                   # Work tooling (cloud, Kubernetes, Terraform, Slack); Macs only
├── home/linux/                  # Linux desktop user configuration (Hyprland)
├── home/server/                 # Linux headless user configuration (no desktop)
├── docs/wiki/                   # Wiki pages (e.g. new-host setup guide)
├── modules/                     # Reusable configuration modules
│   ├── nixvim/                  # Neovim configuration
│   ├── zsh/                     # Shell configuration
│   ├── tmux/                    # Terminal multiplexer
│   ├── vscode/                  # VSCode configuration
│   ├── alacritty/               # Terminal emulator (default; Super+Return / Cmd+Alt+Return)
│   ├── ghostty/                 # Alternative terminal, still installed
│   ├── skhd/                    # Global hotkeys (yabai/ is present but off)
│   ├── launcher/                # The Macs' launcher: Sol (Homebrew cask) and the Cmd+Space change
│   └── [other tools]
├── dev-shells/                  # Development environment flakes
├── flakes/                      # Standalone tool flakes
└── scripts/                     # Utility scripts
```

## Configuration Management

### Flake Inputs
- `nixpkgs`: Main package repository (unstable channel)
- `darwin`: nix-darwin for macOS system management
- `home-manager`: User environment management
- `nixvim`: Neovim configuration framework
- `stylix`: System theming
- `disko`, `nixos-hardware`: disk layout and ThinkPad quirks for the NixOS host

### System Configuration (`hosts/common/default.nix`)
- Host: SWS000135 (built via `mkDarwinHost` in `flake.nix`; add more the same way)
- TouchID sudo authentication
- Automatic garbage collection and store optimization
- Yabai window manager
- System packages: neovim, git
- Environment variables: EDITOR, GOPATH, NIXPATH

### User Environment (`home/common/default.nix`)
Core packages installed:
- **Development:** go, python3, nodejs tools, kubernetes tools
- **Cloud/DevOps:** google-cloud-sdk, kubectl, helm, terraform (tenv), ansible
- **Security:** sops, age, gpg
- **Productivity:** slack, spotify, obsidian
- **Terminal:** claude-code, ast-grep, fzf, gh, lazygit, ripgrep

## Module System

### Nixvim Configuration (`modules/nixvim/`)
- Modular plugin system in `plugins/`
- Custom keymaps, options, and autocommands
- LSP integration with language servers
- Git integration (fugitive, gitsigns)
- Telescope fuzzy finder
- Harpoon navigation
- Tree-sitter syntax highlighting
- Gruvbox colorscheme with transparency

### Shell Configuration (`modules/zsh/`)
- Starship prompt
- Comprehensive git aliases
- Kubernetes shortcuts
- Custom functions for git worktree management
- Auto-completion and syntax highlighting

### Development Tools
- **Alacritty**: default terminal on every host; solid background, softened white text (14:1)
- **Ghostty**: still installed as an alternative
- **Tmux**: Terminal multiplexer with touch ID support
- **VSCode**: Basic configuration
- **Direnv**: Automatic environment loading
- **Launcher (Macs)**: no Raycast; Sol (Homebrew cask) on Cmd+Space, and Rectangle for window keys (`modules/launcher`, `modules/rectangle`; `docs/wiki/mac-launcher.md`)

## Development Environments

### Available Flakes
- **Python 3.12** (`flakes/python/312/`): Virtual environment with black formatter
- **Terraform** (`dev-shells/terraform/`): Specific version with custom download
- **Docker** (`flakes/docker/`): Container development
- **Elasticsearch 9.1.0** (`dev-shells/elasticsearch/9.1.0/`): Search development

### Usage Pattern
```bash
# Enter development environment
nix develop path/to/flake

# Or using direnv
echo "use flake" > .envrc && direnv allow
```

## Styling and Theming

### Stylix Configuration (`modules/stylix/default.nix`)
- Base16 mappings of the Modus themes (protesilaos/modus-themes) in `modules/stylix/schemes/`:
  Modus Vivendi (default everywhere) and Modus Operandi (callisto, via the `light`
  specialisation). Text against the main background
  is WCAG AAA (7:1); `scripts/check-aaa-contrast.py` verifies it and `checks.contrast` gates CI
- See `docs/wiki/theming.md` for the palettes, checks, the light/dark switch and the wallpaper rotation
- Font stack:
  - Monospace: JetBrains Mono (`pkgs.jetbrains-mono`)
  - Sans-serif: Inter (`pkgs.inter`)
  - Serif: IBM Plex Serif (`pkgs.ibm-plex`)
  - All free (OFL). No patched Nerd Font family: the bar, tmux, starship
    (plain-text-symbols preset) and Neovim use text, not glyphs. Only herdr's status
    area uses a few glyphs, from `nerd-fonts.symbols-only` (fallback font, `modules/stylix`)
- Terminal opacity: 90%
- Nixvim theming disabled (uses custom gruvbox)

## Maintenance and Operations

### Build Commands
```bash
# Apply darwin configuration
darwin-rebuild switch --flake /private/etc/nix-darwin
# (the flake attribute is picked from the machine hostname; or pass .#<HOSTNAME>)

# home-manager runs as a nix-darwin module, so there is no separate home-manager switch;
# the same command applies both. Build without applying:
darwin-rebuild build --flake /private/etc/nix-darwin
```

### Git Workflow Support
- **git-cleanup-orphaned.sh**: Automated cleanup of orphaned git worktrees and branches
- Protected branches: main, master, develop, dev
- Supports dry-run and automatic modes
- Integrated into zsh as `git-cleanup-orphaned` function

### Package Management
- Automatic garbage collection weekly
- Store optimization enabled
- Trusted user configuration for multi-user builds

## Security Features
- TouchID integration for sudo
- GPG module for signing and encryption
- YubiKey (two 5C NFC, same PINs and GPG subkeys): `modules/yubikey` on the Macs and callisto (pcscd on NixOS, Yubico Authenticator cask on macOS); see `docs/wiki/yubikey.md`
- SOPS/age for secrets management
- No hardcoded secrets in configuration

## Development Workflow

### Key Tools Integration
- **ast-grep**: AST-based code search (aliased as `sg`)
- **Pre-commit**: Git hooks for code quality
- **Nixfmt**: Nix code formatting
- **Claude-code**: AI-powered development assistant
- **Lazygit**: Terminal git UI

### Language Support
- **Go**: Full toolchain with golangci-lint, gotest
- **Python**: UV, poetry, multiple versions support
- **Kubernetes**: kubectl, helm, argocd CLI
- **Cloud**: GCP SDK with auth plugins
- **Infrastructure**: Terraform/Terragrunt via tenv

## Configuration Principles
- **Modular Design**: Each tool in separate module
- **Declarative**: All configuration in version control
- **Reproducible**: Flake.lock pins all dependencies
- **User-Centric**: Home-manager for user-space configuration
- **Development-Focused**: Rich tooling for software engineering

## Adding software (required procedure)
Every time the user asks to install a package, tool or service, follow `docs/wiki/adding-software.md` and run its checks first, then say which tier applies:
1. In nixpkgs **and** in cache.nixos.org (free, not broken) → native package or NixOS/home-manager module.
2. Otherwise, if an OCI image exists from the project itself or from a trusted publisher (linuxserver.io, hotio) → podman container in a module, pinned by tag **and** digest in `pins/oci-images.json`.
3. Otherwise → build from source as a flake input pinned to a release tag (`github:owner/repo/vX.Y.Z`).
Never `latest`, `main` or any moving reference for tiers 2 and 3. `.github/workflows/update-pins.yml` (`scripts/check-pins.py`) proposes newer versions as one PR per pin; nixpkgs moves with the weekly flake.lock PR.

## Switchable apps (nix or Homebrew)
GUI apps with a nixpkgs package and a Homebrew cask (spotify, brave, dbeaver, sioyek, slack, telegram-desktop, thunderbird, utm) can be installed from either. Each folder holds `app.nix` (name, package, cask, default), `default.nix` (home-manager half) and `darwin.nix` (adds the cask), all built by `modules/lib/mk-switchable-app.nix`. Switch per host in `hosts/<HOSTNAME>/default.nix`:
```nix
apps.spotify.source = "nix";   # or "homebrew" or "external"
```
`"external"` installs nothing: the app comes from outside this flake (Slack on SWS000135 is installed by the company MDM, and a second copy breaks its notifications).
Defaults live in each `app.nix` (spotify is "homebrew", the rest "nix"). To add an app: copy an existing folder and import its `darwin.nix` in `hosts/common/default.nix` and its `default.nix` in `home/darwin/default.nix`.

## NixOS hosts (callisto, jupiter)
callisto is a ThinkPad T480 (`x86_64-linux`, user `sv`) with Hyprland, built by `mkNixosHost` in `flake.nix` from `hosts/callisto` plus `home/common` and `home/linux` (no work tooling). The Macs cannot build Linux packages, so they only evaluate: install with nixos-anywhere; no host upgrades itself: `nsync` updates jupiter and callisto (checks HEAD is pushed to `main`, then runs each host's `nixos-upgrade` service, which builds `main` from GitHub and switches; the normal way to deploy), the Macs use `drs`, and a notification every Monday reminds to do it (`modules/update-reminder`, on the Macs and callisto). There is no `release` branch and CI gates nothing: what is on `main` is what `nsync` installs. `nrs <host>` deploys the local tree directly and is only for trying things: the next `nsync` replaces anything not pushed. It is a personal machine: personal git identity and GPG key, and its secrets (`secrets/callisto.yaml`, sops) are not readable by the work key. Its home directory is backed up nightly to Backblaze B2 (`services.restic.backups`, credentials in `secrets/restic.yaml`). See `docs/wiki/nixos-host-setup.md`. Check it evaluates with:
```bash
nix eval --raw .#nixosConfigurations.callisto.config.system.build.toplevel.drvPath
```

jupiter is an x86_64 **physical** server (Giga-byte board, Ryzen 5 2600, 15 GiB RAM) that used to run Proxmox on its 1 TB NVMe (hostname `solaris`, static `192.168.1.35` with no internet). The install replaced Proxmox with NixOS on that NVMe; the Samsung SATA disk (Windows) is untouched, to be reused by the NAS. It is a headless home server, built by the same `mkNixosHost` with `desktop = false`: it gets `home/common` and `home/server` instead of `home/linux`. No desktop, no disk encryption (a reboot must need nothing typed on a keyboard), key-only SSH, `jupiter.local` through avahi and upgrades only with `nsync`, like callisto; SSH is key-only and sudo asks for the password of `sv` (set with `passwd`, stored in `/etc/shadow`, never in the repo). Its secrets are in `secrets/jupiter.yaml` (sops, age key from its SSH host key), used by opencode and by Open WebUI, a LAN browser chat with the LLM providers (container, NixOS module `modules/llm-chat`, option `services.llm-chat`; `docs/wiki/jupiter-chat.md`). Web UIs sit behind nginx as `https://<name>.jupiter.vezzalini.org`, with a wildcard Let's Encrypt cert via Cloudflare DNS-01, all declared in Nix (`modules/reverse-proxy`, option `services.reverse-proxy.hosts`; `docs/wiki/jupiter-proxy.md`). Every proxy host asks Authelia first (forward-auth, on by default for new hosts; opt out or list bypass paths per host in `forwardAuth`), and Open WebUI logs in through it with OIDC; one user, password plus passkey/TOTP (`modules/authelia`, option `services.authelia-sso`; `docs/wiki/jupiter-auth.md`); its one-time codes go to a house-only mailbox on jupiter, maddy with SMTP on 127.0.0.1:25 and IMAPS on `mail.jupiter.vezzalini.org:993`, Roundcube webmail at `webmail.jupiter.vezzalini.org` (own login, deliberately not behind Authelia), nothing in or out of the internet (`modules/home-mail`, option `services.home-mail`; `docs/wiki/jupiter-mail.md`); container images are pinned in `pins/oci-images.json`. The chat models can search the web (SearXNG) and run code in a sandbox (Open Terminal), both extra containers of `modules/llm-chat` on a private podman network, and make images through Venice. `https://credits.jupiter.vezzalini.org` shows the credit left with each provider and is also a chat tool (`modules/ai-credits`, option `services.ai-credits`; `docs/wiki/jupiter-credits.md`). See `docs/wiki/jupiter-setup.md` (install) and `docs/wiki/jupiter-maintenance.md` (periodic upkeep; `scripts/server-health.sh` is the read-only weekly check). It runs an always-on herdr server for coding agents (`modules/herdr-server`, a systemd user service with linger, imported by `home/server`; `docs/wiki/jupiter-herdr.md`) an always-on opencode server with its web UI at `https://code.jupiter.vezzalini.org` (`modules/opencode-server`; `docs/wiki/jupiter-opencode.md`), n8n at `https://n8n.jupiter.vezzalini.org` (container, `modules/n8n`, signed in by Authelia with no login of its own: `proxyLogin`; `docs/wiki/jupiter-n8n.md`) the ProjectDiscovery recon tools subfinder/httpx/nuclei (`modules/recon-tools`) paperless-ngx at `https://paperless.jupiter.vezzalini.org`, its documents filed by paperless-gpt with a local LLM so nothing private leaves the host (`modules/paperless`; `docs/wiki/jupiter-paperless.md`), that LLM itself (llama.cpp on the CPU, `modules/local-llm`; `docs/wiki/jupiter-local-llm.md`), local Whisper speech-to-text for push-to-talk dictation on callisto and the Macs (`modules/whisper-server`, `modules/dictate`; `docs/wiki/jupiter-dictation.md`), agentgateway at `https://gateway.jupiter.vezzalini.org`, one key for the LLM providers, the MCP servers and the local models, the only provider of the chat and of opencode, and the place where each request's cost is logged (models and prices in `/var/lib/llm-catalog`, rewritten daily by the n8n workflow "LLM catalog", `modules/agentgateway/llm-catalog.n8n.json`; seed `pins/llm-catalog.json`), with its read-only admin UI behind Authelia at `https://gateway-ui.jupiter.vezzalini.org` (container, `modules/agentgateway`; `docs/wiki/jupiter-gateway.md`) and a home page with every service, host stats and provider credits at `https://jupiter.vezzalini.org` (Homepage, `hosts/jupiter/homepage.nix`; `docs/wiki/jupiter-home.md`). It is also the home NAS: mixed-size disks, one ext4 each under `/mnt/<name>`, joined by mergerfs at `/data` (group `media`, gid 13000), SnapRAID once a parity disk is listed, Samba share `data` (`modules/nas`, option `services.nas`; `docs/wiki/jupiter-nas.md`). On it runs the media server: Jellyfin with VAAPI on the Radeon VII, Sonarr, Radarr, Prowlarr, Bazarr, qBittorrent, FlareSolverr native and SABnzbd as a linuxserver container (`modules/media-stack`, option `services.media-stack`; `docs/wiki/jupiter-media.md`). It is also the health hub: TrainerDay rides (via intervals.icu, `td_bridge.py`) and OMRON blood pressure and weight (omramin, flake input pinned to a commit) are copied into Garmin Connect, garmin-grafana's fetcher reads Garmin into InfluxDB, Grafana shows it at `https://health.jupiter.vezzalini.org`, and the n8n workflow "Health Brief" sends a 07:00 Telegram summary with a note from a model on Venice (`modules/health-hub`, option `services.health-hub`; one-time `sudo health-hub-login` and `sudo omramin-init`; `docs/wiki/jupiter-health.md`).  Nothing is forwarded from the router; remote access is Tailscale: jupiter advertises its own LAN address `192.168.8.182/32` as a subnet route and callisto and the Macs accept it (`services.tailscale` in both NixOS hosts and in `hosts/common/tailscale.nix`, no MagicDNS, no exit node), so the same names and certificate work from anywhere (`docs/wiki/jupiter-remote-access.md`); check it evaluates with:
```bash
nix eval --raw .#nixosConfigurations.jupiter.config.system.build.toplevel.drvPath
```

## solaris (not NixOS)
solaris (`solaris.lan`, Debian 12 mini PC, **not managed by this flake**; SSH `-i ~/.ssh/solaris_server_key sv@solaris.lan`) runs the old Docker media stack until it moves to jupiter, then keeps light apps; see `docs/wiki/solaris-inventory.md`.

Modules imported by `home/common` must work on both macOS and Linux; put platform-specific ones in `home/darwin`, `home/linux` (desktop) or `home/server` (headless).

## Adding Software
Every time the user asks to add a software (package, app or tool):
1. **Ask on which systems** it should go (the Macs, callisto, jupiter) before editing anything.
2. **Suggest the best and most suitable configuration**, not just a bare package: where it belongs (`home/common`, `home/darwin`, `home/linux`, `home/server`, `home/work`, its own module in `modules/`, or a switchable app) and which settings are worth having (prefer a native `programs.*`/`services.*` module when one exists). Let the user confirm.
3. **Run a wiki ingest and lint** on `docs/wiki/` after the change (the `llm-wiki` skill), so the wiki stays in sync with the configuration.

## Web services on jupiter (required)
Every service published through the reverse proxy (`services.reverse-proxy.hosts.<name>`) also gets, in the same change:
1. **A home page tile** in `hosts/jupiter/homepage.nix` (`href = site "<name>"`, a `siteMonitor` on its local port when it has one). A machine-only endpoint with no UI names its host in the tile's description instead (`"<name>.${domain}: ..."`). An assertion there fails evaluation (and CI) for any proxy host without a tile.
2. **A decision about Authelia**: forward-auth is on by default; turn it off only for apps that log in through Authelia themselves (OIDC) or check their own key, and list machine-client paths in `forwardAuth.bypassPaths` (`docs/wiki/jupiter-auth.md`).
3. **Its wiki page** `docs/wiki/jupiter-<name>.md`, and a mention in the jupiter paragraph above.

## Adding a Host
See `docs/wiki/new-host-setup.md` (and `docs/wiki/managing-apps.md` for installing and updating apps). In short: create `hosts/<HOSTNAME>/default.nix` (imports `../common`, sets `networking.hostName`) and add `"<HOSTNAME>" = mkDarwinHost { hostname = "<HOSTNAME>"; };` to `flake.nix`.

## Extension Points
- Add new modules in `modules/` directory
- Create development flakes in `dev-shells/` or `flakes/`
- Extend zsh configuration with custom functions
- Add nixvim plugins in `modules/nixvim/plugins/`

This configuration provides a complete, reproducible macOS development environment suitable for cloud-native development, DevOps, and general software engineering tasks.

