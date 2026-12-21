#!/bin/sh
# Run the real MacPorts checksum/extract/build/destroot phases for
# forgejo-cli inside the Linux MacPorts container (tests/run-in-docker.sh).
#
# Usage: sh tests/stage-forgejo-cli.sh DISTFILE
#
# Needs a Linux Rust toolchain at /usr/local/rust and network access for
# crates.io (the port builds with cargo --locked, not a cargo.crates list).
# Builds a Linux binary, so it proves the Portfile's phases and destroot
# layout, NOT macOS behaviour or macOS library linkage.
set -eu

[ "$(uname -s)" = Linux ] || { echo "stage-forgejo-cli.sh is for the Linux test container" >&2; exit 1; }
if [ $# -ne 1 ] || [ ! -f "$1" ]; then
    echo "usage: stage-forgejo-cli.sh DISTFILE" >&2
    exit 1
fi
[ -x /usr/local/rust/bin/cargo ] || { echo "Rust toolchain missing at /usr/local/rust" >&2; exit 1; }

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
distfile=$1
port_name=forgejo-cli

# Official rust/cargo/zlib/openssl3 would build from source (or do not exist
# on Linux); stub ports expose the container's toolchain and Debian libraries.
stub=$(mktemp -d /tmp/stub-ports-XXXXXX)
multiarch=$(gcc -print-multiarch)
rust_version=$(/usr/local/rust/bin/rustc --version | cut -d' ' -f2)

write_stub() { # category name version destroot-body
    mkdir -p "$stub/$1/$2"
    cat > "$stub/$1/$2/Portfile" <<EOF
PortSystem          1.0
name                $2
version             $3
categories          $1
maintainers         nomaintainer
description         Test-bed stub for $2
long_description    Test-bed stub for $2
homepage            https://www.macports.org
platforms           linux
distfiles
use_configure       no
build               {}
destroot {
    xinstall -d \${destroot}\${prefix}/share/doc/$2-stub
    close [open \${destroot}\${prefix}/share/doc/$2-stub/README w]
$4
}
EOF
}
# Tcl variables, expanded by MacPorts, not by the shell.
# shellcheck disable=SC2016
write_stub lang rust "$rust_version" '    xinstall -d ${destroot}${prefix}/bin
    ln -s /usr/local/rust/bin/rustc ${destroot}${prefix}/bin/rustc'
# shellcheck disable=SC2016
write_stub devel cargo "$rust_version" '    xinstall -d ${destroot}${prefix}/bin
    ln -s /usr/local/rust/bin/cargo ${destroot}${prefix}/bin/cargo'
write_stub archivers zlib 1 ''
# openssl.branch 3 points OPENSSL_DIR at ${prefix}/libexec/openssl3.
write_stub devel openssl3 3 "    xinstall -d \${destroot}\${prefix}/libexec/openssl3
    ln -s /usr/include \${destroot}\${prefix}/libexec/openssl3/include
    ln -s /usr/lib/$multiarch \${destroot}\${prefix}/libexec/openssl3/lib"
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

# The rust PortGroup builds for triplet.<arch>; on Linux the default
# "aarch64-unknown-linux" is not a Rust target, "...-linux-gnu" is.
if ! port destroot "$port_name" configure.cc="$ccwrap" triplet.os=linux-gnu; then
    log=$(port -q logfile "$port_name" 2>/dev/null || true)
    [ -n "$log" ] && grep -E ':(info|error):build' "$log" | grep -vE 'Downloaded |Compiling |Running `' | tail -n 30 >&2
    exit 1
fi

destroot="$(port -q work "$port_name")/destroot"
python3 "$repo/tests/check-forgejo-cli-layout.py" "$destroot/opt/local" \
    "$(port -q info --version "$port_name")"
port clean "$port_name" >/dev/null
