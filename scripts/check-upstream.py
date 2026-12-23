#!/usr/bin/env python3
"""Read-only upstream check for the ports in this repository.

For every Portfile it prints the version here, the latest upstream release and
the version in the official MacPorts tree. It only queries APIs and reads
files: it does not modify the repository, download release assets or compute
checksums. Deciding whether to update a port, or to drop an override once the
official tree has caught up, is left to the maintainer.

Arguments limit the check to the named ports. GH_TOKEN, if set, is sent to
api.github.com only, for the higher rate limit.

Exit status: 0 when every port could be compared, 2 when some could not.
"""
import json
import os
import re
import sys
import urllib.error
import urllib.request
from itertools import count
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# port name -> (upstream repository, regex that extracts the version from the Portfile)
# `owner/repo` is a GitHub repository; `host/owner/repo` uses the Forgejo/Gitea API.
# golang PortGroup ports keep the version in `go.setup <path> <version> v`,
# the prebuilt ones in `version <x>`.
PORTS = {
    "docker-buildx-plugin": ("docker/buildx", r"^version\s+(\S+)"),
    "docker-compose-plugin": ("docker/compose", r"^version\s+(\S+)"),
    "docker-sandboxes": ("docker/sbx-releases", r"^version\s+(\S+)"),
    "forgejo-runner": ("code.forgejo.org/forgejo/runner", r"^go\.setup\s+\S+\s+(\S+)\s"),
}

UA = {"User-Agent": "macports-overlay-upstream-check"}
STABLE_VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")


def get(url):
    headers = dict(UA)
    if os.environ.get("GH_TOKEN") and url.startswith("https://api.github.com/"):
        headers["Authorization"] = f"Bearer {os.environ['GH_TOKEN']}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def local_version(port):
    pf = next(REPO.glob(f"*/{port}/Portfile"))
    pattern = PORTS[port][1]
    for line in pf.read_text().splitlines():
        m = re.match(pattern, line)
        if m:
            return m.group(1)
    return None


def api_base(repo):
    """GitHub is `owner/repo`; Forgejo/Gitea is `host/owner/repo` (same API shape)."""
    parts = repo.split("/")
    if len(parts) == 3:
        return f"https://{parts[0]}/api/v1/repos/{parts[1]}/{parts[2]}"
    return f"https://api.github.com/repos/{repo}"


def upstream_latest(repo):
    """The latest release that is not a pre-release.

    /releases/latest already skips pre-releases, but some projects (docker/cli)
    only push tags and publish no releases; then fall back to the tag list and
    drop -rc / nightly tags ourselves. Both paths are needed, or some
    repositories silently return None.
    """
    if repo == "code.forgejo.org/forgejo/runner":
        # Older maintenance branches can publish after the highest stable release.
        return forgejo_runner_latest(repo)

    try:
        d = get(f"{api_base(repo)}/releases/latest")
        tag = d.get("tag_name")
        if tag:
            return tag.lstrip("v"), "releases/latest"
    except urllib.error.HTTPError as e:
        if e.code != 404:
            return None, f"HTTP {e.code}"
    except Exception as e:  # noqa: BLE001
        return None, f"{type(e).__name__}: {e}"

    try:
        # per_page is for GitHub, limit for Forgejo/Gitea; each ignores the other.
        tags = get(f"{api_base(repo)}/tags?per_page=30&limit=30")
    except Exception as e:  # noqa: BLE001
        return None, f"{type(e).__name__}: {e}"
    for t in tags:
        name = t["name"]
        if re.search(r"(rc|alpha|beta|nightly|pre)", name, re.I):
            continue
        return name.lstrip("v"), "tags (pre-releases skipped)"
    return None, "only pre-release tags"


