# Changelog

The app version is the bundled cloudflared version. For what changed in
cloudflared itself, see the
[cloudflared release notes](https://github.com/cloudflare/cloudflared/releases).

Changes to the app itself are listed here.

## 2026.12.0

- Initial release with cloudflared 2026.12.0.
- Runs a dashboard-managed tunnel from a tunnel token.
- cloudflared runs as an unprivileged user, with a health check on its
  readiness endpoint.
