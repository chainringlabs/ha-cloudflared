# Cloudflare Tunnel for Home Assistant

A Home Assistant app (formerly "add-on") that runs Cloudflare's
[cloudflared](https://github.com/cloudflare/cloudflared) connector on the Home
Assistant machine, so Home Assistant is reachable through a
[Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/)
without an open port and without relying on another machine.

It is deliberately small: one option that matters (the tunnel token), for
tunnels managed in the Cloudflare dashboard. It asks Home Assistant for no
permissions: no Supervisor API, no access to the Home Assistant configuration,
no host network.

## Install

[![Add this repository to your Home Assistant instance.](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fchainringlabs%2Fha-cloudflared)

Click the button, or add the repository by hand:

1. In Home Assistant, open **Settings → Apps → App store**.
2. Open the menu (⋮, top right) → **Repositories**.
3. Add `https://github.com/chainringlabs/ha-cloudflared`.

Then:

1. Install **Cloudflare Tunnel** from the store.
2. Follow the setup steps in [cloudflared/DOCS.md](cloudflared/DOCS.md):
   create a tunnel in the Cloudflare dashboard, add Home Assistant's
   `trusted_proxies`, and paste the tunnel token into the app's
   **Configuration** tab.
3. Start the app.

## How it stays current

- The app version equals the bundled cloudflared version: app `2026.12.0`
  ships cloudflared `2026.12.0`.
- The binary is copied from the official `cloudflare/cloudflared` image,
  pinned by tag and digest. Nothing is downloaded at build time.
- [Renovate](.github/renovate.json) opens one PR per cloudflared release that
  bumps the image in the `Dockerfile` and the version in `config.yaml`
  together. The update policy is the shared
  [chainringlabs/renovate-config](https://github.com/chainringlabs/renovate-config)
  preset: a release must be 7 days old, then minor and patch releases merge
  automatically once CI passes; major releases wait for review.
- [CI](.github/workflows/ci.yaml) lints the app, then runs an end-to-end test
  on amd64 and aarch64: the built image must refuse to start without a token,
  run cloudflared unprivileged without exposing the token, and connect a
  throwaway quick tunnel to Cloudflare.
- Merges to `main` publish `ghcr.io/chainringlabs/ha-cloudflared:<version>`. Home
  Assistant then offers the update.

## Develop

Needs Docker, `jq`, `python3` and `shellcheck`.

```sh
docker build -t ha-cloudflared:dev cloudflared
tests/e2e.sh ha-cloudflared:dev
shellcheck tests/e2e.sh cloudflared/rootfs/etc/services.d/cloudflared/*
```

To release a change that does not come with a new cloudflared version, add a
numeric fourth component to `version` in `cloudflared/config.yaml`
(`2026.12.0.1`) and add a `CHANGELOG.md` entry. Do not use a hyphen
(`2026.12.0-1`): Home Assistant reads that as a pre-release older than
`2026.12.0` and never offers the update. The next Renovate bump keeps the
fourth component; remove it then.

## License

[MIT](LICENSE)

Cloudflare and cloudflared are trademarks of Cloudflare, Inc. This project is
not affiliated with or endorsed by Cloudflare.
