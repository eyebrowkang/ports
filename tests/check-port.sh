#!/bin/sh
# Run with a real MacPorts installation; verifies syntax and metadata of all overlay ports.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)

# Ensure overlay is registered in sources.conf for local dependency resolution
if [ -w /opt/local/etc/macports/sources.conf ]; then
    if ! grep -q "file://$repo" /opt/local/etc/macports/sources.conf 2>/dev/null; then
        tmp_conf=$(mktemp /tmp/sources.conf.XXXXXX)
        printf 'file://%s\n' "$repo" > "$tmp_conf"
        cat /opt/local/etc/macports/sources.conf >> "$tmp_conf"
        cat "$tmp_conf" > /opt/local/etc/macports/sources.conf
        rm -f "$tmp_conf"
    fi
fi

cd "$repo"
rm -f PortIndex PortIndex.quick
index_output=$(portindex)
printf '%s\n' "$index_output"
printf '%s\n' "$index_output" | grep -Eq '^Ports failed:[[:space:]]+0[[:space:]]*$' || exit 1

count=0
for portfile in "$repo"/*/*/Portfile; do
    port_dir=$(dirname "$portfile")
    port_name=$(basename "$port_dir")
    # The version as written; MacPorts must read the same one.
    expected_version=$(sed -nE 's/^(version|go\.setup[[:space:]]+[^[:space:]]+)[[:space:]]+([^[:space:]]+).*/\2/p' "$portfile")

    actual_name=$(port -q info --name "$port_name" 2>/dev/null || true)
    actual_version=$(port -q info --version "$port_name" 2>/dev/null || true)

    if [ -z "$expected_version" ] || [ "$actual_name" != "$port_name" ] || [ "$actual_version" != "$expected_version" ]; then
        echo "FAIL: $port_name metadata mismatch (got name=$actual_name, version=$actual_version, expected $expected_version)" >&2
        exit 1
    fi

    lint_output=$(cd "$port_dir" && port lint --nitpick 2>&1)
    printf '%s\n' "$lint_output"
    printf '%s\n' "$lint_output" | grep -q '0 errors and 0 warnings found' || exit 1
    echo "PASS: $port_name lint and metadata @$expected_version"
    count=$((count + 1))
done

printf '%s\n' "$index_output" | grep -Eq "^Ports successfully parsed:[[:space:]]+${count}[[:space:]]*\$" || exit 1
echo "PASS: all $count overlay ports validated successfully"
