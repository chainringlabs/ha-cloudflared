# ha-cloudflared

## Overview

A Home Assistant app (formerly "add-on") repository containing one app,
`cloudflared/`, which runs Cloudflare's `cloudflared` connector for a
dashboard-managed Cloudflare Tunnel. It exists so that remote access to Home
Assistant does not depend on any other machine. Modelled on
[chainringlabs/ha-alloy](https://github.com/chainringlabs/ha-alloy); keep the
two alike where they overlap.

## Tech Stack

- Language: Bash (service scripts, tests)
- Framework: Home Assistant app on `ghcr.io/home-assistant/base-debian` (s6-overlay)
- Bundled software: cloudflared, copied from the `cloudflare/cloudflared` image
- CI: GitHub Actions (shared `chainringlabs/ci` workflows where they fit), Home
  Assistant builder actions, Renovate (shared `chainringlabs/renovate-config`)

## Commands

- `docker build -t ha-cloudflared:dev cloudflared` — Build the app image
- `tests/e2e.sh ha-cloudflared:dev` — End-to-end test (needs internet)
- `shellcheck tests/e2e.sh cloudflared/rootfs/etc/services.d/cloudflared/*` — Lint shell
- `actionlint` — Lint workflows
- `docker run --rm -i hadolint/hadolint < cloudflared/Dockerfile` — Lint Dockerfile

## Architecture

- `repository.yaml` — Makes the repo installable as a Home Assistant app store.
- `cloudflared/config.yaml` — App manifest: two options (`tunnel_token`,
  `log_level`), image name. It requests no permissions; keep it that way.
- `cloudflared/Dockerfile` — Copies the cloudflared binary from the official
  image onto the HA Debian base (the same base as ha-alloy). The official image
  cannot be the app by itself: it has no shell to read the app's options.
- `cloudflared/rootfs/etc/services.d/cloudflared/run` — Reads
  `/data/options.json`, exports `TUNNEL_TOKEN` and starts cloudflared as
  `nobody`. It does not call the Supervisor API, so the image runs outside
  Home Assistant for tests.
- `cloudflared/rootfs/etc/services.d/cloudflared/finish` — Stops the container
  when cloudflared exits with an error, so Supervisor shows the failure.
- `tests/e2e.sh` — Plain `docker run`, no Compose and no secret. A made-up
  token checks the token handling; an account-less quick tunnel proves the
  binary connects to Cloudflare.
- `.github/workflows/ci.yaml` — Workflow lint (shared `workflow-lint.yml`), app
  lint, e2e on amd64 and aarch64, then publish to GHCR on pushes to `main`.
  Publishing stays local: the shared `docker-publish.yml` is amd64-only and
  does not tag by app version, which Home Assistant needs.
- `.github/workflows/ghcr-retention.yml` — Calls the shared
  `ghcr-retention.yml` weekly for the three GHCR packages: keeps `latest` and
  the 5 most recent version tags.
- `.github/renovate.json` — Extends the shared preset (7-day cooldown,
  automerge of aged non-major updates). Local rules only tie the app version
  to the cloudflared version; do not override the cooldown here.

### Rules that are easy to break

- `version` in `cloudflared/config.yaml` must equal the cloudflared version in
  the `Dockerfile` `FROM` line (an optional fourth component such as
  `2026.12.0.1` is allowed; never a hyphen suffix, which Home Assistant sorts
  as older). `tests/e2e.sh` enforces this, and Renovate bumps both in one PR.
  Do not change one alone.
- The published image tag is that version, and Home Assistant only offers an
  update when the version changes. A change users must receive needs a version
  change.
- The tunnel token must never be passed on the command line or echoed.
  `tests/e2e.sh` fails if it shows up in the process list or the logs.
- The metrics address (`127.0.0.1:20241`) appears in the run script, the
  `HEALTHCHECK` and the test. Change all three together.
- The layout under `cloudflared/` is dictated by Home Assistant; there is no
  `src/`.
- Files under `rootfs/etc/services.d/cloudflared/` must keep their executable
  bit.
- The e2e test's last step depends on trycloudflare.com, a free service with no
  uptime promise. It retries three times; a failure there with everything else
  passing is probably the service, so re-run before investigating.
- Not tested in CI: real HAOS, a real tunnel token, and AppArmor (the app uses
  Supervisor's default profile).
- Some local shell hooks block commands that contain the word `cloudflared`.
  Put such commands in a script file and run the file.

## Environment Variables

None. The app is configured through Home Assistant options, and
`tests/e2e.sh` takes the image name as its argument.
