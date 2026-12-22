"""Offline checks for update-port.py, on copies of the real Portfiles."""
import contextlib
import hashlib
import io
import json
import re
import runpy
import shutil
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

REPO = Path(__file__).resolve().parent.parent
script = runpy.run_path(str(REPO / "scripts/update-port.py"))


def archive(**files):
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as tar:
        for name, text in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(text)
            tar.addfile(info, io.BytesIO(text.encode()))
    return out.getvalue()


def runner_archive(variable="version"):
    return archive(**{
        "runner/go.mod": "module code.forgejo.org/forgejo/runner/v99\n\ngo 1.98.7\n\ntoolchain go1.99.0\n",
        "runner/internal/pkg/ver/version.go": f'package ver\n\nvar {variable} = "dev"\n',
    })


class UpdateTest(unittest.TestCase):
    def setUp(self):
        self.repo = Path(self.enterContext(tempfile.TemporaryDirectory()))
        shutil.copytree(REPO / "devel", self.repo / "devel", ignore=shutil.ignore_patterns("work"))
        self.downloads = {}
        self.enterContext(patch.dict(script["update"].__globals__, REPO=self.repo, get=self.get))
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))

    def get(self, url, target=None):
        body = self.downloads[url]
        if target is None:
            return body
        target.write_bytes(body)
        return target

    def add_release(self, repo, version, name, body, digest=None):
        self.downloads[f"https://github.com/{repo}/releases/download/v{version}/{name}"] = body
        digest = digest or hashlib.sha256(body).hexdigest()
        self.downloads[f"https://api.github.com/repos/{repo}/releases/tags/v{version}"] = (
            '{"assets": [{"name": "%s", "digest": "sha256:%s"}]}' % (name, digest)).encode()

    def portfile(self, port):
        return (self.repo / f"devel/{port}/Portfile").read_text()

    def test_prebuilt_port(self):
        path = self.repo / "devel/docker-compose-plugin/Portfile"
        path.write_text(path.read_text().replace("revision            0", "revision            3"))
        self.add_release("docker/compose", "99.1.2", "docker-compose-darwin-aarch64", b"new binary")
        before = self.portfile("docker-compose-plugin")
        script["update"]("docker-compose-plugin", "99.1.2")
        after = self.portfile("docker-compose-plugin")
        for line in ("version             99.1.2", "revision            0", "                    size    10"):
            self.assertIn(line, after.splitlines())
        self.assertIn(f"sha256  {hashlib.sha256(b'new binary').hexdigest()} \\", after)
        self.assertIn(f"rmd160  {hashlib.new('ripemd160', b'new binary').hexdigest()} \\", after)
        changed = [a for a, b in zip(before.splitlines(), after.splitlines(), strict=True) if a != b]
        self.assertEqual(len(changed), 5)

    def test_distfile_that_github_does_not_vouch_for(self):
        self.add_release("docker/compose", "99.1.2", "docker-compose-darwin-aarch64", b"new binary", "0" * 64)
        before = self.portfile("docker-compose-plugin")
        with self.assertRaisesRegex(SystemExit, "GitHub publishes"):
            script["update"]("docker-compose-plugin", "99.1.2")
        self.assertEqual(self.portfile("docker-compose-plugin"), before)

    def test_go_port_follows_go_mod(self):
        self.downloads["https://code.forgejo.org/forgejo/runner/archive/v99.0.0.tar.gz"] = runner_archive()
        script["update"]("forgejo-runner", "99.0.0")
        text = self.portfile("forgejo-runner")
        self.assertRegex(text, r"(?m)^go\.setup\s+code\.forgejo\.org/forgejo/runner 99\.0\.0 v$")
        self.assertRegex(text, r"(?m)^go\.toolchain_min\s+1\.98\.7$")
        self.assertIn("-X code.forgejo.org/forgejo/runner/v99/internal/pkg/ver.version=v${version}", text)

    def test_go_port_whose_version_variable_moved(self):
        self.downloads["https://code.forgejo.org/forgejo/runner/archive/v99.0.0.tar.gz"] = runner_archive("release")
        with self.assertRaisesRegex(SystemExit, "adjust the -X flag"):
            script["update"]("forgejo-runner", "99.0.0")

    def test_fetch_rejects_other_bytes(self):
        url = script["distfile_url"](self.portfile("docker-compose-plugin"))
        self.downloads[url] = b"something else"
        with self.assertRaisesRegex(SystemExit, "the Portfile of docker-compose-plugin says"):
            script["fetch"](self.repo / "dist", ["docker-compose-plugin"])


class RenovateConfigTest(unittest.TestCase):
    """Renovate skips a Portfile it does not recognise without a word."""

    def test_every_port_is_found_once(self):
        managers = [m for m in json.loads((REPO / "renovate.json").read_text())["customManagers"]
                    if any("Portfile" in p for p in m["managerFilePatterns"])]
        for path in REPO.glob("*/*/Portfile"):
            text = path.read_text()
            found = [match.groupdict() for m in managers for pattern in m["matchStrings"]
                     for match in re.finditer(pattern.replace("(?<", "(?P<"), text)]
            self.assertEqual(len(found), 1, path)
            self.assertEqual(found[0]["depName"], path.parent.name)
            self.assertEqual(found[0]["currentValue"], script["VERSION"].search(text).group(2))


if __name__ == "__main__":
    unittest.main()
