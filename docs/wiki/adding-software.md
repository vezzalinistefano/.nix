# Adding software: native, container or build

The rule for every new package or service, on every host. Claude Code follows it
too (see `AGENTS.md`): when asked to install something, it runs the checks below
and says which tier applies before writing config.

Mac GUI apps keep their own rules (nixpkgs vs Homebrew cask):
[managing-apps.md](managing-apps.md).

## 1. The decision, in order

| # | When | How | Version pin | Updates |
| --- | --- | --- | --- | --- |
| 1 | In **nixpkgs and in the binary cache** | native: package, or its NixOS/home-manager module | `flake.lock` (nixpkgs) | weekly flake.lock PR, auto-merged after a 3-day cooldown |
| 2 | Not in nixpkgs, **or in nixpkgs but not cached** (unfree, broken on Hydra), and an **OCI image** exists from the project or a **trusted publisher** (§1.1) | container: `virtualisation.oci-containers` (podman), wrapped in a module | `pins/oci-images.json`: **tag + digest** | weekly PR per image (`update-pins.yml`), merged by hand |
| 3 | Neither | build from source: a flake input pinned to a **release tag** | `flake.nix` URL `github:owner/repo/vX.Y.Z` + `flake.lock` | weekly PR per input (`update-pins.yml`), merged by hand |

### 1.1 Trusted image publishers

For tier 2, an image from the project itself comes first. When the project
publishes none, or only a `latest` tag, these third-party publishers are
accepted: they rebuild on every upstream release, publish versioned tags and
have a long track record.

| Publisher | Registry | Notes |
| --- | --- | --- |
| linuxserver.io | `lscr.io/linuxserver/<app>` (also `ghcr.io/linuxserver/<app>`) | `PUID`/`PGID`/`UMASK` env, config in `/config`; tags like `4.5.2-ls210` (pin the full `-lsNNN` tag) |
| hotio | `ghcr.io/hotio/<app>` | `PUID`/`PGID`/`UMASK` env; tags like `release-4.5.2` |

Anyone else still needs to be the project's own image. The pin rules are the
same: tag **and** digest in `pins/oci-images.json`.

Never `latest`, `main`, `master` or any moving reference for tiers 2 and 3. The
`services.llm-chat` module even asserts it (`@sha256:` required).

Why "and in the cache" for tier 1: an uncached package is compiled on the host,
at install and again on every version bump in the nightly auto-upgrade (Open
WebUI: ~20 min of frontend build; paperless-ngx: its whole test suite, one worker
per core, which used all of jupiter's RAM). A prebuilt image is the same software,
prebuilt.

A package can also *leave* the cache after a nixpkgs bump, when it fails on Hydra.
CI catches that for jupiter: `scripts/check-local-builds.py jupiter` lists what the
host would compile, and fails on any uncached package not on its allowlist. When it
fails on the flake.lock PR, move the package to tier 2, or hold the PR until Hydra
caches it again.

## 2. The checks

Replace `<attr>` with the nixpkgs attribute and `<host>` with the target host.

```bash
# Tier 1: does nixpkgs have it, is it free, is it cached?
nix eval --raw .#nixosConfigurations.<host>.pkgs.<attr>.version
nix eval --json .#nixosConfigurations.<host>.pkgs.<attr>.meta --apply 'm: { broken = m.broken; free = m.license.free or true; }'
p=$(nix eval --raw .#nixosConfigurations.<host>.pkgs.<attr>.outPath)
nix path-info --store https://cache.nixos.org "$p" && echo cached
# A ready NixOS service module? (prefer it to a bare package)
nix eval .#nixosConfigurations.<host>.options.services --apply 'o: o ? <name>'

# Tier 2: image and its stable tags (the project's own registry/org first, else a trusted publisher, §1.1)
nix run nixpkgs#skopeo -- list-tags docker://ghcr.io/<org>/<image> | jq -r '.Tags[]' | grep -E '^v?[0-9]+\.[0-9]+(\.[0-9]+)?$' | sort -V | tail
nix run nixpkgs#skopeo -- inspect --format '{{.Digest}}' docker://ghcr.io/<org>/<image>:<tag>

# Tier 3: latest release tag
gh api repos/<owner>/<repo>/releases/latest --jq .tag_name
```

For a home-manager package on a Mac, use `.#darwinConfigurations.SWS000135.pkgs`.

## 3. How to add each tier

**Tier 1.** Package in `home/common` (all hosts), `home/server`, `home/linux` or
`home/darwin`, or a `modules/<tool>` folder; services through their NixOS module
in the host or a module of ours.

**Tier 2.** One entry in `pins/oci-images.json`:

```json
"<name>": {
  "image": "ghcr.io/<org>/<image>",
  "tag": "v1.2.3",
  "digest": "sha256:…",
  "usedBy": "modules/<module>"
}
```

If the project publishes betas with ordinary version numbers on a channel tag
(n8n: `next`, while `stable`/`latest` is the release), add
`"track": "stable"`: the update check then only proposes the version that
channel tag points at.

A project that tags every build as `<date>-<commit>` and has no releases
(SearXNG: `2026.12.6-410179429`) is pinned the same way with
`"track": "latest"`; the check compares the date part.

and a NixOS module that reads it, like `modules/llm-chat`:

```nix
pin = (lib.importJSON ../../pins/oci-images.json).<name>;
virtualisation.oci-containers.containers.<name>.image = "${pin.image}:${pin.tag}@${pin.digest}";
```

Data in `/var/lib/<name>` (`StateDirectory`), secrets through a sops template
in `environmentFiles`, never in `environment`. Podman's port mappings bypass the
NixOS firewall: bind to `127.0.0.1` anything that should not be on the LAN, and
put web UIs behind the reverse proxy with one line,
`services.reverse-proxy.hosts.<name>.upstream` ([jupiter-proxy.md](jupiter-proxy.md)).

**Tier 3.** A flake input in `flake.nix` pinned to the release tag (the update
checker only sees inputs written as `github:owner/repo/<tag>`):

```nix
herdr = {
  url = "github:herdrdev/herdr/v0.9.3";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

then `nix flake update <name>` and use `inputs.<name>.packages.${system}.<pkg>`.

## 4. Updates

- **nixpkgs (tier 1)**: `update-lock.yml` opens the weekly flake.lock PR;
  `lock-automerge.yml` merges it after 3 days with green CI.
- **Pins (tiers 2 and 3)**: `update-pins.yml` runs weekly (Monday) and opens one
  PR per outdated pin, branch `pins/<name>`, title
  `chore(pins): <name> <old> → <new>`, linking the release. Only stable versions
  (`X.Y[.Z]`, same `v` style as the current tag). A newer release replaces the
  PR's commit. **Nothing merges these automatically**: read the release notes
  (breaking changes, database migrations), merge, and the host picks it up at
  its next auto-upgrade.

By hand:

```bash
nix shell nixpkgs#skopeo -c scripts/check-pins.py list           # what is outdated
nix shell nixpkgs#skopeo -c scripts/check-pins.py apply <name>   # bump one pin
```

The workflow needs the `FLAKE_LOCK_TOKEN` secret (already used by
`update-lock.yml`) and, optionally, a `pins` label in the repo.
