# Maintenance

This overlay follows upstream releases; it does not review or change what
upstream ships. When upstream publishes a macOS binary, the port installs it
unchanged. When it does not, the port builds from source.

Two rules apply throughout:

- **Versions and checksums come from real downloads**, never from memory or
  from release notes.
- **Linux tests prove packaging, not behaviour.** The test container runs the
  real MacPorts base, but it never executes a Darwin binary. Whether a port
  builds and runs on macOS is only known once someone has tried it on a Mac;
  say so explicitly until then.

## Tools

```sh
scripts/update-port.py PORT VERSION  # update a port, checksums included
python3 scripts/check-upstream.py    # which ports are behind
tests/run-in-docker.sh               # lint, metadata and portindex for every port
```

`check-upstream.py` only reads APIs. For each port it prints the version here,
the latest upstream release and the version in the official tree. It exits
with status 2 if any port could not be compared, including a Portfile it has
no entry for. It does not download, checksum or test anything, so "all up to
date" says nothing else about the ports.

`tests/run-in-docker.sh` builds an image with MacPorts base compiled from
source (`tests/Dockerfile.macports`) and runs `tests/run-all.sh` in it. Extra
variables add deeper checks for one port each:

| Variable | Adds |
| :--- | :--- |
| `BUILDX_BINARY=/path/to/buildx-vX.Y.Z.darwin-arm64` | buildx `destroot` staging and layout |
| `SBX_TARBALL=/path/to/DockerSandboxes-darwin.tar.gz` | sbx `destroot` staging and layout |
| `FORGEJO_RUNNER_DISTFILE=/path/to/vX.Y.Z.tar.gz` | a real forgejo-runner build (needs network access) |

Every check must pass. They prove syntax, required fields, the index, the
`destroot` layout and that upstream bytes are installed unchanged; the build
checks also prove the Portfile's phases on Linux. `port lint` catches missing
required fields, but not wrong values (an invalid `license` passes, for
example).

Pull requests run all of these, deeper checks included, in the `Test` workflow
(`.github/workflows/test.yml`), after verifying every port's checksums against
a fresh download. They also run the publish workflow without signing. It
indexes the tree on a macOS runner for every published platform, so a Portfile
that fails to parse on macOS fails the pull request.

## Updating a port

