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
printf '%s\n' "$index_output" | grep -Eq '^Ports successfully parsed:[[:space:]]+6[[:space:]]*$' || exit 1

check_port() {
    port_name="$1"
    expected_version="$2"
    port_dir=$(find "$repo" -maxdepth 2 -name "$port_name" -type d | head -n 1)

    if [ -z "$port_dir" ] || [ ! -f "$port_dir/Portfile" ]; then
        echo "FAIL: Portfile for $port_name missing in $port_dir" >&2
        return 1
    fi

    actual_name=$(port -q info --name "$port_name" 2>/dev/null || true)
    actual_version=$(port -q info --version "$port_name" 2>/dev/null || true)

    if [ "$actual_name" != "$port_name" ] || [ "$actual_version" != "$expected_version" ]; then
        echo "FAIL: $port_name metadata mismatch (got name=$actual_name, version=$actual_version, expected $expected_version)" >&2
        return 1
    fi

    lint_output=$(cd "$port_dir" && port lint --nitpick 2>&1)
    printf '%s\n' "$lint_output"
    printf '%s\n' "$lint_output" | grep -q '0 errors and 0 warnings found' || return 1
    echo "PASS: $port_name lint and metadata @$expected_version"
}

check_port "docker-sandboxes" "0.57.0"
check_port "docker" "29.10.2"
check_port "docker-buildx-plugin" "0.39.1"
check_port "docker-compose-plugin" "5.8.1"
check_port "forgejo-runner" "13.3.0"
check_port "forgejo-cli" "0.7.0"

echo "PASS: all 6 overlay ports validated successfully"
