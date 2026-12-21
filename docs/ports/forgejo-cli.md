# forgejo-cli

[forgejo-cli](https://codeberg.org/forgejo-contrib/forgejo-cli) provides `fj`,
a command line client for Forgejo in the spirit of `gh`: issues, pull
requests, releases, repositories and Actions runs. Upstream releases Linux and
Windows binaries only, so the port builds it from source with the `cargo`
PortGroup. License: Apache-2.0 or MIT.

## Compared with the official port

The official tree added `devel/forgejo-cli` on 2026-12-21, at the same
version. For users of this source, this port shadows it. The differences:

- The official port lists every crate in `cargo.crates` and builds offline.
  This one downloads the crates during the build (see below).
- The official port links MacPorts' `libgit2` through pkg-config. This one
  bundles libgit2, so the result does not depend on which libgit2 is installed.
- This port also installs the license files and the README, and its `notes`
  explain how to log in to a self-hosted instance.

Whether these differences justify keeping the override is decided as described
in [Dropping an override](../maintenance.md#dropping-an-override).

## Build

- **Source.** The Portfile sets `master_sites ${homepage}/archive/`,
  `distname v${version}` and `dist_subdir ${name}` (as forgejo-runner does),
  and `worksrcdir ${name}`, because the archive unpacks to `forgejo-cli/`.
  Codeberg generates archives on demand; if a tag's checksum ever changes,
  suspect a regenerated archive before a moved tag.
- **Crates.** `Cargo.lock` lists about 300 crates, all from crates.io. Instead
  of listing them in `cargo.crates`, the port sets `cargo.offline_cmd --locked`:
  cargo downloads them during the build and checks them against the sha256
  sums in `Cargo.lock`. `--locked` also fails the build if `Cargo.lock` and
  `Cargo.toml` disagree, rather than resolving new versions. The build needs
  network access, which MacPorts allows by default.
- **Rust version.** The port uses the official `rust` and `cargo` ports.
  Upstream uses `edition = "2024"` (Rust 1.85 or later) and sets no
  `rust-version`.
- **Native libraries.** `fj` uses libgit2 through `git2`; HTTP goes through
  `reqwest` with rustls.

  | Library | Source | Why |
  | :--- | :--- | :--- |
  | libgit2 | bundled (`--features git2/vendored-libgit2`) | `libgit2-sys` accepts only a narrow range of system libgit2 versions. Without the feature, whether the system library is used depends on pkg-config and the installed version. Upstream's binaries bundle it too. |
  | libssh2 | bundled (`libssh2-sys` default) | The system library is only used when `LIBSSH2_SYS_USE_PKG_CONFIG` is set, and the port does not set it. |
  | OpenSSL | MacPorts `openssl3` (`openssl.branch 3`) | libssh2 needs it, and `Cargo.lock` has no `openssl-src` to bundle it. The PortGroup sets `OPENSSL_DIR` and adds the dependency. |
  | zlib | MacPorts `zlib` (`depends_lib port:zlib`) | `libz-sys` links `-lz`; the explicit dependency makes it `${prefix}/lib`. |

  On macOS, libgit2 uses the system's SecureTransport for HTTPS, not OpenSSL.
- **Build command.** `cargo build --release --locked --features git2/vendored-libgit2`.
  The `update-check` feature is left off, so `fj version --check` does not
  contact codeberg.org; MacPorts handles upgrades. Upstream's release profile
  enables LTO with one codegen unit, so the build takes a few minutes.

## Installed files

| Path | From |
| :--- | :--- |
| `${prefix}/bin/fj` | the build |
| `${prefix}/share/doc/forgejo-cli/{LICENSE-APACHE,LICENSE-MIT,README.md}` | the source archive |
| `${prefix}/share/bash-completion/completions/fj` | `fj completion bash` |
| `${prefix}/share/fish/vendor_completions.d/fj.fish` | `fj completion fish` |
| `${prefix}/share/zsh/site-functions/_fj` | `fj completion zsh` |

The completions are generated in `destroot` by the binary just built. Upstream
ships no man page.

## Using it

- Run `fj` as your normal user.
- **Logging in to a self-hosted instance:** create an access token at
  `https://<host>/user/settings/applications`, then run
  `fj -H <host> auth add-key` and paste it. `fj auth login` (browser OAuth)
  only works for instances whose OAuth client is built into `fj`, such as
  codeberg.org.
- Inside a clone of a repository on the instance, `fj` takes the instance and
  repository from the git remote, so `-H` can usually be left out.
- **Where logins are stored:**
  `~/Library/Application Support/forgejo-cli.forgejo-cli/keys.json`. It is
  plain JSON, not the keychain, created with mode `0600`. Keep it out of
  dotfiles and backups that leave the machine. `fj auth list` shows the
  entries and `fj auth logout <host>` removes one.
- **Shell completions** are installed; the shell only has to find them.
  - zsh: MacPorts' zsh already searches `${prefix}/share/zsh/site-functions`.
    For the system `/bin/zsh`, add
    `fpath=(/opt/local/share/zsh/site-functions $fpath)` to `~/.zshrc` before
    `compinit`. If it does not take effect, delete `~/.zcompdump*` and open a
    new terminal.
  - bash: the system `/bin/bash` is 3.2, too old for bash-completion 2. Install
    `bash` and `bash-completion` from MacPorts and source
    `/opt/local/etc/profile.d/bash_completion.sh` in `~/.bash_profile`.
  - forgejo-runner's completions live in the same directories, so this setup
    covers both.

## Updating

On top of the general steps in [maintenance.md](../maintenance.md):

1. The source archive is
   `https://codeberg.org/forgejo-contrib/forgejo-cli/archive/vX.Y.Z.tar.gz`.
   Check that it still unpacks to `forgejo-cli/`.
2. `Cargo.toml`: does `edition` or `rust-version` need a newer Rust than the
   official `rust` port?
3. `Cargo.lock`:
   - any `source` that is not crates.io (git dependencies)? `--locked` still
     works, but the build then needs access to that host;
   - did `libgit2-sys`, `libssh2-sys` or `openssl-sys` change major version?
     If so, revisit the table above;
   - does `git2` still have the `vendored-libgit2` feature? Without it the
     build fails.
4. Check upstream's `.woodpecker/publish.yml` for new required features or
   environment variables.
5. Run a real build with the new archive (needs network access for crates):

   ```sh
   FORGEJO_CLI_DISTFILE=/path/to/vX.Y.Z.tar.gz tests/run-in-docker.sh
   ```

   When the official `rust` port moves on, pick the matching toolchain image
   with `FORGEJO_CLI_RUST_IMAGE=rust:1.NN-slim-bookworm`.

## What the build test proves

`tests/stage-forgejo-cli.sh` runs the real MacPorts `checksum`, `extract`,
`build` and `destroot` phases in the Linux container, and
`tests/check-forgejo-cli-layout.py` checks the result: exactly the files listed
above with the right modes, `fj version` output, and the completions. Things
specific to the test container, none of which go into the Portfile:

- A Rust toolchain is copied from the `rust` image and linked by stub `rust`
  and `cargo` ports. `zlib` and `openssl3` are stubs too, with `openssl3`
  pointing at Debian's OpenSSL.
- The archive is passed in (the container's libcurl cannot fetch distfiles),
  and MacPorts still verifies its checksums.
- `configure.cc` drops `-m64`, as for forgejo-runner.
- `triplet.os=linux-gnu` is set on the command line, because the PortGroup's
  default Linux triplet is not a valid Rust target.

This builds a Linux binary. It proves the Portfile's phases and layout, not
how `fj` behaves on macOS. On a Mac, `otool -L $(which fj)` should list only
openssl3's `libssl` and `libcrypto`, `${prefix}/lib/libz.1.dylib` and system
libraries.
