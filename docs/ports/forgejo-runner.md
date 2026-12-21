# forgejo-runner

[Forgejo Runner](https://code.forgejo.org/forgejo/runner) is the daemon that
runs Forgejo Actions jobs. Upstream releases Linux binaries only and the
official MacPorts tree has no port, so this one builds it from source with the
`golang` PortGroup. License: GPL-3.0-or-later.

Upstream supports and tests Linux only. The runner builds for macOS, and jobs
with a host label have run successfully on a Mac with this port (13.2.0,
against Forgejo 16.0.6). Docker labels have not been tested.

## Build

- **Source.** `go.setup` only knows the download URLs of a few forges, and
  `code.forgejo.org` is not one of them, so the Portfile sets
  `master_sites ${homepage}/archive/` and `distname v${version}`. It also sets
  `dist_subdir ${name}`: the PortGroup would otherwise store every Go port's
  distfiles in a shared `go/` directory, where a file named only after a tag
  (`v13.3.0.tar.gz`) could clash with another project's.
- **Archive checksums.** Forgejo generates source archives on demand. If the
  checksum of a tag ever changes, suspect a regenerated archive before a moved
  tag.
- **Go modules.** Upstream does not vendor its dependencies. Instead of listing
  every module in `go.vendors`, the port sets `go.offline_build no`: `go`
  downloads the modules during the build and verifies them against `go.sum`.
  The build therefore needs network access. MacPorts allows that by default;
  with `sandbox_network yes` in `macports.conf` the build fails.
- **Go version.** `go.toolchain_min` copies the `go` directive of `go.mod`. The
  PortGroup sets `GOTOOLCHAIN=local`, so the `toolchain` line in `go.mod` never
  triggers a download.
- **Version string.** The build passes
  `-ldflags "-X code.forgejo.org/forgejo/runner/v13/internal/pkg/ver.version=v${version}"`,
  like upstream's `Makefile`. The module path contains the major version
  (`/v13`). When upstream moves to v14 the path must change too, or `-X` has no
  effect and the runner reports version `dev`.
- **No static build.** Upstream's `-tags 'netgo osusergo'` and
  `-extldflags "-static"` are for static Linux binaries. macOS cannot link
  statically, and the default build uses the system resolver and user lookup.

## Installed files

| Path | From |
| :--- | :--- |
| `${prefix}/bin/forgejo-runner` | the build |
| `${prefix}/share/doc/forgejo-runner/{LICENSE,README.md}` | the source archive |
| `${prefix}/share/bash-completion/completions/forgejo-runner` | `forgejo-runner completion bash` |
| `${prefix}/share/fish/vendor_completions.d/forgejo-runner.fish` | `forgejo-runner completion fish` |
| `${prefix}/share/zsh/site-functions/_forgejo-runner` | `forgejo-runner completion zsh` |

The completions are generated in `destroot` by the binary just built (cobra's
`completion` command, which upstream hides). The port installs no launchd
service, writes no configuration and registers no runner.

## Running it

Run the runner as your normal user, not with `sudo`. In v13 the `register`
command is deprecated; create the runner in the web UI instead (see the
[registration docs](https://forgejo.org/docs/latest/admin/actions/registration/)):

1. In Forgejo, go to `/user/settings/actions/runners` (or the organisation or
   instance equivalent), choose **Create new runner** and note the UUID and the
   token. A user-level runner only runs jobs of your own repositories.
2. Generate a configuration and keep it private, since it holds the token:

   ```sh
   forgejo-runner generate-config > config.yml
   chmod 600 config.yml
   ```

   Then set the labels and the connection:

   ```yaml
   runner:
     labels: ["macos-arm64:host"]
   server:
     connections:
       forgejo:
         url: https://<forgejo host>/
         uuid: <UUID>
         token: <token>
   ```

3. Start it in the foreground: `forgejo-runner daemon -c config.yml`.

Notes:

- Jobs with a `host` label run directly on the Mac as the runner's user.
  `docker://` labels need a reachable Docker daemon, such as Colima.
- Host jobs get no bundled Node.js. Actions that `uses:` JavaScript (such as
  `actions/checkout`) need `node` and `git` in the runner's `PATH`. A runner
  started from a shell inherits its `PATH`; a launchd job has to set one.

## Updating

On top of the general steps in [maintenance.md](../maintenance.md):

1. The source archive is
   `https://code.forgejo.org/forgejo/runner/archive/vX.Y.Z.tar.gz`.
2. Sync `go.toolchain_min` with the `go` directive in `go.mod`, and check that
   the official MacPorts `go` is at least that version.
3. On a major version change, update the module path in the `-X` flag.
4. Check whether upstream's `Makefile` changed the version variable in
   `LDFLAGS`.
5. Older release branches still get maintenance releases, so the newest
   release is not always the highest version. `/releases/latest` and
   `port livecheck` can point at an older series; the port sets
   `livecheck.type none` and `scripts/check-upstream.py` picks the highest
   stable version instead. After changing that logic, run
   `python3 tests/test-check-upstream.py`.
6. Run a real build with the new archive (needs network access for Go
   modules):

   ```sh
   FORGEJO_RUNNER_DISTFILE=/path/to/vX.Y.Z.tar.gz tests/run-in-docker.sh
   ```

   When `go.mod` moves to a newer Go series, pick a matching toolchain image
   with `FORGEJO_RUNNER_GO_IMAGE=golang:1.NN`.

## What the build test proves

`tests/stage-forgejo-runner.sh` runs the real MacPorts `checksum`, `extract`,
`build` and `destroot` phases in the Linux container, and
`tests/check-forgejo-runner-layout.py` checks the result: exactly the files
listed above, `0755` for the binary and `0644` for the rest, the expected
`--version` output, and the three completion files. Things specific to the
test container, none of which go into the Portfile:

- The official `go` port depends on subports that do not exist on Linux. A stub
  `go` port links a Go toolchain copied from the `golang` image.
- MacPorts' libcurl in the container cannot fetch distfiles, so the archive is
  passed in, and MacPorts still verifies its checksums.
- Debian's gcc on aarch64 rejects the `-m64` flag MacPorts adds, so
  `configure.cc` points at a wrapper that drops it.

This builds a Linux binary. It proves the Portfile's phases and layout, not
how the runner behaves on macOS.
