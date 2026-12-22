#!/bin/sh
# Build the files of the public ports source, in the layout of rsync.macports.org:
#
#   ports.tar.gz, ports.tar.gz.sig      the tree (top-level dir "ports/"), signify signature
#   PortIndex_darwin_<major>_<arch>/    PortIndex, PortIndex.quick, PortIndex.sig
#   <key>.pub                           the public key users put in pubkeys.conf
#   manifest                            commit, build time
#
# The tarball also carries the indexes under ports/PortIndex_*/, which is
# where an https:// source looks for them. With a key it signs everything and
# packs it into one signify-embedded file, the bundle the mirrors fetch:
#
#   <outdir>/site/      the files above
#   <outdir>/bundle.sig signed tar.gz of site/ (signify -V -e extracts it)
#
# Usage: publish/build.sh -o <outdir> [-s <signify seckey>] [-v <index_vars dir>]
#                         [platform...]
# Platforms are <darwin major>_<arch> (default: Apple Silicon, darwin 20-27).
# With -v, platforms that have an mpbb index_vars file there use it.
set -eu
umask 022

PLATFORMS_DEFAULT="20_arm 21_arm 22_arm 23_arm 24_arm 25_arm 27_arm"

out=
seckey=
vars=
while getopts o:s:v: opt; do
    case $opt in
        o) out=$OPTARG ;;
        s) seckey=$OPTARG ;;
        v) vars=$OPTARG ;;
        *) echo "usage: $0 -o outdir [-s seckey] [-v index_vars] [platform...]" >&2; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
[ -n "$out" ] || { echo "$0: -o is required" >&2; exit 2; }
# shellcheck disable=SC2086 # intentional word splitting
[ $# -gt 0 ] || set -- $PLATFORMS_DEFAULT

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
# PUBKEY overrides the committed key (trial builds); only signing needs one.
pubkey=${PUBKEY:-$(find "$here/keys" -name '*.pub' 2>/dev/null | sort | head -n 1)}
if [ -n "$seckey" ] && { [ -z "$pubkey" ] || [ ! -f "$pubkey" ]; }; then
    echo "$0: no public key (publish/keys/*.pub or PUBKEY)" >&2
    exit 1
fi

if [ -n "${SIGNIFY:-}" ]; then
    signify=$SIGNIFY
elif [ -x /opt/local/libexec/macports/bin/signify ]; then
    signify=/opt/local/libexec/macports/bin/signify
else
    signify="signify-openbsd"
fi
if tar --version 2>/dev/null | grep -q bsdtar; then
    tar_owner="--uid 0 --gid 0 --numeric-owner"
else
    tar_owner="--owner=0 --group=0 --numeric-owner"
fi

[ ! -e "$out" ] || { echo "$0: $out already exists" >&2; exit 1; }
mkdir -p "$out"
out=$(CDPATH='' cd -- "$out" && pwd)
work=$out/work
site=$out/site
mkdir -p "$work" "$site"

# 1. The tree: only categories that hold ports, and _resources if there is one.
#    Files get the export time as mtime on purpose: a client's incremental
#    portindex only re-reads Portfiles newer than its PortIndex.
paths=$(git -C "$repo" ls-files -- '*/*/Portfile' | cut -d/ -f1 | sort -u)
[ -n "$paths" ] || { echo "$0: no Portfiles in $repo" >&2; exit 1; }
if [ -d "$repo/_resources" ]; then
    paths="$paths _resources"
fi
# shellcheck disable=SC2086 # intentional word splitting
git -C "$repo" archive --format=tar --prefix=ports/ HEAD -- $paths | tar -C "$work" -x -m -f -
commit=$(git -C "$repo" rev-parse HEAD)

# 2. One PortIndex per platform.
for plat in "$@"; do
    case $plat in
        *_*) ;;
        *) echo "$0: bad platform $plat (want <major>_<arch>)" >&2; exit 2 ;;
    esac
    spec=macosx_$plat
    if [ -n "$vars" ] && [ -f "$vars/macosx_$plat" ]; then
        spec=file:$vars/macosx_$plat
    fi
    dir=PortIndex_darwin_$plat
    mkdir -p "$site/$dir"
    if ! portindex -p "$spec" -o "$site/$dir" "$work/ports" > "$work/portindex.log" 2>&1 \
        || ! grep -Eq '^Ports failed:[[:space:]]+0[[:space:]]*$' "$work/portindex.log"; then
        cat "$work/portindex.log" >&2
        echo "$0: portindex failed for $plat" >&2
        exit 1
    fi
    printf '%s: %s ports\n' "$dir" "$(awk 'END { print NR / 2 }' "$site/$dir/PortIndex")"
    mkdir -p "$work/ports/$dir"
    cp "$site/$dir/PortIndex" "$site/$dir/PortIndex.quick" "$work/ports/$dir/"
done

# 3. The tarball, owned by root (an https:// source is extracted as root) and
#    readable by everyone: clients keep these modes, and port also runs as an
#    ordinary user.
chmod -R u=rwX,go=rX "$work/ports"
# shellcheck disable=SC2086 # intentional word splitting
tar -C "$work" $tar_owner -cf - ports | gzip -9 -n > "$site/ports.tar.gz"
if tar -tvzf "$site/ports.tar.gz" | grep -Ev '^(d......r.x|-......r..)'; then
    echo "$0: the entries above are not readable by everyone" >&2
    exit 1
fi
if [ -n "$pubkey" ]; then
    cp "$pubkey" "$site/"
fi
built_at=$(date -u +%s)
printf 'commit %s\nbuilt_at %s\nplatforms %s\n' "$commit" "$built_at" "$*" > "$site/manifest"
rm -rf "$work"

if [ -z "$seckey" ]; then
    echo "unsigned build in $site"
    exit 0
fi

# 4. Signatures for clients, then the signed bundle for mirrors.
for f in "$site/ports.tar.gz" "$site"/PortIndex_*/PortIndex; do
    "$signify" -S -s "$seckey" -m "$f" -x "$f.sig"
    "$signify" -V -q -p "$pubkey" -m "$f" -x "$f.sig"
done
chmod -R a+rX "$site"
# shellcheck disable=SC2086 # intentional word splitting
tar -C "$site" $tar_owner -cf - . | gzip -9 -n > "$out/bundle.tar.gz"
"$signify" -S -e -s "$seckey" -m "$out/bundle.tar.gz" -x "$out/bundle.sig"
rm "$out/bundle.tar.gz"
echo "signed build of $commit in $out (bundle.sig, site/)"
