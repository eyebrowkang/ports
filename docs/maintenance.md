# Maintenance

This overlay follows upstream releases; it does not review or change what
upstream ships. When upstream publishes a macOS binary, the port installs it
unchanged. When it does not, the port builds from source. `docker` is the
deliberate exception: it is built from source to keep the plugin path patch
(see [ports/docker.md](ports/docker.md)).

Two rules apply throughout:

- **Versions and checksums come from real downloads**, never from memory or
  from release notes.
- **Linux tests prove packaging, not behaviour.** The test container runs the
  real MacPorts base, but it never executes a Darwin binary. Whether a port
  builds and runs on macOS is only known once someone has tried it on a Mac;
  say so explicitly until then.

## Tools

```sh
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
| `FORGEJO_CLI_DISTFILE=/path/to/vX.Y.Z.tar.gz` | a real forgejo-cli build (needs network access) |

Every check must pass. They prove syntax, required fields, the index, the
`destroot` layout and that upstream bytes are installed unchanged; the build
checks also prove the Portfile's phases on Linux. `port lint` catches missing
required fields, but not wrong values (an invalid `license` passes, for
example).

Pull requests also run the publish workflow without signing. It indexes the
tree on a macOS runner for every published platform, so a Portfile that fails
to parse on macOS fails the pull request.

## Updating a port

1. **Find what changed.** Run `check-upstream.py`, then read the upstream
   release notes.
2. **Edit the Portfile.** Where the version lives depends on the kind of port:

   | Kind | Ports | Version is in |
   | :--- | :--- | :--- |
   | Go source (`golang` PortGroup) | docker, forgejo-runner | `go.setup <path> <version> v` |
   | Rust source (`cargo` PortGroup) | forgejo-cli | `version` |
   | Prebuilt upstream binary | docker-buildx-plugin, docker-compose-plugin, docker-sandboxes | `version` |

   Set `revision` back to `0` when the version changes.
3. **Update the checksums** from the file MacPorts will fetch. For GitHub
   source archives that is `https://github.com/<owner>/<repo>/archive/vX.Y.Z.tar.gz`
   (not `/tarball/`, which has different bytes). Python computes all three
   values:

   ```sh
   python3 -c 'import hashlib, sys; d = open(sys.argv[1], "rb").read(); print("rmd160", hashlib.new("ripemd160", d).hexdigest()); print("sha256", hashlib.sha256(d).hexdigest()); print("size  ", len(d))' file.tar.gz
   ```

   Where upstream publishes checksums, compare the sha256.
4. **Do the port-specific checks** in its page under [ports/](ports/): the
   docker patch, Go and Rust toolchain minimums, the sbx file list, and so on.
5. **Update the tests:** the expected version in `tests/check-port.sh`, and
   for sbx `SBX_VERSION` in `tests/run-all.sh`; for buildx, the checksums in
   `tests/check-buildx-layout.py`.
6. **Run the tests**, including the deeper check for the port you changed.
7. **Commit** with a [Conventional Commits](https://www.conventionalcommits.org/)
   message such as `feat(docker): update to 29.10.2`. Several ports can go
   into one commit (`feat: update docker to 29.10.2 and buildx to 0.39.1`);
   mention layout changes in the body.

If an update needs user action (stopping a daemon, migrating a setting), add
it to the port's `notes`.

## Adding a port

1. **Choose how to package it**, in this order of preference:
   1. upstream publishes a macOS binary: install it unchanged (like
      docker-sandboxes or docker-buildx-plugin);
   2. upstream is Go or Rust source: build it with the PortGroup (like
      forgejo-runner or forgejo-cli);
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
3. **Add it to the tests:** a `check_port` line in `tests/check-port.sh`, and
   raise the expected number of parsed ports there. If `port lint` needs an
   official port the test image does not have (dependencies must resolve),
   add it to the sparse checkout in `tests/Dockerfile.macports` and rebuild
   the image (`docker rmi macports-lint:2.12.6`). For prebuilt bundles,
   consider a layout check like `tests/stage-port.tcl` and
   `tests/check-layout.py`.
4. **Add it to `scripts/check-upstream.py`:** an entry in `PORTS` with the
   upstream repository (`owner/repo` for GitHub, `host/owner/repo` for
   Forgejo or Gitea) and the regex that reads its version.
5. **Document it:** a row in the ports table of both `README.md` and
   `README.zh-CN.md`, and a page under [ports/](ports/) if anything about it
   is unusual (layout, patches, platform limits, build-time network access).
6. **Run the tests**, then install and run the port on a Mac.

## Dropping an override

MacPorts uses the first source that has a port, so an override keeps
shadowing the official port even after the official one is newer.
`check-upstream.py` reports when the official version has caught up.

Do not drop an override automatically. Check whether what it adds (patches,
completions, symlinks, notes) is still needed:

- If not, remove the port directory, its line in `tests/check-port.sh` (and
  the expected count), its entry in `check-upstream.py`, its rows in both
  READMEs and its documentation.
- If so, keep it and record the reason in its page under [ports/](ports/).

Users who installed the override keep their version until they upgrade. If
the official version is lower, they need to reinstall the port.

## Pitfalls

- **`revision`:** bump it when the installed files change without a version
  change; reset it to `0` when the version changes.
- **Build-time network access:** forgejo-runner and forgejo-cli download
  modules and crates while building. That works with MacPorts' default
  `sandbox_network no`.
- **Zero-filled copies:** on some filesystems `cp` produces files full of
  zeros (a `copy_file_range` issue). If the repository reads as zeros inside a
  container, copy it with `tar cf - . | tar xf - -C <dst>` and mount the copy.
- **Lost permissions:** tools that rewrite files (`sed -i`, scripts) create a
  new inode and can drop the executable bit. Check `git diff --summary` before
  committing.
- **Publishing:** the sync source rebuilds on every push to `main`. See
  [publishing.md](publishing.md) before changing `publish/` or the workflow.
