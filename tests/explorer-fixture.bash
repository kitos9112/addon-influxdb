#!/usr/bin/env bash
# Sourced by the Explorer image tests: runs the Explorer binary behind the
# add-on's rendered ingress NGINX server inside the image under test.

readonly CONTAINER_CLI="${CONTAINER_CLI:-podman}"
FIXTURE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly FIXTURE_ROOT
readonly INGRESS_ENTRY="/api/hassio_ingress/test-token"
readonly PROXY_URL="http://127.0.0.1:18081"
readonly EXPLORER_BINARY="/usr/local/bin/influxdb3-ui"

test_root="$(mktemp -d)"
# NGINX workers run as an unprivileged user inside the container.
chmod 755 "${test_root}"
container_id=""

# shellcheck disable=SC2317,SC2329 # Called by the EXIT trap.
cleanup() {
    if [[ -n "${container_id}" ]]; then
        "${CONTAINER_CLI}" rm -f "${container_id}" > /dev/null 2>&1 || true
    fi
    rm -rf "${test_root}"
}
trap cleanup EXIT

fixture_exec() {
    "${CONTAINER_CLI}" exec "${container_id}" "$@"
}

fixture_curl() {
    fixture_exec curl --max-time 10 --silent --show-error --fail "$@"
}

fixture_fail() {
    echo "$*" >&2
    if [[ -n "${container_id}" ]]; then
        "${CONTAINER_CLI}" logs "${container_id}" 2>&1 | tail -n 40 >&2
    fi
    exit 1
}

start_explorer_fixture() {
    local image="$1"

    cp "${FIXTURE_ROOT}/tests/fixtures/nginx-explorer.conf" "${test_root}/nginx.conf"
    cp "${FIXTURE_ROOT}/influxdb/rootfs/etc/nginx/servers/ingress.conf" "${test_root}/ingress.conf"
    cp "${FIXTURE_ROOT}/influxdb/rootfs/etc/nginx/includes/explorer_subfilter.conf" \
        "${test_root}/explorer_subfilter.conf"
    sed -i.bak -e 's/%%interface%%/127.0.0.1/' -e 's/%%port%%/18081/' "${test_root}/ingress.conf"
    "${FIXTURE_ROOT}/influxdb/rootfs/usr/local/bin/render-nginx-ingress" \
        "${INGRESS_ENTRY}" "${test_root}/ingress.conf" "${test_root}/explorer_subfilter.conf"
    chmod 644 "${test_root}"/*

    container_id="$("${CONTAINER_CLI}" run -d \
        --entrypoint bash \
        --env DATABASE_URL=/tmp/explorer \
        --env PORT=8888 \
        --env UI_MODE=admin \
        --env SESSION_SECRET_KEY=0123456789abcdef0123456789abcdef \
        --volume "${test_root}:/test:ro" \
        --volume "${test_root}/explorer_subfilter.conf:/etc/nginx/includes/explorer_subfilter.conf:ro" \
        "${image}" \
        -c "mkdir -p /tmp/explorer && ${EXPLORER_BINARY} & exec nginx -c /test/nginx.conf -g 'daemon off;'")"

    for _ in {1..180}; do
        if fixture_exec curl --max-time 2 --silent --fail --output /dev/null \
            "${PROXY_URL}/api/health" 2> /dev/null; then
            return 0
        fi
        if [[ "$("${CONTAINER_CLI}" inspect -f '{{.State.Running}}' "${container_id}")" != true ]]; then
            fixture_fail "Explorer fixture container exited before becoming ready"
        fi
        sleep 1
    done
    fixture_fail "Explorer did not answer through the ingress proxy within 180 seconds"
}

# Writes every JavaScript chunk embedded in the binary, as served through the
# ingress proxy, to /tmp/served.js inside the container.
fetch_served_bundles() {
    fixture_exec bash -c "
        set -euo pipefail
        : > /tmp/served.js
        grep -a -o -E '[A-Za-z0-9_-]+\.[0-9a-f]{16}\.js' '${EXPLORER_BINARY}' | sort -u |
            while read -r chunk; do
                curl --max-time 10 --silent --fail '${PROXY_URL}/'\"\${chunk}\" >> /tmp/served.js
                echo >> /tmp/served.js
            done
        test -s /tmp/served.js"
}

served_bundles_contain() {
    fixture_exec grep -q -F -- "$1" /tmp/served.js
}

binary_contains() {
    fixture_exec grep -q -a -F -- "$1" "${EXPLORER_BINARY}"
}
