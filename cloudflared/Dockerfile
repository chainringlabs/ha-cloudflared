# The cloudflared binary is copied from the official image. Renovate tracks this
# tag and digest, and bumps `version` in config.yaml in the same PR.
FROM cloudflare/cloudflared:2026.12.0@sha256:cfe98613e211b393c5dd7dfd7adc4d302a16d87d7601b5f193edf343cc1e0254 AS cloudflared

# The official image has no shell, so nothing in it could read the app's
# options. This base ships s6-overlay, jq and curl, so nothing needs installing.
FROM ghcr.io/home-assistant/base-debian:trixie@sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e

COPY --from=cloudflared /usr/local/bin/cloudflared /usr/bin/cloudflared
COPY rootfs /

# s6-overlay starts as root; the run script drops to `nobody` before starting
# cloudflared.
#
# /ready answers 200 while the connector holds at least one connection to
# Cloudflare. Five failures a minute apart, so a short network drop does not
# count: cloudflared reconnects by itself.
HEALTHCHECK --interval=60s --timeout=5s --start-period=60s --retries=5 \
    CMD ["curl", "-fsS", "http://127.0.0.1:20241/ready"]

LABEL \
    org.opencontainers.image.title="Home Assistant App: Cloudflare Tunnel" \
    org.opencontainers.image.description="Reach Home Assistant through a Cloudflare Tunnel with the official cloudflared connector" \
    org.opencontainers.image.source="https://github.com/chainringlabs/ha-cloudflared" \
    org.opencontainers.image.licenses="MIT"
