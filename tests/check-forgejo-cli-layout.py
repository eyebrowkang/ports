"""Check a staged forgejo-cli destroot: files, modes, version, completions (not macOS runtime)."""
import subprocess
from pathlib import Path
import sys

prefix, version = Path(sys.argv[1]), sys.argv[2]
binary = prefix / "bin/fj"
expected_files = {
    "bin/fj": 0o755,
    "share/doc/forgejo-cli/LICENSE-APACHE": 0o644,
    "share/doc/forgejo-cli/LICENSE-MIT": 0o644,
    "share/doc/forgejo-cli/README.md": 0o644,
    "share/bash-completion/completions/fj": 0o644,
    "share/fish/vendor_completions.d/fj.fish": 0o644,
    "share/zsh/site-functions/_fj": 0o644,
}
installed = {str(p.relative_to(prefix)) for p in prefix.rglob("*") if p.is_file() or p.is_symlink()}
assert installed == set(expected_files), sorted(installed ^ set(expected_files))
for path, mode in expected_files.items():
    actual = (prefix / path).stat().st_mode & 0o777
    assert actual == mode, f"{path}: mode {actual:o}, expected {mode:o}"

out = subprocess.run([binary, "version"], check=True, capture_output=True, text=True).stdout.strip()
assert out == f"fj v{version}", out

for path, marker in {
    "share/bash-completion/completions/fj": "complete -F _fj",
    "share/fish/vendor_completions.d/fj.fish": "complete -c fj",
    "share/zsh/site-functions/_fj": "#compdef fj",
}.items():
    text = (prefix / path).read_text()
    assert marker in text, f"{path}: missing {marker!r}"
print(f"PASS: forgejo-cli destroot files, modes, version v{version} and all completions")
