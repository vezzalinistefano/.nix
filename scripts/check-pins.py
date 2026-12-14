#!/usr/bin/env python3
"""Find newer releases of everything pinned to a fixed version, and apply one.

Two kinds of pins (policy: docs/wiki/adding-software.md):
  oci    pins/oci-images.json: image + tag + digest, checked with `skopeo`
  flake  flake.nix inputs pinned to a release tag (github:owner/repo/vX.Y.Z),
         checked against the repo's latest GitHub release with `gh`

Usage:
  scripts/check-pins.py list            # JSON list of available updates
  scripts/check-pins.py apply <name>    # rewrite the pin (and flake.lock) for one

Only stable versions count: X.Y or X.Y.Z with an optional leading "v", no
-rc/-beta suffix, and the new tag keeps the current tag's "v" style. Trusted
third-party images are read the same way: linuxserver's 4.5.2-ls210 (the -lsNNN
build number counts, so a rebuild of the same version is an update) and hotio's
release-4.5.2. Rolling
projects that tag every build as <date>-<commit> (SearXNG: 2026.12.6-410179429)
are compared by the date part, and only against tags of the same shape. An OCI pin
may also set "track" to a channel tag (n8n: "stable"; its higher numbers can be
betas): then the newest version is the one whose digest equals that channel's.
Images released together under one version (the n8n sandbox service: api, runner,
sandbox) are one pin: "also" lists the others, each with its own image and digest;
they take the main image's tag, and an update moves all of them in the same PR.
nixpkgs packages are not pins: the weekly flake.lock PR moves them.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OCI_FILE = ROOT / "pins" / "oci-images.json"
FLAKE = ROOT / "flake.nix"
# prefix ("v", hotio's "release-" or none), X.Y[.Z], then an optional -<commit>
# (rolling builds) or linuxserver's -lsNNN build number.
STABLE = re.compile(r"^(v?|release-)(\d+)\.(\d+)(?:\.(\d+))?(?:(-[0-9a-f]{7,})|-ls(\d+))?$")
# `name = { url = "github:owner/repo/ref"; ...` or `name.url = "github:owner/repo/ref";`
FLAKE_INPUT = re.compile(
    r'^\s*(?P<name>[A-Za-z0-9_-]+)(?:\s*=\s*\{\s*url|\.url)\s*=\s*'
    r'"github:(?P<owner>[^/"]+)/(?P<repo>[^/"]+)/(?P<ref>[^"]+)";',
    re.MULTILINE,
)


def run(*cmd: str) -> str:
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout.strip()


def version(tag: str):
    m = STABLE.match(tag)
    if not m:
        return None
    return tuple(int(x or 0) for x in m.group(2, 3, 4, 6))


def style(tag: str):
    """(prefix, has a -<commit> suffix, has a -lsNNN suffix): a newer tag must look the same."""
    m = STABLE.match(tag)
    return (m.group(1), bool(m.group(5)), bool(m.group(6)))


def newer(current: str, candidates: list[str]) -> list[str]:
    """Stable tags above `current`, in the same style, highest first."""
    cur = version(current)
    found = [t for t in candidates
             if version(t) and style(t) == style(current) and version(t) > cur]
    return sorted(found, key=version, reverse=True)


def newest(current: str, candidates: list[str]):
    """Highest stable tag above `current`, in the same "v"-prefix style."""
    found = newer(current, candidates)
    return found[0] if found else None


def digest(image: str, tag: str) -> str:
    return run("skopeo", "inspect", "--format", "{{.Digest}}", f"docker://{image}:{tag}")


def newest_on_channel(image: str, current: str, tags: list[str], channel: str):
    """Highest version above `current` that the channel tag points at (or None)."""
    target = digest(image, channel)
    for tag in newer(current, tags):  # highest first: usually one or two lookups
        if digest(image, tag) == target:
            return tag
    return None


def oci_updates():
    pins = json.loads(OCI_FILE.read_text())
    for name, pin in pins.items():
        if not version(pin["tag"]):
            yield {"kind": "oci", "name": name, "error": f"tag {pin['tag']} is not a stable version"}
            continue
        tags = json.loads(run("skopeo", "list-tags", f"docker://{pin['image']}"))["Tags"]
        if pin.get("track"):
            latest = newest_on_channel(pin["image"], pin["tag"], tags, pin["track"])
        else:
            latest = newest(pin["tag"], tags)
        if latest:
            yield {"kind": "oci", "name": name, "current": pin["tag"], "latest": latest,
                   "source": pin["image"], "usedBy": pin.get("usedBy", "")}


def flake_updates():
    for m in FLAKE_INPUT.finditer(FLAKE.read_text()):
        if not version(m["ref"]):
            continue  # a branch (master, nixpkgs-unstable): flake.lock's business
        repo = f"{m['owner']}/{m['repo']}"
        try:
            tag = run("gh", "api", f"repos/{repo}/releases/latest", "--jq", ".tag_name")
        except subprocess.CalledProcessError:  # no releases, only tags
            tag = None
        candidates = [tag] if tag else run(
            "gh", "api", f"repos/{repo}/tags?per_page=100", "--jq", ".[].name").split()
        latest = newest(m["ref"], candidates)
        if latest:
            yield {"kind": "flake", "name": m["name"], "current": m["ref"], "latest": latest,
                   "source": f"https://github.com/{repo}/releases/tag/{latest}"}


def updates():
    return list(oci_updates()) + list(flake_updates())


def apply(name: str):
    match = [u for u in updates() if u["name"] == name and "latest" in u]
    if not match:
        sys.exit(f"{name}: no update available")
    u = match[0]
    if u["kind"] == "oci":
        pins = json.loads(OCI_FILE.read_text())
        image = pins[name]["image"]
        new_digest = digest(image, u["latest"])
        if not new_digest.startswith("sha256:"):
            sys.exit(f"{name}: unexpected digest {new_digest!r}")
        pins[name].update(tag=u["latest"], digest=new_digest)
        for part, other in pins[name].get("also", {}).items():
            other_digest = digest(other["image"], u["latest"])
            if not other_digest.startswith("sha256:"):
                sys.exit(f"{name}/{part}: no {u['latest']} for {other['image']}")
            other["digest"] = other_digest
        OCI_FILE.write_text(json.dumps(pins, indent=2) + "\n")
    else:
        text = FLAKE.read_text()
        m = next(m for m in FLAKE_INPUT.finditer(text) if m["name"] == name)
        old = f"github:{m['owner']}/{m['repo']}/{m['ref']}"
        new = f"github:{m['owner']}/{m['repo']}/{u['latest']}"
        FLAKE.write_text(text.replace(f'"{old}"', f'"{new}"', 1))
        subprocess.run(["nix", "flake", "update", name, "--flake", str(ROOT)], check=True)
    print(json.dumps(u))


def main():
    if len(sys.argv) == 2 and sys.argv[1] == "list":
        print(json.dumps(updates(), indent=2))
    elif len(sys.argv) == 3 and sys.argv[1] == "apply":
        apply(sys.argv[2])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
