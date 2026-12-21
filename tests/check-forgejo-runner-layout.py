"""Check a staged forgejo-runner destroot: files, modes, version, completions (not macOS runtime)."""
import subprocess
from pathlib import Path
import sys

prefix, version = Path(sys.argv[1]), sys.argv[2]
binary = prefix / "bin/forgejo-runner"
expected_files = {
    "bin/forgejo-runner": 0o755,
    "share/doc/forgejo-runner/LICENSE": 0o644,
    "share/doc/forgejo-runner/README.md": 0o644,
    "share/bash-completion/completions/forgejo-runner": 0o644,
    "share/fish/vendor_completions.d/forgejo-runner.fish": 0o644,
    "share/zsh/site-functions/_forgejo-runner": 0o644,
}
installed = {str(p.relative_to(prefix)) for p in prefix.rglob("*") if p.is_file() or p.is_symlink()}
assert installed == set(expected_files), sorted(installed ^ set(expected_files))
for path, mode in expected_files.items():
    actual = (prefix / path).stat().st_mode & 0o777
    assert actual == mode, f"{path}: mode {actual:o}, expected {mode:o}"

# A wrong -X module path (e.g. after a v13 -> v14 bump) silently leaves "dev".
out = subprocess.run([binary, "--version"], check=True, capture_output=True, text=True).stdout.strip()
assert out == f"forgejo-runner version v{version}", out

for path, header in {
    "share/bash-completion/completions/forgejo-runner": "# bash completion V2 for forgejo-runner",
    "share/fish/vendor_completions.d/forgejo-runner.fish": "# fish completion for forgejo-runner",
    "share/zsh/site-functions/_forgejo-runner": "#compdef forgejo-runner",
}.items():
    first = (prefix / path).read_text().splitlines()[0]
    assert first.startswith(header), f"{path}: {first!r}"
print(f"PASS: forgejo-runner destroot files, modes, version v{version} and all completions")
