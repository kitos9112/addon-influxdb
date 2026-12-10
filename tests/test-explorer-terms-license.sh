#!/usr/bin/env bash
set -euo pipefail

readonly IMAGE="${1:?pass the image to test}"
# shellcheck source=tests/explorer-fixture.bash
source "$(dirname "${BASH_SOURCE[0]}")/explorer-fixture.bash"

start_explorer_fixture "${IMAGE}"

if ! binary_contains 'fetch("/license.txt")'; then
    fixture_fail "Explorer no longer loads its Terms from /license.txt; update explorer_subfilter.conf"
fi

fetch_served_bundles
if ! served_bundles_contain 'fetch("license.txt")'; then
    fixture_fail "Explorer Terms request is not relative to the ingress base"
fi
if served_bundles_contain 'fetch("/license.txt")'; then
    fixture_fail "Explorer still requests the Terms from the web root"
fi

if ! fixture_exec sh -c \
    "curl --max-time 10 --silent --show-error --fail ${PROXY_URL}/license.txt | cmp - /app-root/license.txt"; then
    fixture_fail "Explorer did not serve the original Terms document"
fi

echo "Explorer Terms document loads through the ingress base"
