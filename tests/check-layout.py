#!/usr/bin/env python3
"""Compare a real staged install to Docker's release, without executing it."""
import hashlib
import sys
import tarfile
from pathlib import Path

archive = Path(sys.argv[1])
prefix = Path(sys.argv[2])  # e.g. /tmp/destroot/opt/local
bundle = prefix / "libexec/docker-sandboxes"
assert bundle.is_dir(), f"missing staged bundle: {bundle}"
proxy = bundle / "Sbx.app/Contents/Helpers/network-proxy"
assert proxy.is_file() and proxy.stat().st_mode & 0o111, "missing or non-executable network-proxy"
link = prefix / "bin/sbx"
assert link.is_symlink(), f"missing sbx symlink: {link}"
assert link.resolve() == bundle / "Sbx.app/Contents/MacOS/sbx", "sbx points outside its private bundle"

checked = 0
links = 0
with tarfile.open(archive) as source:
    for member in source:
        # macOS tar uses AppleDouble members to restore extended attributes.
        if Path(member.name).name.startswith("._"):
            continue
        target = bundle / member.name
        if member.issym():
            assert target.is_symlink() and target.readlink().as_posix() == member.linkname, (
                f"missing or modified upstream symlink: {member.name}"
            )
            links += 1
        if not member.isfile():
            continue
        assert target.is_file() and not target.is_symlink(), f"missing upstream file: {member.name}"
        source_stream = source.extractfile(member)
        assert source_stream is not None
        expected = hashlib.sha256(source_stream.read()).digest()
        with target.open("rb") as stream:
            actual = hashlib.file_digest(stream, "sha256").digest()
        assert expected == actual, f"modified upstream bytes: {member.name}"
        assert (target.stat().st_mode & 0o777) == (member.mode & 0o777), (
            f"modified upstream permissions: {member.name}"
        )
        checked += 1

for shell, name, destination in (
    ("bash", "sbx", "share/bash-completion/completions/sbx"),
    ("zsh", "_sbx", "share/zsh/site-functions/_sbx"),
    ("fish", "sbx.fish", "share/fish/vendor_completions.d/sbx.fish"),
):
    assert (prefix / destination).read_bytes() == (
        bundle / "Sbx.app/Contents/Resources/completions" / shell / name
    ).read_bytes(), f"missing or modified {shell} completion"

print(f"PASS: {checked} upstream files retain bytes and permissions; {links} bundle symlinks, sbx and 3 completions verified")