def forgejo_runner_latest(repo):
    versions = []
    page_size = 50
    try:
        for page in count(1):
            releases = get(f"{api_base(repo)}/releases?limit={page_size}&page={page}")
            if not isinstance(releases, list):
                return None, "releases response is not a list"
            for release in releases:
                tag = release["tag_name"]
                if release["draft"] is False and release["prerelease"] is False:
                    if tag.startswith("v") and STABLE_VERSION.fullmatch(tag[1:]):
                        versions.append(tag[1:])
            if len(releases) < page_size:
                break
    except Exception as e:  # noqa: BLE001
        return None, f"{type(e).__name__}: {e}"
    if not versions:
        return None, "no stable release found"
    return max(versions, key=vkey), "releases (highest stable version)"


def official_macports(port):
    """Return (official version or None if absent, lookup error or None).

    Once the official port catches up, consider dropping the override here:
    MacPorts uses the first port with a given name, so ours keeps shadowing it.
    """
    try:
        d = get(f"https://ports.macports.org/api/v1/ports/{port}/")
        version = d.get("version")
        if not isinstance(version, str) or not version.strip():
            return None, "missing version"
        return version, None
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None, None  # not in the official tree (e.g. docker-sandboxes)
        return None, f"HTTP {e.code}"
    except Exception as e:  # noqa: BLE001
        return None, type(e).__name__


def vkey(v):
    return [int(x) if x.isdigit() else x for x in re.split(r"[.\-]", str(v))]


def main(only=()):
    print("=== upstream check ===")
    print(f"repository: {REPO}")
    print()

    stale = []
    discovered = {p.parent.name: p for p in REPO.glob("*/*/Portfile")}
    unknown = sorted(set(discovered) - set(PORTS))
    missing = sorted(set(PORTS) - set(discovered))
    print(f"found {len(discovered)} Portfiles; {len(set(discovered) & set(PORTS))} have an upstream entry")
    if unknown or missing:
        print(f"cannot check everything: no upstream entry={unknown}, entry without Portfile={missing}")
        return 2
    if set(only) - set(PORTS):
        print(f"no such port: {', '.join(sorted(set(only) - set(PORTS)))}")
        return 2
    checked = {port: entry for port, entry in PORTS.items() if not only or port in only}
    failed = set()
    for port, (repo, _) in checked.items():
        local = local_version(port)
        latest, source = upstream_latest(repo)
        official, error = official_macports(port)

        print(f"--- {port} ---")
        print(f"  this repo        : {local}")
        print(f"  upstream latest  : {latest}   [{source}]")
        if error:
            print(f"  official MacPorts: UNKNOWN ({error})")
            failed.add(port)
        else:
            print(f"  official MacPorts: {official or '(not in the official tree)'}")

        if not STABLE_VERSION.fullmatch(local or "") or not STABLE_VERSION.fullmatch(latest or ""):
            failed.add(port)
            print("  !! UNKNOWN: no comparable stable version here or upstream")
        elif local != latest and vkey(local) > vkey(latest):
            failed.add(port)
            print("  !! UNKNOWN: the version here is newer than upstream; not downgrading")
        elif local != latest:
            print(f"  >> outdated: {local} -> {latest}")
            stale.append((port, local, latest))
        else:
            print("  up to date with upstream.")

        if official and local:
            try:
                if vkey(official) >= vkey(local):
                    print(
                        f"  >> official MacPorts ({official}) has caught up with this repo ({local}); "
                        "consider dropping the override."
                    )
            except Exception:  # noqa: BLE001
                pass
        print()

    print("=== summary ===")
    if stale:
        print(f"{len(stale)} to update:")
        for port, a, b in stale:
            print(f"  {port}: {a} -> {b}")
    elif not failed:
        print(f"everything checked is up to date.")
    if failed:
        print(f"{len(failed)} could not be compared: {', '.join(sorted(failed))}")
    print()
    print("Note: only version numbers were checked; nothing was downloaded, checksummed or tested.")
    print("=== done (nothing was modified) ===")
    return 2 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
