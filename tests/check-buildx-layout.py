"""Check staged Buildx bytes, completions and standalone link (not runtime)."""
import hashlib
import os
from pathlib import Path
import re
import sys

binary, prefix = map(Path, sys.argv[1:])
repo = Path(__file__).resolve().parent.parent
source = binary.read_bytes()
portfile = (repo / "devel/docker-buildx-plugin/Portfile").read_text()
expected = dict(re.findall(r"\b(rmd160|sha256|size)\s+(\w+)", portfile))
assert hashlib.sha256(source).hexdigest() == expected["sha256"]
assert hashlib.new("ripemd160", source).hexdigest() == expected["rmd160"]
assert len(source) == int(expected["size"])
plugin = prefix / "libexec/docker/cli-plugins/docker-buildx"
assert plugin.read_bytes() == source
assert plugin.stat().st_mode & 0o777 == 0o755
link = prefix / "bin/docker-buildx"
assert link.is_symlink()
assert os.readlink(link) == "../libexec/docker/cli-plugins/docker-buildx"
assert link.resolve() == plugin.resolve()
for shell, destination in {
    "bash": "share/bash-completion/completions/docker-buildx",
    "fish": "share/fish/vendor_completions.d/docker-buildx.fish",
    "zsh": "share/zsh/site-functions/_docker-buildx",
}.items():
    expected = repo / f"devel/docker-buildx-plugin/files/docker-buildx.{shell}"
    installed = prefix / destination
    assert installed.read_bytes() == expected.read_bytes()
    assert installed.stat().st_mode & 0o777 == 0o644
expected_files = {
    "libexec/docker/cli-plugins/docker-buildx", "bin/docker-buildx",
    "share/bash-completion/completions/docker-buildx",
    "share/fish/vendor_completions.d/docker-buildx.fish",
    "share/zsh/site-functions/_docker-buildx",
}
assert {str(p.relative_to(prefix)) for p in prefix.rglob("*") if p.is_file() or p.is_symlink()} == expected_files
print("PASS: Buildx checksums, unchanged binary, executable mode, symlink and all completions")
