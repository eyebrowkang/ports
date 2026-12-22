# Publishing the sync source

The sync source gives users the same experience as the official
`rsync://rsync.macports.org/macports/release/tarballs/ports.tar.gz`: one line
in `sources.conf`, no clone, no local `portindex`. Setup for users is in the
[README](../README.md#using-the-sync-source).

```text
push to main ──► GitHub Actions (macOS 15, arm64)
                  portindex per platform → ports.tar.gz + PortIndex_darwin_*
                  signify signatures
                  └─► release "snapshot", asset bundle.sig (signed tar.gz)
                                ▲ polled every 5 minutes, verified
mirror ─────────────────────────┘ releases/<time>-<commit>/, "current" symlink swapped atomically
   ├─ rsyncd   rsync://ports.utlas.de/macports/ports.tar.gz
   └─ HTTPS    https://ports.utlas.de/ports.tar.gz
```

The private key exists only as a GitHub Actions secret. Mirrors hold no key:
a compromised mirror cannot forge ports, because clients reject files whose
signature does not verify.

## The workflow

`.github/workflows/publish.yml` runs on every push to `main`, on manual
dispatch, and on pull requests:

1. Install MacPorts from the official package
   (`publish/ci/install-macports.sh`, version and checksum pinned). Its default
   source is a sparse checkout of the official tree's `_resources`, which is
   all `portindex` needs to resolve PortGroups; the full tree is never synced.
2. Build with `publish/build.sh`, using the platform variables from
   [mpbb](https://github.com/macports/mpbb)'s `index_vars`, the same ones the
   official indexes are built with.
3. On `main` and manual runs: sign, then upload `bundle.sig` to the release
   `snapshot` (a pre-release whose asset is replaced each time). Pull requests
   build without signing and upload nothing.

Settings it needs:

- secret `PORTS_SIGNIFY_SECKEY`: the full contents of the signify secret key
  file, created without a passphrase;
- the matching public key committed as `publish/keys/eyebrowkang-ports.pub`
  (`build.sh` uses the first `*.pub` there and publishes it with the files).

### When no macOS runner is available

GitHub sometimes has no macOS runner to spare. A job that waits for about 15
minutes is then cancelled before its first step, with the message "The job was
not acquired by Runner of type hosted even after multiple attempts".
`.github/workflows/rerun-publish.yml` starts such a run again, up to three
times, and leaves every other failure alone.

If a run on `main` still fails, mirrors keep serving the previous build, so
rerun it by hand: `gh run rerun <run id> --failed`. Only do that for the latest
commit of `main`. A rerun builds its own, older commit with a new build time,
and mirrors would go back to it.

## build.sh

```sh
publish/build.sh -o /tmp/out                                     # unsigned, to inspect the output
publish/build.sh -o /tmp/out -s ports.sec -v <mpbb>/index_vars   # signed
publish/build.sh -o /tmp/out 24_arm 25_arm                       # only some platforms
```

It needs `portindex` from a MacPorts installation with a default source that
provides `_resources`. On Linux, MacPorts base built from source works (see
`tests/Dockerfile.macports`). It exports the committed tree (`HEAD`), so
uncommitted changes are not included.

The output directory gets `site/`, the files the mirror serves:

| File | Purpose |
| :--- | :--- |
| `ports.tar.gz`, `.sig` | the ports tree, top-level directory `ports/`. It also contains `ports/PortIndex_darwin_*/`, where `https://` sources look for indexes. |
| `PortIndex_darwin_<major>_<arch>/PortIndex`, `.sig`, `.quick` | the per-platform indexes that `rsync://` sources fetch |
| `eyebrowkang-ports.pub` | the public key |
| `manifest` | commit, build time (`built_at`, Unix seconds) and platforms |

With `-s` it also writes `bundle.sig`: a tar.gz of `site/` with an embedded
signify signature, which is what mirrors download.

The default platforms are Apple Silicon on darwin 20 to 25 and 27 (macOS 11 to
15, 26 and 27). A client on any other platform finds no index for itself and
runs `portindex` locally, which is automatic.

These details matter for clients:

- **File times are the export time.** Do not set them to the commit time. A
  client whose index is less than a day old updates it with an incremental
  `portindex`, which only rereads Portfiles newer than the index; merging a
  branch with older commits would then be missed.
- **The tarball is owned by root**, because an `https://` source is extracted
  as root, **and readable by everyone**. Clients keep the file modes, and
  commands such as `port info` run as an ordinary user. `build.sh` sets the
  modes and stops if an entry is not readable.

`portindex` must report `Ports failed: 0` for every platform, or the build
stops.

## How clients use it

- **`rsync://` source.** The client fetches `ports.tar.gz` and its signature,
  verifies it against the keys in `share/macports/keys/ports/` and the `.pub`
  files listed in `pubkeys.conf`, and extracts it. It fetches
  `PortIndex_darwin_<major>_<arch>/PortIndex` (and its signature) when its
  local index is missing or older than a day; otherwise, or if the fetch
  fails, it runs `portindex` locally.
- **`https://` source.** The client downloads `ports.tar.gz` when its
  `Last-Modified` is newer, requires the `.sig`, and uses the index embedded in
  the tarball.

A source URL ending in `.tar.gz` is treated as a tarball and must be signed.
A plain rsync directory source would skip verification entirely, which is why
this project does not offer one.

## Running a mirror

The project's own mirror is deployed with Ansible from a private
infrastructure repository. Anyone can run another one by following the same
protocol:

1. Download
   `https://github.com/eyebrowkang/ports/releases/download/snapshot/bundle.sig`
   periodically.
2. Verify it and extract the tar.gz:
   `signify -V -e -p eyebrowkang-ports.pub -x bundle.sig -m bundle.tar.gz`.
   The asset is a single file, so a download never mixes two builds; if
   verification fails (for example during an upload), wait for the next run.
3. Reject a bundle whose `built_at` in `manifest` is not newer than the one
   being served, so an old bundle cannot be replayed.
4. Extract into a new directory and verify the inner signatures. Set the
   modification time of `ports.tar.gz` to now: `https://` clients skip a
   tarball whose `Last-Modified` is older than their last sync, even if that
   sync fetched the previous build. Then switch the served directory
   atomically (for example a `current` symlink replaced with `mv -T`). Keep a
   few old builds so that clients in the middle of a sync can finish.
5. Point the rsync module and the web root at the switched path. rsyncd
   resolves a module's path once per connection and a web server once per
   request, so clients always see one complete build.

Suggested server settings: a read-only rsync module with `use chroot = yes`,
running as `nobody`, and `refuse options = checksum` (the `--checksum` option
makes the server read every file). On HTTPS, send `Cache-Control: no-cache`
for `ports.tar.gz*` and `PortIndex_*`, because clients rely on
`Last-Modified`.

To check a mirror:

```sh
rsync rsync://<host>/macports/
curl -fsS https://<host>/manifest
```

## Keys

Generate the key pair on a trusted machine, not on a server. On a Mac with
MacPorts installed:

```sh
/opt/local/libexec/macports/bin/signify -G -n -c "eyebrowkang ports" \
    -p eyebrowkang-ports.pub -s eyebrowkang-ports.sec
gh secret set PORTS_SIGNIFY_SECKEY -R eyebrowkang/ports < eyebrowkang-ports.sec
```

(`signify-openbsd` on Debian takes the same arguments.) Commit the `.pub` to
`publish/keys/` and configure the same public key on every mirror. The `.sec`
has no passphrase: keep an offline backup and delete the working copy.

Changing the key means every user must edit `pubkeys.conf`. Clients try each
listed key in turn, so publish the new public key, ask users to add it next to
the old one, switch the secret, and remove the old key only after a
transition period.
