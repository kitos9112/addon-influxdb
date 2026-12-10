#!/usr/bin/env bash
set -euo pipefail

readonly IMAGE="${1:?pass the image to test}"
# shellcheck source=tests/explorer-fixture.bash
source "$(dirname "${BASH_SOURCE[0]}")/explorer-fixture.bash"

start_explorer_fixture "${IMAGE}"

mapfile -t wasm_modules < <(fixture_exec sh -c \
    "grep -a -o -E '[0-9a-f]{16}\.module\.wasm' '${EXPLORER_BINARY}' | sort -u")
if (( ${#wasm_modules[@]} == 0 )); then
    fixture_fail "No WebAssembly module found in the Explorer binary"
fi

for module in "${wasm_modules[@]}"; do
    content_type="$(fixture_curl --output /dev/null --write-out '%{content_type}' \
        "${PROXY_URL}/${module}")"
    if [[ "${content_type}" != application/wasm ]]; then
        fixture_fail "Expected application/wasm for ${module}, got '${content_type}'"
    fi
done

echo "Explorer WebAssembly is served as application/wasm through the ingress proxy"
