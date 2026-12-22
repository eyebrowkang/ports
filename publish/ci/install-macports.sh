#!/usr/bin/env bash
# Install MacPorts on a clean GitHub macOS 15 arm64 runner, for portindex only.
#
#   publish/ci/install-macports.sh <dir with the official _resources>
#
# The default source is a local tree holding just the official _resources
# (PortGroups and the like); nothing is synced and no port is installed.
set -euo pipefail

resources_tree=$1
tag=v2.12.7
version=${tag#v}
pkg=MacPorts-$version-15-Sequoia.pkg
sha256=87b2e87ed7adc4aca947b42eb7ff991614cc0edfccb486237f2bbc75f28aae63
config_dir=/opt/local/etc/macports

[[ $(uname -s) == Darwin && $(uname -m) == arm64 && $(sw_vers -productVersion) == 15.* ]] ||
    { echo "expected macOS 15 arm64" >&2; exit 1; }
[[ -d $resources_tree/_resources/port1.0/group ]] ||
    { echo "no _resources in $resources_tree" >&2; exit 1; }
[[ ! -e /opt/local/bin/port ]] || { echo "MacPorts is already installed" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
curl -fsSL --connect-timeout 15 --max-time 120 --retry 2 -o "$tmp/$pkg" \
    "https://github.com/macports/macports-base/releases/download/$tag/$pkg"
(cd "$tmp" && printf '%s  %s\n' "$sha256" "$pkg" | shasum -a 256 -c -)

# The installer's postflight would update base and sync the whole tree; point
# it at this version and a local source so it does neither.
printf 'https://github.com/macports/macports-base/releases/tag/%s\n' "$tag" > "$tmp/RELEASE_URL"
sudo mkdir -p "$config_dir"
printf 'prefix /opt/local\nportdbpath /opt/local/var/macports\nsources_conf %s/sources.conf\narchive_sites_conf %s/archive_sites.conf\npubkeys_conf %s/pubkeys.conf\nvariants_conf %s/variants.conf\nrelease_version_urls file://%s/RELEASE_URL\n' \
    "$config_dir" "$config_dir" "$config_dir" "$config_dir" "$tmp" | sudo tee "$config_dir/macports.conf" >/dev/null
printf 'file://%s [nosync,default]\n' "$resources_tree" | sudo tee "$config_dir/sources.conf" >/dev/null
sudo installer -pkg "$tmp/$pkg" -target /
sudo cp "$config_dir/macports.conf.default" "$config_dir/macports.conf"
printf 'file://%s [nosync,default]\n' "$resources_tree" | sudo tee "$config_dir/sources.conf" >/dev/null

# The macports user reads the trees while indexing.
chmod -R a+rX "$resources_tree"
dir=$resources_tree
while [[ $dir != / ]]; do
    sudo chmod a+x "$dir"
    dir=$(dirname "$dir")
done
/opt/local/bin/port version
