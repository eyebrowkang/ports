#!/bin/sh
# Run the packaging checks on a Linux host, inside a container with a real
# MacPorts base built from source.
#
# Usage:
#   tests/run-in-docker.sh                 # lint + portindex only
#   BUILDX_BINARY=/path/to/buildx-vX.Y.Z.darwin-arm64 tests/run-in-docker.sh
#   SBX_TARBALL=/path/to/DockerSandboxes-darwin.tar.gz tests/run-in-docker.sh
#   FORGEJO_RUNNER_DISTFILE=/path/to/vX.Y.Z.tar.gz tests/run-in-docker.sh
#
# The sbx tarball is ~142 MiB and is NOT stored in this repo. Point
# SBX_TARBALL at a downloaded copy to also exercise the destroot layout test.
#
# FORGEJO_RUNNER_DISTFILE runs the real MacPorts build of forgejo-runner. It
# copies a Linux Go toolchain out of FORGEJO_RUNNER_GO_IMAGE (default: the
# golang image named below) and needs network access for Go modules.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
# Tagged with the Dockerfile's checksum, so that a changed Dockerfile is built.
image="${MACPORTS_IMAGE:-macports-lint:$(cksum < "$repo/tests/Dockerfile.macports" | cut -d' ' -f1)}"

if ! docker image inspect "$image" >/dev/null 2>&1; then
    echo "Building $image (first run takes a few minutes)..."
    docker build -f "$repo/tests/Dockerfile.macports" -t "$image" "$repo"
fi

mounts="-v $repo:/repo:ro"
goroot_dir=
trap 'rm -rf ${goroot_dir:+"$goroot_dir"}' EXIT INT TERM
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
    go_image="${FORGEJO_RUNNER_GO_IMAGE:-golang:1.27}"
    goroot_dir=$(mktemp -d /tmp/forgejo-runner-go-XXXXXX)
    docker pull -q "$go_image" >/dev/null
    go_cid=$(docker create "$go_image")
    docker cp "$go_cid:/usr/local/go" "$goroot_dir/" >/dev/null
    docker rm "$go_cid" >/dev/null
    mounts="$mounts -v $FORGEJO_RUNNER_DISTFILE:/artifacts/forgejo-runner.tar.gz:ro -v $goroot_dir/go:/usr/local/go:ro"
fi

# The repo is copied out of the read-only mount because portindex writes
# PortIndex next to the Portfiles, and MacPorts drops privileges when reading
# them (the same de-escalation that breaks $HOME/ports on macOS).
# Not exec: the trap above removes the copied toolchain afterwards.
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
