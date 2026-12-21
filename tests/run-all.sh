#!/bin/sh
# Packaging checks. Run inside the MacPorts container (tests/run-in-docker.sh)
# or on a Mac with a real MacPorts installation.
#
# Proves: Portfile syntax, metadata, PortIndex, destroot layout and upstream
# byte integrity. Proves NOTHING about macOS runtime behaviour.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo"

SBX_VERSION="${SBX_VERSION:-0.57.0}"

echo "=== 1. Checking port lint and metadata ==="
sh tests/check-port.sh

echo "=== 2. Testing portindex ==="
portindex

echo "=== 3. Testing staging and layout integrity ==="
if [ -f /artifacts/buildx.darwin-arm64 ]; then
    stage_buildx=$(mktemp -d /tmp/buildx-stage-XXXXXX)
    TCLSH="${TCLSH:-/opt/local/libexec/macports/bin/tclsh8.6}"
    "$TCLSH" tests/stage-buildx.tcl "$repo/devel/docker-buildx-plugin" /artifacts/buildx.darwin-arm64 "$stage_buildx"
    python3 tests/check-buildx-layout.py /artifacts/buildx.darwin-arm64 "$stage_buildx/destroot/opt/local"
    rm -rf "$stage_buildx"
fi
artifacts_dir="/artifacts"
if [ ! -f "$artifacts_dir/DockerSandboxes-darwin.tar.gz" ]; then
    artifacts_dir="$HOME/.cache/docker-sandboxes/v$SBX_VERSION"
fi

if [ -f "$artifacts_dir/DockerSandboxes-darwin.tar.gz" ]; then
    stage_src=$(mktemp -d /tmp/sbx-src-XXXXXX)
    stage_dest=$(mktemp -d /tmp/sbx-dst-XXXXXX)
    trap 'rm -rf "$stage_src" "$stage_dest"' EXIT INT TERM
    tar -xzf "$artifacts_dir/DockerSandboxes-darwin.tar.gz" -C "$stage_src" 2>/dev/null
    TCLSH="${TCLSH:-/opt/local/libexec/macports/bin/tclsh8.6}"
    "$TCLSH" tests/stage-port.tcl "$repo/devel/docker-sandboxes" "$stage_src" "$stage_dest/destroot"
    python3 tests/check-layout.py "$artifacts_dir/DockerSandboxes-darwin.tar.gz" "$stage_dest/destroot/opt/local"
else
    echo "Notice: DockerSandboxes-darwin.tar.gz not found under $artifacts_dir; skipping layout stage test"
fi

if [ -f /artifacts/forgejo-runner.tar.gz ]; then
    sh tests/stage-forgejo-runner.sh /artifacts/forgejo-runner.tar.gz
else
    echo "Notice: /artifacts/forgejo-runner.tar.gz not found; skipping forgejo-runner build stage test"
fi

if [ -f /artifacts/forgejo-cli.tar.gz ]; then
    sh tests/stage-forgejo-cli.sh /artifacts/forgejo-cli.tar.gz
else
    echo "Notice: /artifacts/forgejo-cli.tar.gz not found; skipping forgejo-cli build stage test"
fi

echo "=== All checks passed successfully ==="
