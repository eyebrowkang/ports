# docker-buildx-plugin, docker-compose-plugin

Both ports also exist in the official MacPorts tree. They are kept here because
they differ from the official ports in three ways:

1. **Versions.** The official ports are updated irregularly and have been
   months behind upstream.
2. **Standalone commands.** `docker-buildx` and `docker-compose` are also
   installed in `${prefix}/bin`. Many scripts still call `docker-compose`.
3. **Completions.** Bash, Fish and Zsh completions for the standalone commands.

They also install Docker's own arm64 binaries instead of building from source.

`docker` itself, the Docker CLI, comes from the official tree. That port
follows upstream closely and already looks for plugins under the MacPorts
prefix, so there is no override for it here.

`scripts/check-upstream.py` reports when the official tree catches up with a
version. That alone is not a reason to drop an override; see
[maintenance.md](../maintenance.md#dropping-an-override).

## docker-buildx-plugin

- Installs Docker's signed `buildx-v<version>.darwin-arm64` binary unchanged,
  as `${prefix}/libexec/docker/cli-plugins/docker-buildx`, with a relative
  symlink `${prefix}/bin/docker-buildx`.
- The completions in `files/` were generated with
  `docker-buildx completion <shell>` by the Linux binary of the same release
  and are installed without edits:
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

The standalone `docker-buildx` and `docker-compose` commands do not go through
Docker's plugin discovery and always work. MacPorts' `docker` uses the first
match in:

1. the directories in `cliPluginsExtraDirs` in `config.json`, in array order
2. `cli-plugins/` in the active Docker config directory, normally
   `~/.docker/cli-plugins/`
3. `/usr/local/lib/docker/cli-plugins` and
   `/usr/local/libexec/docker/cli-plugins`
4. `${prefix}/lib/docker/cli-plugins` and
   `${prefix}/libexec/docker/cli-plugins`, where these ports install

So no configuration is needed, but a plugin that another installer left in one
of the first three places wins over the port. The last command under
[Checking an installation](#checking-an-installation) shows which file is used.

If a plugin is not found at all, check which client you are running. Another
`docker` (for example Docker Desktop's) may come first in `PATH`:

```sh
command -v docker
docker --version
docker buildx version
docker compose version
```

None of these needs a running daemon. If the client does not search the
directory that holds the plugins (a `docker` from elsewhere, or a different
MacPorts prefix), add that directory to `cliPluginsExtraDirs` in the active
`config.json`, normally `~/.docker/config.json`:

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
  rest. Appending the directory preserves the priority of existing entries.
  To override a stale copy in another extra directory, put the MacPorts
  directory before it. This affects every plugin in that directory.
- `DOCKER_CONFIG` or `docker --config <dir>` selects a different config
  directory (`--config` wins). Edit the `config.json` there; its
  `cli-plugins/` is the one searched automatically.

Run `docker buildx version` again to confirm; the daemon does not need a
restart.

## Checking an installation

```sh
docker --version
docker buildx version && docker-buildx version
docker compose version && docker-compose version
docker info --format '{{range .ClientInfo.Plugins}}{{.Name}} {{.Path}}{{"\n"}}{{end}}'
```

## Updating

On top of the general steps in [maintenance.md](../maintenance.md):

- **buildx:** `scripts/update-port.py` also regenerates the completions in
  `files/`. A diff there is expected when commands or flags changed.
- **compose:** nothing else; the wrappers in `files/` do not depend on the
  version.

To test the buildx staging and layout:

```sh
BUILDX_BINARY=/path/to/buildx-vX.Y.Z.darwin-arm64 tests/run-in-docker.sh
```
