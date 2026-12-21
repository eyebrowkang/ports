#!/bin/sh
# Run the real MacPorts checksum/extract/build/destroot phases for
# forgejo-runner inside the Linux MacPorts container (tests/run-in-docker.sh).
#
# Usage: sh tests/stage-forgejo-runner.sh DISTFILE
#
# Needs a Linux Go toolchain at /usr/local/go and network access for Go
# modules (the port builds with go.offline_build no). Builds a Linux binary,
# so it proves the Portfile's phases and destroot layout, NOT macOS behaviour.
set -eu

[ "$(uname -s)" = Linux ] || { echo "stage-forgejo-runner.sh is for the Linux test container" >&2; exit 1; }
if [ $# -ne 1 ] || [ ! -f "$1" ]; then
    echo "usage: stage-forgejo-runner.sh DISTFILE" >&2
    exit 1
fi
[ -x /usr/local/go/bin/go ] || { echo "Go toolchain missing at /usr/local/go" >&2; exit 1; }

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
distfile=$1
port_name=forgejo-runner

# Official go depends on go-1.XX subports that do not exist on Linux; a stub
# go port that links the container's toolchain satisfies depends_build.
stub=$(mktemp -d /tmp/stub-ports-XXXXXX)
mkdir -p "$stub/lang/go"
go_version=$(/usr/local/go/bin/go env GOVERSION | sed 's/^go//')
cat > "$stub/lang/go/Portfile" <<EOF
PortSystem          1.0
name                go
version             $go_version
categories          lang
maintainers         nomaintainer
description         Test-bed stub linking /usr/local/go
long_description    Test-bed stub linking /usr/local/go
homepage            https://go.dev
platforms           linux
distfiles
use_configure       no
build               {}
destroot {
    xinstall -d \${destroot}\${prefix}/bin
    ln -s /usr/local/go/bin/go \${destroot}\${prefix}/bin/go
}
EOF
chmod -R a+rX "$stub"
(cd "$stub" && portindex >/dev/null)
sources=/opt/local/etc/macports/sources.conf
grep -q "file://$stub" "$sources" || sed -i "/^file:\/\/\/opt\/mp-resources/i file://$stub" "$sources"

# Debian gcc rejects the -m64 archflag MacPorts passes on aarch64 hosts.
ccwrap=/usr/local/bin/cc-nom64
cat > "$ccwrap" <<'EOF'
#!/bin/sh
for a; do shift; [ "$a" = -m64 ] || set -- "$@" "$a"; done
exec cc "$@"
EOF
chmod 755 "$ccwrap"

# MacPorts' own libcurl cannot fetch distfiles in this container; seed the
# real download and let the checksum phase verify it.
target=$(port -q distfiles "$port_name" | sed -n '1s/^\[[^]]*\] //p')
[ -n "$target" ] || { echo "could not resolve distfile path for $port_name" >&2; exit 1; }
mkdir -p "$(dirname "$target")"
cp "$distfile" "$target"

if ! port destroot "$port_name" configure.cc="$ccwrap"; then
    log=$(port -q logfile "$port_name" 2>/dev/null || true)
    [ -n "$log" ] && grep -E ':(info|error):build' "$log" | grep -v 'go: downloading' | tail -n 30 >&2
    exit 1
fi

destroot="$(port -q work "$port_name")/destroot"
python3 "$repo/tests/check-forgejo-runner-layout.py" "$destroot/opt/local" \
    "$(port -q info --version "$port_name")"
port clean "$port_name" >/dev/null
