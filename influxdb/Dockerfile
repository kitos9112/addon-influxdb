ARG EXPLORER_VERSION="1.12.0"
# hadolint ignore=DL3006
FROM influxdata/influxdb3-ui:${EXPLORER_VERSION} AS explorer

# hadolint ignore=DL3006
FROM influxdb:3.12.3-core AS core

# hadolint ignore=DL3006
FROM influxdb:3.12.3-enterprise AS enterprise

# hadolint ignore=DL3006
FROM ghcr.io/home-assistant/base-debian:trixie-2026.11.1

# Make the Python package manager bundled with InfluxDB discoverable by the
# processing engine. InfluxDB invokes `pip` by name during startup.
ENV PATH="/usr/lib/influxdb3/python/bin:${PATH}"

# Set shell
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Setup base system
ARG BUILD_ARCH=amd64
# hadolint ignore=DL3008,SC3009
RUN \
    apt-get update \
    && apt-get install -y --no-install-recommends \
        libnginx-mod-http-lua \
        libstdc++6 \
        luarocks \
        nginx \
        openssl \
        procps \
    \
    && luarocks install lua-resty-http 0.15-0 \
    \
    && rm -fr \
        /tmp/* \
        /etc/nginx \
        /var/{cache,log}/* \
        /var/lib/apt/lists/* \
    \
    && mkdir -p /var/log/nginx \
    && touch /var/log/nginx/error.log

# Copy the Explorer binary (frontend embedded) and its upstream license
COPY --from=explorer /usr/local/bin/influxdb3-ui /usr/local/bin/influxdb3-ui
COPY --from=explorer /app-root/license.txt /app-root/license.txt

# Copy InfluxDB 3 binaries and runtime deps
COPY --from=core /usr/bin/influxdb3 /usr/bin/influxdb3-core
COPY --from=enterprise /usr/bin/influxdb3 /usr/bin/influxdb3-enterprise
COPY --from=enterprise /usr/lib/influxdb3 /usr/lib/influxdb3
RUN \
    test "$(command -v pip)" = "/usr/lib/influxdb3/python/bin/pip" \
    && test -x /usr/lib/influxdb3/python/bin/pip \
    && pip --version > /dev/null

# Copy root filesystem
COPY rootfs /

# Build arguments provided by the Home Assistant builder
ARG BUILD_VERSION

# Labels
LABEL \
    io.hass.name="InfluxDB 3" \
    io.hass.description="InfluxDB 3 for Home Assistant" \
    io.hass.arch="${BUILD_ARCH}" \
    io.hass.type="app" \
    io.hass.version=${BUILD_VERSION} \
    maintainer="Marcos Soutullo <kitos9112@users.noreply.github.com>" \
    org.opencontainers.image.title="InfluxDB 3" \
    org.opencontainers.image.description="InfluxDB 3 for Home Assistant" \
    org.opencontainers.image.vendor="kitos9112" \
    org.opencontainers.image.authors="Marcos Soutullo <kitos9112@users.noreply.github.com>" \
    org.opencontainers.image.url="https://github.com/kitos9112/addon-influxdb" \
    org.opencontainers.image.source="https://github.com/kitos9112/addon-influxdb" \
    org.opencontainers.image.documentation="https://github.com/kitos9112/addon-influxdb/blob/main/README.md" \
    org.opencontainers.image.version=${BUILD_VERSION}
