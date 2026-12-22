#!/usr/bin/env python3
"""Set everything in a Portfile that follows from its version.

    scripts/update-port.py PORT [VERSION]        update PORT to VERSION
    scripts/update-port.py --fetch DIR [PORT...] download the distfiles to DIR/PORT

The first form downloads the file MacPorts will fetch and writes its checksums.
Without VERSION it uses the version already in the Portfile: Renovate raises
that line and then runs this script on its branch (see renovate.json). Also:

- `revision` goes back to 0 when the distfile changed;
- a GitHub release asset must match the sha256 GitHub publishes for it;
- Go ports: go.toolchain_min and the module path in the -X flag follow go.mod;
- docker-buildx-plugin: files/ gets the completions of the new release, printed
  by its binary for this machine.

The second form changes nothing. It fails when a download does not match the
checksums in the Portfile; without PORT it takes every port.

GH_TOKEN, if set, is sent to api.github.com only, for the higher rate limit.
"""
import argparse
import hashlib
import json
import os
import platform
import re
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
VERSION = re.compile(r"^(version\s+|go\.setup\s+\S+\s+)([0-9]+\.[0-9]+\.[0-9]+)(?=\s)", re.M)
CHECKSUMS = re.compile(r"^(checksums\s+rmd160\s+)(\S+)(\s+\\\n\s+sha256\s+)(\S+)(\s+\\\n\s+size\s+)(\S+)", re.M)
GITHUB_ASSET = re.compile(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/([^/]+)")


def fail(message):
    sys.exit(f"error: {message}")


def get(url, target=None):
    """The body of url, or the path of the file it was saved to."""
    headers = {"User-Agent": "macports-overlay-update-port"}
    if os.environ.get("GH_TOKEN") and url.startswith("https://api.github.com/"):
        headers["Authorization"] = f"Bearer {os.environ['GH_TOKEN']}"
    for attempt in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as response:
                if target is None:
                    return response.read()
                with open(target, "wb") as file:
                    while chunk := response.read(1 << 20):
                        file.write(chunk)
                return target
        except urllib.error.HTTPError as error:
            if error.code < 500:
                fail(f"{url}: HTTP {error.code}")
            problem = error
        except OSError as error:
            problem = error
        time.sleep(2 ** attempt)
    fail(f"{url}: {problem}")


def checksums(path):
    """(rmd160, sha256, size) of a file, as strings."""
    rmd160, sha256 = hashlib.new("ripemd160"), hashlib.sha256()
    with open(path, "rb") as file:
        while chunk := file.read(1 << 20):
            rmd160.update(chunk)
            sha256.update(chunk)
    return rmd160.hexdigest(), sha256.hexdigest(), str(os.path.getsize(path))


def portfile(port):
    found = list(REPO.glob(f"*/{port}/Portfile"))
    if len(found) != 1:
        fail(f"no port {port}")
    return found[0]


def one(pattern, text, what):
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        fail(f"expected one {what} in the Portfile, found {len(matches)}")
    return matches[0]


def field(text, name, default=None):
    match = re.search(rf"^{re.escape(name)}\s+(\S+)$", text, re.M)
    return match.group(1) if match else default


def distfile_url(text):
    """Where MacPorts fetches the distfile, for the few variables used here."""
    values = {"name": field(text, "name"), "version": one(VERSION, text, "version").group(2),
              "homepage": field(text, "homepage")}
    suffix = field(text, "extract.suffix", ".tar.gz")
    url = field(text, "master_sites", "") + field(text, "distname", "") + ("" if suffix == "{}" else suffix)
    url = re.sub(r"\$\{(\w+)\}", lambda m: values.get(m.group(1)) or m.group(0), url)
    if not re.fullmatch(r"https://[^\s${}]+", url):
        fail(f"cannot tell the distfile's URL, got {url}")
    return url


def verify_asset(url, sha256):
    """Compare a GitHub release asset with the digest GitHub publishes for it."""
    match = GITHUB_ASSET.fullmatch(url)
    if not match:
        return
    repo, tag, name = match.groups()
    assets = json.loads(get(f"https://api.github.com/repos/{repo}/releases/tags/{tag}"))["assets"]
    published = [asset["digest"] for asset in assets if asset["name"] == name]
    if published != [f"sha256:{sha256}"]:
        fail(f"{url} has sha256 {sha256}, GitHub publishes {published}")


def follow_go_mod(text, archive):
    """go.toolchain_min and the module path in -X, from go.mod in the source archive."""
    path = re.search(r"^go\.setup\s+(\S+)", text, re.M).group(1)
    with tarfile.open(archive) as tar:
        root = tar.getnames()[0].split("/")[0]
        go_mod = tar.extractfile(f"{root}/go.mod").read().decode()
        module = re.search(r"^module\s+(\S+)", go_mod, re.M).group(1)
        minimum = re.search(r"^go\s+(\S+)", go_mod, re.M).group(1)
        text = re.sub(r"^(go\.toolchain_min\s+)\S+", rf"\g<1>{minimum}", text, flags=re.M)
        text = re.sub(rf"(-X ){re.escape(path)}(/v[0-9]+)?(?=/)", rf"\g<1>{module}", text)
        # With a wrong path or name, -X has no effect and the version is lost without an error.
        for package, variable in re.findall(rf"-X {re.escape(module)}/(\S+)\.(\w+)=", text):
            files = [m for m in tar.getmembers() if re.fullmatch(rf"{re.escape(f'{root}/{package}')}/[^/]+\.go", m.name)]
            if not any(re.search(rf"^\s*(var\s+)?{variable}\b", tar.extractfile(m).read().decode(), re.M) for m in files):
                fail(f"{package} no longer sets {variable}: adjust the -X flag")
    return text


def buildx_completions(version, directory, workdir):
    system = platform.system().lower()
    machine = {"x86_64": "amd64", "aarch64": "arm64"}.get(platform.machine(), platform.machine())
    url = f"https://github.com/docker/buildx/releases/download/v{version}/buildx-v{version}.{system}-{machine}"
    binary = get(url, Path(workdir) / "docker-buildx")
    verify_asset(url, checksums(binary)[1])
    binary.chmod(0o755)
    for shell in ("bash", "fish", "zsh"):
        script = subprocess.run([binary, "completion", shell], check=True, capture_output=True,
                                env={"PATH": os.defpath, "HOME": str(workdir)}).stdout
        if b"docker-buildx" not in script:
            fail(f"docker-buildx completion {shell} printed no completion script")
        (directory / f"docker-buildx.{shell}").write_bytes(script)


def update(port, version=None):
    path = portfile(port)
    text = path.read_text()
    if version:
        old = one(VERSION, text, "version")
        text = text[:old.start(2)] + version + text[old.end(2):]
    version = one(VERSION, text, "version").group(2)
    url = distfile_url(text)
    with tempfile.TemporaryDirectory() as workdir:
        archive = get(url, Path(workdir) / "distfile")
        new = checksums(archive)
        verify_asset(url, new[1])
        if one(CHECKSUMS, text, "checksums").group(4) != new[1]:
            text = re.sub(r"^(revision\s+)\d+", r"\g<1>0", text, flags=re.M)
        text = CHECKSUMS.sub(lambda m: "".join((m[1], new[0], m[3], new[1], m[5], new[2])), text)
        if text.count("\ngo.setup"):
            text = follow_go_mod(text, archive)
        if port == "docker-buildx-plugin":
            buildx_completions(version, path.parent / "files", workdir)
    path.write_text(text)
    print(f"{port} {version}: {url}\n  rmd160 {new[0]}\n  sha256 {new[1]}\n  size   {new[2]}")


def fetch(directory, ports):
    Path(directory).mkdir(parents=True, exist_ok=True)
    for port in ports or sorted(p.parent.name for p in REPO.glob("*/*/Portfile")):
        text = portfile(port).read_text()
        url = distfile_url(text)
        found = checksums(get(url, Path(directory) / port))
        expected = one(CHECKSUMS, text, "checksums").group(2, 4, 6)
        if found != expected:
            fail(f"{url} has {found}, the Portfile of {port} says {expected}")
        print(f"{port}: checksums match {url}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Update a port, or download and verify distfiles.")
    parser.add_argument("--fetch", metavar="DIR", help="only download the distfiles and verify them")
    parser.add_argument("args", nargs="*", metavar="PORT [VERSION]")
    options = parser.parse_args()
    if options.fetch:
        fetch(options.fetch, options.args)
    elif 1 <= len(options.args) <= 2:
        update(*options.args)
    else:
        parser.error("give one PORT and optionally a VERSION")