An update normally changes only fixed lines of the Portfile: the version and
the three checksums. Renovate prepares it as a pull request; the rest is a
[review](#reviewing-an-update). To do it by hand, or for a version Renovate
does not offer:

```sh
scripts/update-port.py docker-compose-plugin 5.8.1
```

The script downloads the file MacPorts will fetch and sets everything that
follows from the version:

- the `version` or `go.setup` line and the checksums. A GitHub release asset
  must also match the sha256 GitHub publishes for it;
- `revision`, back to `0` when the file changed;
- for Go ports, `go.toolchain_min` and the module path in the `-X` flag, from
  `go.mod`. It stops if the variable that `-X` sets is gone;
- for docker-buildx-plugin, the completions in `files/`.

Without a version it does the same for the version already in the Portfile. It
never edits `destroot`, `notes` or documentation.

Then [review the update](#reviewing-an-update), run the tests including the
deeper check for the port, and commit with a
[Conventional Commits](https://www.conventionalcommits.org/) message such as
`feat(docker-buildx-plugin): update to 0.39.1`. Several ports can go into one
commit (`feat: update buildx to 0.39.1 and compose to 5.8.1`); mention layout
changes in the body.

### Reviewing an update

Green checks mean that the checksums match, the port still installs what the
tests expect, and the Portfile parses on macOS. They do not show whether the
software works on a Mac. Before merging, which publishes the port:

1. **Read the release notes** in the pull request. If the update needs user
   action (stopping a daemon, migrating a setting), add it to the port's
   `notes`.
2. **Do the port-specific checks** in its page under [ports/](ports/).
3. **Look at the official version** in the comment on the pull request. If it
   has caught up, consider [dropping the override](#dropping-an-override).
4. If in doubt, try the branch on a Mac from a
   [local checkout](local-checkout.md).

You can push fixes to Renovate's branch. It then leaves the branch alone, so
do that last.

## Renovate

The `Renovate` workflow (`.github/workflows/renovate.yml`) runs every day and
on demand. It opens one pull request per port with a new version, and others
for the tools this repository pins: MacPorts base (test image and publish
runner), the Go image of the build test, GitHub Actions, runner images, and
Renovate itself once a month. The rules are in `renovate.json`. The issue
"Dependency Dashboard" lists everything it found, including what waits for an
approval there. Nothing is merged automatically.

- **How a port is updated.** Renovate raises the version, then runs
  `scripts/update-port.py` on the branch before committing. If the script
  fails, the pull request says so and its `renovate/artifacts` status fails.
  Fix the cause, then tick the retry box in the pull request.
- **Which ports it finds.** `renovate.json` recognises prebuilt binaries from
  GitHub releases and Go ports from `code.forgejo.org`. Another kind of port
  needs another entry in `customManagers`; `tests/test-update-port.py` fails
  for a Portfile that no entry matches.
- **Token.** Secret `RENOVATE_TOKEN`: a fine-grained personal access token
  limited to this repository, with read and write access to Contents, Issues,
  Pull requests, Commit statuses and Workflows. When it expires, the workflow
  fails; replace the secret.
- **Inactivity.** GitHub disables scheduled workflows after 60 days without a
  commit. Enable it again on the Actions page.

## Adding a port

1. **Choose how to package it**, in this order of preference:
   1. upstream publishes a macOS binary: install it unchanged (like
      docker-sandboxes or docker-buildx-plugin);
   2. upstream is Go or Rust source: build it with the PortGroup (like
      forgejo-runner);
   3. the official tree has an outdated port: copy its directory, keep its
      patches and `files/`, then update it.
2. **Write `<category>/<name>/Portfile`**, with patches and other files in
   `files/`.
   - Reuse PortGroups, and model the Portfile on official ports of the same
     kind.
   - Declare every runtime dependency in `depends_run` or `depends_lib`; a
     note in the documentation is not enough.
   - Arm64-only software gets `supported_archs arm64`, plus `platforms` for
     the oldest supported macOS.
   - Do not let MacPorts modify signed binaries: no stripping, no `reinplace`
     on Mach-O files.
   - Set `maintainers {@eyebrowkang} openmaintainer`, or your own handle if
     you will maintain it.
3. **Add it to the tests.** Lint and metadata checks find it by themselves. If
   `port lint` needs an official port the test image does not have
   (dependencies must resolve), add it to the sparse checkout in
   `tests/Dockerfile.macports`. For prebuilt bundles, consider a layout check
   like `tests/stage-port.tcl` and `tests/check-layout.py`.
4. **Make its updates known:** an entry in `PORTS` in
   `scripts/check-upstream.py` with the upstream repository (`owner/repo` for
   GitHub, `host/owner/repo` for Forgejo or Gitea) and the regex that reads
   its version, and a match in `renovate.json` (see [Renovate](#renovate)).
   Check that `scripts/update-port.py <name>` leaves the Portfile unchanged.
5. **Document it:** a row in the ports table of both `README.md` and
   `README.zh-CN.md`, and a page under [ports/](ports/) if anything about it
   is unusual (layout, patches, platform limits, build-time network access).
6. **Run the tests**, then install and run the port on a Mac.

## Dropping an override

MacPorts uses the first source that has a port, so an override keeps
shadowing the official port even after the official one is newer.
`check-upstream.py` reports when the official version has caught up.

Do not drop an override automatically. Read the official Portfile and check
whether what the override adds (patches, completions, symlinks, notes) is still
missing there and still needed:

- If not, remove the port directory, its entry in `check-upstream.py`, its
  rows in both READMEs and its documentation.
- If so, keep it and record the reason in its page under [ports/](ports/).

Users who installed the override keep their version until they upgrade. If
the official version is lower, they need to reinstall the port.

## Pitfalls

- **`revision`:** bump it when the installed files change without a version
  change; reset it to `0` when the version changes.
- **Build-time network access:** forgejo-runner downloads Go modules while
  building. That works with MacPorts' default `sandbox_network no`.
- **Zero-filled copies:** on some filesystems `cp` produces files full of
  zeros (a `copy_file_range` issue). If the repository reads as zeros inside a
  container, copy it with `tar cf - . | tar xf - -C <dst>` and mount the copy.
- **Lost permissions:** tools that rewrite files (`sed -i`, scripts) create a
  new inode and can drop the executable bit. Check `git diff --summary` before
  committing.
- **Publishing:** the sync source rebuilds on every push to `main`. See
  [publishing.md](publishing.md) before changing `publish/` or the workflow.
