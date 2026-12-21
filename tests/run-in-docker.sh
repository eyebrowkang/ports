#!/bin/sh
# Run the packaging checks on a Linux host, inside a container with a real
# MacPorts base built from source.
#
# Usage:
#   tests/run-in-docker.sh                 # lint + portindex only
#   BUILDX_BINARY=/path/to/buildx-v0.39.0.darwin-arm64 tests/run-in-docker.sh
#   SBX_TARBALL=/path/to/DockerSandboxes-darwin.tar.gz tests/run-in-docker.sh
#   FORGEJO_RUNNER_DISTFILE=/path/to/v13.2.0.tar.gz tests/run-in-docker.sh
#   FORGEJO_CLI_DISTFILE=/path/to/v0.7.0.tar.gz tests/run-in-docker.sh
#
# The sbx tarball is ~142 MiB and is NOT stored in this repo. Point
# SBX_TARBALL at a downloaded copy to also exercise the destroot layout test.
#
# FORGEJO_RUNNER_DISTFILE runs the real MacPorts build of forgejo-runner. It
# copies a Linux Go toolchain out of FORGEJO_RUNNER_GO_IMAGE (default
# golang:1.26) and needs network access for Go modules.
#
# FORGEJO_CLI_DISTFILE does the same for forgejo-cli with a Linux Rust
# toolchain from FORGEJO_CLI_RUST_IMAGE (default rust:1.99-slim-bookworm),
# fetching crates from crates.io.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
image="${MACPORTS_IMAGE:-macports-lint:2.12.6}"

if ! docker image inspect "$image" >/dev/null 2>&1; then
    echo "Building $image (first run takes a few minutes)..."
    docker build -f "$repo/tests/Dockerfile.macports" -t "$image" "$repo"
fi

mounts="-v $repo:/repo:ro"
goroot_dir=
rust_dir=
trap 'rm -rf ${goroot_dir:+"$goroot_dir"} ${rust_dir:+"$rust_dir"}' EXIT INT TERM
if [ -n "${BUILDX_BINARY:-}" ]; then
    [ -f "$BUILDX_BINARY" ] || { echo "BUILDX_BINARY not found: $BUILDX_BINARY" >&2; exit 1; }
    mounts="$mounts -v $BUILDX_BINARY:/artifacts/buildx.darwin-arm64:ro"
fi
if [ -n "${SBX_TARBALL:-}" ]; then
    [ -f "$SBX_TARBALL" ] || { echo "SBX_TARBALL not found: $SBX_TARBALL" >&2; exit 1; }
    mounts="$mounts -v $SBX_TARBALL:/artifacts/DockerSandboxes-darwin.tar.gz:ro"
fi
if [ -n "${FORGEJO_RUNNER_DISTFILE:-}" ]; then
    [ -f "$FORGEJO_RUNNER_DISTFILE" ] || { echo "FORGEJO_RUNNER_DISTFILE not found: $FORGEJO_RUNNER_DISTFILE" >&2; exit 1; }
    go_image="${FORGEJO_RUNNER_GO_IMAGE:-golang:1.26}"
    goroot_dir=$(mktemp -d /tmp/forgejo-runner-go-XXXXXX)
    docker pull -q "$go_image" >/dev/null
    go_cid=$(docker create "$go_image")
    docker cp "$go_cid:/usr/local/go" "$goroot_dir/" >/dev/null
    docker rm "$go_cid" >/dev/null
    mounts="$mounts -v $FORGEJO_RUNNER_DISTFILE:/artifacts/forgejo-runner.tar.gz:ro -v $goroot_dir/go:/usr/local/go:ro"
fi
if [ -n "${FORGEJO_CLI_DISTFILE:-}" ]; then
    [ -f "$FORGEJO_CLI_DISTFILE" ] || { echo "FORGEJO_CLI_DISTFILE not found: $FORGEJO_CLI_DISTFILE" >&2; exit 1; }
    rust_image="${FORGEJO_CLI_RUST_IMAGE:-rust:1.99-slim-bookworm}"
    rust_dir=$(mktemp -d /tmp/forgejo-cli-rust-XXXXXX)
    docker pull -q "$rust_image" >/dev/null
    rust_cid=$(docker create "$rust_image")
    # rustup's proxies need RUSTUP_HOME; copy the plain toolchain instead.
    toolchain=$(docker run --rm "$rust_image" sh -c 'dirname "$(dirname "$(rustup which rustc)")"')
    docker cp "$rust_cid:$toolchain" "$rust_dir/rust" >/dev/null
    docker rm "$rust_cid" >/dev/null
    mounts="$mounts -v $FORGEJO_CLI_DISTFILE:/artifacts/forgejo-cli.tar.gz:ro -v $rust_dir/rust:/usr/local/rust:ro"
fi

# The repo is copied out of the read-only mount because portindex writes
# PortIndex next to the Portfiles, and MacPorts drops privileges when reading
# them (the same de-escalation that breaks $HOME/ports on macOS).
# Not exec: the trap above removes the copied toolchains afterwards.
# shellcheck disable=SC2086
docker run --rm $mounts "$image" sh -c '
set -eu
cp -r /repo /work
chmod -R a+rX /work
printf "file:///work\n" > /tmp/s.conf
cat /opt/local/etc/macports/sources.conf >> /tmp/s.conf
cp /tmp/s.conf /opt/local/etc/macports/sources.conf
cd /work
sh tests/run-all.sh
'
