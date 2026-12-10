#!/usr/bin/env bash
set -euo pipefail

readonly IMAGE="${1:?pass the image to test}"
# shellcheck source=tests/explorer-fixture.bash
source "$(dirname "${BASH_SOURCE[0]}")/explorer-fixture.bash"

readonly UPSTREAM_ROUTER='basename:t?.basename,getContext:t?.getContext'
readonly INGRESS_ROUTER='basename:t?.basename??(new URL(document.baseURI).pathname.slice(0,-1)||"/"),getContext:t?.getContext'

start_explorer_fixture "${IMAGE}"

if ! binary_contains "${UPSTREAM_ROUTER}"; then
    fixture_fail "Explorer no longer ships react-router's '${UPSTREAM_ROUTER}'; update explorer_subfilter.conf"
fi

index_response="$(fixture_curl "${PROXY_URL}/")"
if [[ "${index_response}" != *"<base href=\"${INGRESS_ENTRY}/\">"* ]]; then
    fixture_fail "Explorer document does not set the ingress base"
fi
if [[ "${index_response}" == *'<base href="/">'* ]]; then
    fixture_fail "Explorer document still carries the root base"
fi

fetch_served_bundles
if ! served_bundles_contain "${INGRESS_ROUTER}"; then
    fixture_fail "Explorer router was not given the ingress basename in served JavaScript"
fi
if ! served_bundles_contain "baseUrl:\"${INGRESS_ENTRY}/api\""; then
    fixture_fail "Explorer API client is not rooted at the ingress entry"
fi
if served_bundles_contain 'baseUrl:"/api"'; then
    fixture_fail "Explorer API client still calls the root /api"
fi

if [[ "$(fixture_curl --output /dev/null --write-out '%{content_type}' "${PROXY_URL}/dashboards")" != text/html* ]]; then
    fixture_fail "Explorer client route did not fall back to the document"
fi

echo "Explorer router and API client use the ingress basename"
