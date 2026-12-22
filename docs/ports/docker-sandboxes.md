# docker-sandboxes

[Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`) runs coding
agents in isolated microVMs. This port installs Docker's official prebuilt
bundle from [docker/sbx-releases](https://github.com/docker/sbx-releases)
(`DockerSandboxes-darwin.tar.gz`). The official MacPorts tree has no such port.

- **Apple Silicon only.** Docker publishes no x86_64 build.
- **macOS 14 or later** (`platforms {darwin >= 23}`). A `pre-fetch` check
  stops the install early on other systems.
- **No Docker Engine needed.** `sbx` starts its own microVMs with
  `Hypervisor.framework`; the kernel and the VM image are inside the bundle.
- **Proprietary.** The bundle is under Docker's own license
  (`license Restrictive`).

## Layout

The release is a macOS app bundle:

- `Sbx.app/`: the binaries (`Contents/MacOS/{sbx,llmman}`), microVM helpers
  (`Contents/Helpers/`, with `Contents/libexec` a symlink to it), VM resources
  (`Contents/Resources/libexec/`) and completions
  (`Contents/Resources/completions/`).
- `bin/sbx`, `bin/llmman`: relative symlinks into `Sbx.app/Contents/MacOS/`.
- `LICENSE`, `THIRD-PARTY-NOTICES`.

`sbx` finds its helpers relative to its own path and is code-signed, so the
port copies `bin`, `Sbx.app`, `LICENSE` and `THIRD-PARTY-NOTICES` unchanged to
`${prefix}/libexec/docker-sandboxes/`. MacPorts does not strip or rewrite any
of it. The only additions are:

- `${prefix}/bin/sbx`, a symlink straight to
  `../libexec/docker-sandboxes/Sbx.app/Contents/MacOS/sbx`;
- the bundle's completions, copied to
  `share/bash-completion/completions/sbx`, `share/zsh/site-functions/_sbx` and
  `share/fish/vendor_completions.d/sbx.fish`.

The Mach-O files only link system frameworks and libraries inside the bundle,
so the port has no MacPorts dependencies.

## Supported macOS versions

Most Mach-O files in the release record `minos 26.0` in `LC_BUILD_VERSION`,
which would suggest macOS 26 or later. That is the default of the SDK Docker
builds with, not a real requirement:

- Docker's documentation and its Homebrew cask state macOS 14 or later.
- Upstream issue [#496](https://github.com/docker/sbx-releases/issues/496)
  shows sbx running on macOS 15.7.
- Issues [#14](https://github.com/docker/sbx-releases/issues/14) and
  [#433](https://github.com/docker/sbx-releases/issues/433) show early sbx
  releases failing on macOS 14 because `hv_gic_config_create`, an API added in
  macOS 15, was missing.

The port follows Docker's stated policy and allows macOS 14 and later. Running
sbx on macOS 15 has not been tested by this project yet.

## Using it

- Run `sbx` as your normal user, never with `sudo`.
- `sbx` runs a per-user daemon. Stop it with `sbx daemon stop` before
  upgrading or uninstalling the port.
- The port starts no services and does not log in. Uninstalling leaves sandbox
  and user data in place.
- Read the [release notes](https://github.com/docker/sbx-releases/releases)
  before upgrading; some releases change settings. The `port notes` of the
  port mention the recent ones.

## Updating

On top of the general steps in [maintenance.md](../maintenance.md):

1. Read the release notes for changed settings and required actions, and
   update `notes` in the Portfile.
2. Run the layout test with the new tarball, as the `Test` workflow does:

   ```sh
   SBX_TARBALL=/path/to/DockerSandboxes-darwin.tar.gz tests/run-in-docker.sh
   ```

   It stages the real `destroot` and checks that every file of the release
   keeps its bytes and permissions, that the bundle symlinks are intact, and
   that `bin/sbx` and the three completions are in place. If it fails because
   files were added, removed or moved, update the `destroot` block, the
   completion paths and `tests/check-layout.py`. This happened before, when
   0.46.0 replaced a flat `bin/ libexec/ completions/` layout with `Sbx.app`.

The Linux test container proves the packaging only. Whether sbx starts, logs
in and runs sandboxes can only be checked on a Mac.
