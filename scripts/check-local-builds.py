#!/usr/bin/env python3
"""Fail when a host would compile a real package locally.

Tier 1 of docs/wiki/adding-software.md means "in nixpkgs AND cached": an
uncached package is compiled on the host itself, at every nixpkgs bump, in the
nightly upgrade. On jupiter that once meant paperless-ngx's test suite with one
worker per core, which exhausted the RAM. This check runs the same dry-run CI
already does and lists what would be built: every entry there is by definition
not in the cache. Config files, units and wrappers are always built locally and
are fine, and so are downloads (fixed-output derivations); versioned packages
(name-1.2.3) are not, unless they are listed below or are built only for a root
listed in ALLOWED_ROOTS (a tier-3 source build brings its whole build tree).

Usage: scripts/check-local-builds.py <nixosConfiguration name>
Fix a failure: move the package to tier 2 (a pinned container), wait for Hydra
to cache it (hold the flake.lock PR), or add it to ALLOWED if it is ours and small.
"""

import json
import re
import subprocess
import sys

# Built locally on purpose, with everything only they need (crates, toolchains)
ALLOWED_ROOTS = [
    r"herdr-.*",  # tier 3: flake input pinned to a release, built from source
    r"sops-install-secrets-.*",  # sops-nix's small Go tool, never on the cache
]

# Built locally on purpose, or by nature (never cached), and quick to build
ALLOWED = [
    r"nixos-system-.*",  # the system itself
    r"initrd-linux-.*",
    r"linux-.*-modules-shrunk",
    r".*-env",  # python3-x.y-env, aspell-env: symlink trees
    r".*-and-plugins-.*",  # postgresql-and-plugins: symlink tree
    r".*-with-extensions-.*",  # php-with-extensions: symlink tree
    r".*\.(ini|conf|json|yaml|yml|toml|sh|rules|preset)",
    r"etc-.*",  # files under /etc
    r"linux-.*-modules",  # symlink tree of the cached kernel's modules
    r"vimplugin-.*",  # small plugin copies (nixvim)
    r"neovim-.*",  # nixvim's wrapper around the cached neovim
    r"claude-code-.*",  # unfree: never on cache.nixos.org, a prebuilt binary
    r"omramin-.*",  # ours: modules/health-hub, a small Python tool
    r".*\.(gguf|bin)",  # model files: pinned downloads (fetchurl), not builds
    r"dbus-1",  # dbus's generated config directory
    r"obsidian-.*",  # unfree: never on cache.nixos.org, a prebuilt AppImage
    r"marcusolsson-hourly-heatmap-panel-.*",  # ours: health-hub's Grafana plugin, an unzip
]

# "name-1.2.3" or "python3.14-name-1.2.3": a package, not a config file
PACKAGE = re.compile(r"^(?P<name>.+?)-(?P<version>\d[\w.+-]*)$")
STORE = re.compile(r"/nix/store/[a-z0-9]{32}-(?P<name>[^ ]+)\.drv")


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: scripts/check-local-builds.py <host>", file=sys.stderr)
        return 2
    host = sys.argv[1]
    attr = f".#nixosConfigurations.{host}.config.system.build.toplevel"
    run = subprocess.run(
        ["nix", "build", "--dry-run", attr], capture_output=True, text=True
    )
    if run.returncode != 0:
        sys.stderr.write(run.stderr)
        return run.returncode

    # The dry-run prints "these N derivations will be built:" then the paths,
    # then (optionally) "these M paths will be fetched"
    drvs, building = {}, False
    for line in run.stderr.splitlines():
        if "will be built" in line:
            building = True
        elif "will be fetched" in line:
            building = False
        elif building and (m := STORE.search(line)):
            drvs[m[0]] = m["name"]

    # Downloads (fixed-output derivations) are fetches, not compiles
    shown = json.loads(
        subprocess.run(
            ["nix", "derivation", "show", *drvs],
            capture_output=True, text=True, check=True,
        ).stdout
    )
    shown = shown.get("derivations", shown)
    fixed = {
        path
        for path in drvs
        for d in [shown.get(path) or shown.get(path.removeprefix("/nix/store/"), {})]
        if any("hash" in o or "method" in o for o in d.get("outputs", {}).values())
    }

    # Everything an allowed root needs to build is allowed too
    roots = re.compile("|".join(f"(?:{a})" for a in ALLOWED_ROOTS))
    covered = set()
    for path, name in drvs.items():
        if roots.fullmatch(name):
            covered.update(
                subprocess.run(
                    ["nix-store", "--query", "--requisites", path],
                    capture_output=True, text=True, check=True,
                ).stdout.split()
            )

    allowed = re.compile("|".join(f"(?:{a})" for a in ALLOWED))
    offenders = sorted(
        name
        for path, name in drvs.items()
        if PACKAGE.match(name)
        and path not in fixed
        and path not in covered
        and not allowed.fullmatch(name)
    )
    print(f"{host}: {len(drvs)} local builds, {len(offenders)} uncached packages")
    for n in offenders:
        print(f"  not cached, would compile on {host}: {n}")
    if offenders:
        print(
            "Move it to a pinned container (tier 2), hold the flake.lock PR until "
            "Hydra caches it, or allow it in scripts/check-local-builds.py.",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
