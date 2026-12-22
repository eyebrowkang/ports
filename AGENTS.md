# AGENTS.md

A small MacPorts overlay: ports that are missing from, or behind, the official
tree. It is published as a signed sync source. Read `README.md` first, then
`docs/maintenance.md` for any port change and `docs/publishing.md` for anything
under `publish/` or `.github/`.

## Layout

```text
devel/<port>/Portfile, files/   docker-buildx-plugin, docker-compose-plugin,
                                docker-sandboxes, forgejo-runner
publish/build.sh                index, pack and sign the sync source
publish/ci/                     MacPorts setup on the GitHub macOS runner
.github/workflows/publish.yml   builds on PRs, signs and publishes on main
.github/workflows/rerun-publish.yml  reruns it when GitHub had no macOS runner
.github/workflows/test.yml      runs tests/ on PRs
.github/workflows/renovate.yml  opens update PRs; rules in renovate.json
scripts/update-port.py          sets the version, checksums and what follows from them
scripts/check-upstream.py       read-only version check against upstream and MacPorts
tests/                          packaging checks in a Linux container (real MacPorts base)
docs/                           maintenance, publishing, local checkout, ports/<port>.md
```

`PortIndex*` and `work/` are not committed.

## Commands

```sh
scripts/update-port.py PORT VERSION     # update a port
python3 scripts/check-upstream.py       # which ports are behind
python3 tests/test-check-upstream.py    # after changing check-upstream.py
python3 tests/test-update-port.py       # after changing update-port.py, renovate.json or a port
tests/run-in-docker.sh                  # lint, metadata and portindex for all ports
SBX_TARBALL=... BUILDX_BINARY=... FORGEJO_RUNNER_DISTFILE=... \
    tests/run-in-docker.sh              # deeper checks, one variable per port
shellcheck publish/build.sh publish/ci/install-macports.sh tests/*.sh
```

## Rules

1. **Versions and checksums come from real downloads.** Set them with
   `scripts/update-port.py`, which downloads the file MacPorts will fetch;
   never type them from memory or from release notes.
2. **Linux proves packaging, not behaviour.** No Darwin binary has ever run in
   the test container. Anything about runtime behaviour on macOS is
   "unverified" until it has been tried on a Mac; never state it as a result.
   `port lint` checks required fields, not the meaning of values.
3. **Results from a real Mac win over inference.**
4. **`revision`:** bump it when installed files change without a version
   change; reset it to `0` when the version changes.
5. **Runtime dependencies go in `depends_*`**, not only in documentation.
6. **Do not drop an override automatically** when the official tree catches
   up; follow "Dropping an override" in `docs/maintenance.md`.
7. **`check-upstream.py` only compares versions.** "All up to date" does not
   mean the ports are correct.
8. **Every port needs an entry in `check-upstream.py` and a match in
   `renovate.json`**; the script and `tests/test-update-port.py` fail on a
   Portfile they do not know.
9. **Nothing secret goes into the repository.** The signing key lives only in
   the `PORTS_SIGNIFY_SECKEY` secret; only `.pub` files belong in
   `publish/keys/`.
10. **Read before you write.** When asked to review, discuss or plan, only
    read and answer. Change files when asked to change them; if unsure, ask.

## After a change

Keep these in sync with the Portfiles:

- the ports table in `README.md` and `README.zh-CN.md` (the two READMEs carry
  the same content);
- the port's page under `docs/ports/`.

Tests read versions and checksums from the Portfiles. Do not repeat them
elsewhere: an update should change nothing but the port's directory.

## Style

- Documentation is in English, except `README.zh-CN.md`. Portfile comments and
  `notes` are in English.
- Follow the existing indentation and idioms of each Portfile. Keep changes
  minimal; do not refactor in passing.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/):
  `type(scope): description`, with a lowercase imperative description. Port
  changes use the port name as the scope:
  - `feat(<port>): add port`
  - `feat(<port>): update to X.Y.Z`
  - `fix(<port>): ...` for packaging fixes, usually with a `revision` bump
  - `feat(<port>): remove port`, when dropping an override

  Other changes use `docs`, `test`, `ci`, `build` or `chore`, with scopes such
  as `publish`, `tests` or `check-upstream`. When one commit updates several
  ports, leave out the scope and name the ports in the description.
- Shell scripts are POSIX `sh` unless they need bash, and must pass
  `shellcheck`.

## Environment notes

- On a Mac, MacPorts reads Portfiles as the unprivileged `macports` user. A
  checkout used as a `file://` source must stay world-readable
  (`chmod -R a+rX`), or `port install` fails with
  `Failed to open statefile`. See `docs/local-checkout.md`.
- Rewriting a file (`sed -i`, scripts) creates a new inode and can drop the
  executable bit. Check `git diff --summary` before committing.
- On some filesystems `cp` produces zero-filled files. If the repository reads
  as zeros inside a container, copy it with `tar cf - . | tar xf - -C <dst>`.
