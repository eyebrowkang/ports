# ports

[简体中文](README.zh-CN.md)

A small [MacPorts](https://www.macports.org/) overlay. It carries a few ports
that the official ports tree lacks or lags behind on; everything else keeps
coming from the official tree.

The overlay is published as a signed sync source, so using it takes one line in
`sources.conf` and a public key. There is no need to clone this repository or
run `portindex`.

This is an unofficial project. It is not affiliated with the MacPorts project,
Docker, Inc. or Forgejo.

## Ports

| Port | Kind | What it provides |
| :--- | :--- | :--- |
| `docker` | override | Docker CLI built from source. Finds CLI plugins installed by MacPorts without any `config.json` change. Man pages and Bash/Fish/Zsh completions. |
| `docker-buildx-plugin` | override | Docker's official arm64 Buildx binary as a CLI plugin, plus a standalone `docker-buildx` command and completions. |
| `docker-compose-plugin` | override | Docker's official arm64 Compose binary as a CLI plugin, plus a standalone `docker-compose` command and completions. |
| `docker-sandboxes` | new | Docker Sandboxes (`sbx`), Docker's official prebuilt bundle. Runs agents in microVMs; no Docker Engine needed. Apple Silicon, macOS 14 or later. |
| `forgejo-runner` | new | [Forgejo Actions runner](https://code.forgejo.org/forgejo/runner), built from source (upstream ships Linux binaries only). |
| `forgejo-cli` | override | [`fj`](https://codeberg.org/forgejo-contrib/forgejo-cli), a command line client for Forgejo, built from source with a bundled libgit2. |

*Override* means the official tree has a port of the same name. MacPorts uses
the first source that has a port, so with this source listed first, these
versions win. Current versions are in each `Portfile` (or run
`port info <port>`).

Apple Silicon is the main target. The source also works on Intel Macs, but the
Buildx, Compose and sbx ports are arm64 only, and nothing here is tested on
Intel.

## Using the sync source

MacPorts only accepts a tarball source whose signature it can verify, so the
setup has two steps.

**1. Trust the signing key** (once). The key comes from this repository on
GitHub, not from the mirror:

```sh
sudo curl -fsSL -o /opt/local/etc/macports/eyebrowkang-ports.pub \
    https://raw.githubusercontent.com/eyebrowkang/ports/main/publish/keys/eyebrowkang-ports.pub
echo /opt/local/etc/macports/eyebrowkang-ports.pub | sudo tee -a /opt/local/etc/macports/pubkeys.conf
```

**2. Add the source** to `/opt/local/etc/macports/sources.conf`, on its own
line *above* the line tagged `[default]`:

```text
rsync://ports.utlas.de/macports/ports.tar.gz
rsync://rsync.macports.org/macports/release/tarballs/ports.tar.gz [default]
```

Keep `[default]` on the official line; do not add it to this one. Then sync:

```sh
sudo port sync
port file docker    # .../sources/ports.utlas.de/macports/ports/devel/docker/Portfile
```

From now on `sudo port selfupdate` and `sudo port sync` update this source
together with the official one.

Good to know:

- **HTTPS instead of rsync.** If outgoing TCP port 873 is blocked, use
  `https://ports.utlas.de/ports.tar.gz` instead. MacPorts 2.12.7 has a bug in
  this path: run non-interactively (scripts, launchd, `-q`) and without `-v`,
  it fails with `can't read "verboseflag"`. It works in a terminal or with
  `-v`; the fix ships with MacPorts 2.13.0. rsync is not affected.
- **HTTPS: ports missing after a failed first sync.** If the first sync fails,
  for example because the key was not trusted yet, MacPorts takes the source as
  up to date from then on and `port sync` finds nothing to do. Run
  `sudo port -v -f sync` once.
- **What the key is trusted for.** The tarball and the indexes are signed in
  GitHub Actions with a key kept as a repository secret; the mirrors hold no
  keys and cannot forge files. Keys listed in `pubkeys.conf` are also accepted
  for binary archives (this project publishes none). Trusting a ports source
  already means trusting its Portfiles, which MacPorts runs with root
  privileges, so the key adds no further trust.
- **Indexes.** The mirror carries a prebuilt PortIndex for Apple Silicon on
  macOS 11 to 27. On other platforms MacPorts builds the index locally after
  each sync, which is automatic and only a little slower.
- **Updates.** A push to `main` reaches the mirror once the publish workflow
  has finished, plus up to five minutes.
- **Keep the URL as it is.** MacPorts stores the source under a directory
  named after the host and path, so the line must be exactly the same on
  every machine and over time.

To stop using the source, remove both lines you added and run
`sudo port sync`. Installed ports stay installed. If the official tree has an
older version, `port upgrade` will not downgrade; reinstall with
`sudo port uninstall <port> && sudo port install <port>`.

## Installing the ports

### Docker CLI, Buildx and Compose

```sh
sudo port install docker docker-buildx-plugin docker-compose-plugin
docker --version
docker buildx version
docker compose version
docker-buildx version     # the standalone commands work too
docker-compose version
```

These need no daemon to check versions. To run containers you need a Docker
daemon, for example `sudo port install colima && colima start`, or a remote
engine with `export DOCKER_HOST=ssh://user@host`.

The patched `docker` finds plugins installed with the same MacPorts prefix,
and plugins in `~/.docker/cli-plugins/`, without configuration. If another
`docker` comes first in your `PATH`, see
[docs/ports/docker.md](docs/ports/docker.md#when-a-plugin-is-not-found).

### Docker Sandboxes

```sh
sudo port install docker-sandboxes
sbx version     # as your normal user, never with sudo
sbx login
```

Stop the per-user daemon (`sbx daemon stop`) before upgrading or uninstalling.
See [docs/ports/docker-sandboxes.md](docs/ports/docker-sandboxes.md).

### Forgejo Runner

```sh
sudo port install forgejo-runner    # builds from source; downloads Go modules
forgejo-runner --version
forgejo-runner generate-config > config.yml
```

Run the runner as your normal user. Registration and host-label jobs are
described in [docs/ports/forgejo-runner.md](docs/ports/forgejo-runner.md).

### Forgejo CLI

```sh
sudo port install forgejo-cli       # builds from source; downloads crates
fj version
fj -H <forgejo host> auth add-key   # paste a token from /user/settings/applications
```

See [docs/ports/forgejo-cli.md](docs/ports/forgejo-cli.md) for login details,
where the token is stored and shell completions.

### Upgrading

```sh
sbx daemon stop                     # only if docker-sandboxes is installed
sudo port selfupdate
sudo port upgrade outdated
```

## Working from a local checkout

To test changes before they are published, use a clone as a `file://` source
instead. MacPorts reads Portfiles as an unprivileged `macports` user, which
cannot enter a home directory on current macOS, so clone into
`/Users/Shared`:

```sh
git clone https://github.com/eyebrowkang/ports.git /Users/Shared/ports
chmod -R a+rX /Users/Shared/ports
cd /Users/Shared/ports && portindex
```

Then add `file:///Users/Shared/ports` above the `[default]` line, in place of
the rsync line. Run `portindex` again after every change. Details and the
alternatives are in [docs/local-checkout.md](docs/local-checkout.md).

## Repository layout

```text
devel/<port>/      Portfiles and their files/
publish/           builds, signs and packs the sync source (docs/publishing.md)
scripts/           check-upstream.py: compares versions with upstream and MacPorts
tests/             packaging checks in a Linux container with real MacPorts base
docs/              per-port notes, maintenance and publishing
```

- [docs/maintenance.md](docs/maintenance.md): updating, adding and removing
  ports, and the tests.
- [docs/publishing.md](docs/publishing.md): how the sync source is built,
  signed and mirrored.
- [docs/local-checkout.md](docs/local-checkout.md): using a clone as a source.
- [docs/ports/](docs/ports/): what each port does differently and why.

Issues and pull requests are welcome. Pull requests are indexed on a macOS
runner, so a Portfile that does not parse fails the check.

## License

The Portfiles, scripts, tests and documentation in this repository are under
the [MIT License](LICENSE). The software they install keeps its own license:
Docker CLI, Buildx and Compose are Apache-2.0, Docker Sandboxes is proprietary,
Forgejo Runner is GPL-3.0-or-later, and forgejo-cli is Apache-2.0 or MIT. This
repository and its sync source distribute recipes only; the software itself is
downloaded from its upstream.
