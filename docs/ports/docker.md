# docker, docker-buildx-plugin, docker-compose-plugin

All three ports also exist in the official MacPorts tree. They are kept here
because they differ from the official ports in three ways:

1. **Plugin discovery.** This `docker` is patched to look for CLI plugins under
   the MacPorts prefix, so plugins installed by MacPorts work with no
   `config.json` change.
2. **Standalone commands.** `docker-buildx` and `docker-compose` are also
   installed in `${prefix}/bin`. Many scripts still call `docker-compose`.
3. **Completions and notes.** Bash, Fish and Zsh completions for all three,
   and `port notes` with setup hints.

`scripts/check-upstream.py` reports when the official tree catches up with a
version. That alone is not a reason to drop an override; see
[maintenance.md](../maintenance.md#dropping-an-override).

## docker

- Built from source (`github.com/docker/cli`) with the `golang` PortGroup.
  Upstream vendors its Go modules, so the build does not download any.
- `post-patch` rewrites two paths in `cli-plugins/manager/manager_unix.go`:
  `/usr/local/lib/` becomes `${prefix}/lib/` and `/usr/local/libexec/` becomes
  `${prefix}/libexec/`. Both patterns end with a slash so that the first one
  does not also match `/usr/local/libexec`. The CLI then searches:
  - `${prefix}/lib/docker/cli-plugins`
  - `${prefix}/libexec/docker/cli-plugins`
  - `/usr/lib/docker/cli-plugins`
  - `/usr/libexec/docker/cli-plugins`
  - and, as always, `cli-plugins/` in the active Docker config directory
- The version is injected with
  `-X github.com/docker/cli/cli/version.Version=${version}`.
- Man pages are generated with `go-md2man` (except `dockerd.8`, since there is
  no daemon on macOS). The upstream Bash, Fish and Zsh completions are
  installed.
- `go.toolchain_min` follows the Go version in upstream's `Dockerfile`.

## docker-buildx-plugin

- Installs Docker's signed `buildx-v<version>.darwin-arm64` binary unchanged,
  as `${prefix}/libexec/docker/cli-plugins/docker-buildx`, with a relative
  symlink `${prefix}/bin/docker-buildx`.
- The completions in `files/` were generated with
  `docker-buildx completion <shell>` from the Linux binary of the same release
  (after checking it against upstream's `checksums.txt`) and are installed
  without edits:
  - `share/bash-completion/completions/docker-buildx`
  - `share/fish/vendor_completions.d/docker-buildx.fish`
  - `share/zsh/site-functions/_docker-buildx`
- arm64 only. Depends on `port:docker` at run time.

## docker-compose-plugin

- Installs Docker's `docker-compose-darwin-aarch64` binary unchanged, as
  `${prefix}/libexec/docker/cli-plugins/docker-compose`, with a relative
  symlink `${prefix}/bin/docker-compose`.
- `docker compose ...` is completed by docker's own completion scripts. The
  wrappers in `files/` complete the standalone `docker-compose` command by
  forwarding to them:
  - `share/bash-completion/completions/docker-compose`
  - `share/fish/vendor_completions.d/docker-compose.fish`
  - `share/zsh/site-functions/_docker-compose`
- arm64 only. Depends on `port:docker` at run time.

## When a plugin is not found

No configuration is needed when:

- you run this overlay's `docker` and installed the plugins with the same
  MacPorts prefix;
- the plugins are in `cli-plugins/` of the active Docker config directory
  (normally `~/.docker/cli-plugins/`);
- you only use the standalone `docker-buildx` and `docker-compose` commands,
  which do not go through Docker's plugin discovery.

Otherwise, first check which client you are actually running. Another `docker`
(for example Docker Desktop's) may come first in `PATH`:

```sh
command -v docker
docker --version
docker buildx version
docker compose version
```

None of these needs a running daemon. If the client does not search the
directory that holds the plugins (an unpatched `docker`, a different MacPorts
prefix, or a custom plugin directory), add that directory to
`cliPluginsExtraDirs` in the active `config.json`, normally
`~/.docker/config.json`:

```json
{
  "cliPluginsExtraDirs": [
    "/opt/local/libexec/docker/cli-plugins"
  ]
}
```

- Use the directory that actually contains `docker-buildx` and
  `docker-compose`.
- Merge the key into the existing file. Keep `auths`, `credsStore` and the
  rest; if the array exists, append to it.
- `DOCKER_CONFIG` or `docker --config <dir>` selects a different config
  directory (`--config` wins). Edit the `config.json` there; its
  `cli-plugins/` is the one searched automatically.

Run `docker buildx version` again to confirm; the daemon does not need a
restart. The same hints are in `port notes docker`.

## Checking an installation

```sh
docker --version
docker buildx version && docker-buildx version
docker compose version && docker-compose version
docker info --format '{{range .ClientInfo.Plugins}}{{.Name}} {{.Path}}{{"\n"}}{{end}}'
```

## Updating

On top of the general steps in [maintenance.md](../maintenance.md):

- **docker:** check that both paths patched in
  `cli-plugins/manager/manager_unix.go` still exist, and sync
  `go.toolchain_min` with upstream's `Dockerfile`.
- **buildx:** compare the sha256 with upstream's `checksums-signed.txt`.
  Regenerate the completions from the Linux binary of the same release and
  update `files/` if they changed. Update the checksums that
  `tests/check-buildx-layout.py` expects.
- **compose:** compare the sha256 with the checksum file published with the
  release.

To test the buildx staging and layout:

```sh
BUILDX_BINARY=/path/to/buildx-vX.Y.Z.darwin-arm64 tests/run-in-docker.sh
```
