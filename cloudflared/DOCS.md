# Cloudflare Tunnel

Runs Cloudflare's `cloudflared` connector on the Home Assistant machine, so
Home Assistant is reachable through a
[Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/)
without opening a port on your router and without depending on any other
machine in the house.

The app only supports tunnels that are **managed in the Cloudflare dashboard**
(a tunnel token). Hostnames and routes are set there, not here.

## Setup

1. In the [Cloudflare Zero Trust dashboard](https://one.dash.cloudflare.com/)
   open **Networks → Tunnels** and create a tunnel of type **Cloudflared**.
   Use a tunnel of its own for this app (see
   [One tunnel per connector](#one-tunnel-per-connector)).
2. Copy the token. The dashboard shows it inside an install command
   (`cloudflared service install eyJ...`); the token alone or the whole line
   both work.
3. In the tunnel's **Public Hostname** tab add a hostname, for example
   `ha.example.com`, with the service `http://homeassistant:8123`.
4. Tell Home Assistant to trust the app as a proxy. In `configuration.yaml`:

   ```yaml
   http:
     use_x_forwarded_for: true
     trusted_proxies:
       - 172.30.33.0/24
       - fd0c:ac1e:2100::/64
   ```

   Restart Home Assistant. Without this, Home Assistant answers
   `400 Bad Request` through the tunnel. The second entry is the same app
   network over IPv6: requests can arrive from either address family (see
   [Troubleshooting](#troubleshooting)).
5. Paste the token into **Tunnel token** on the app's **Configuration** tab
   and start the app.
6. Put a [Cloudflare Access](https://developers.cloudflare.com/cloudflare-one/policies/access/)
   policy in front of the hostname. Without one, the Home Assistant login page
   is open to the internet.

## Configuration

| Option | Required | Default | Description |
|--------|----------|---------|-------------|
| `tunnel_token` | yes | | Token of a dashboard-managed tunnel |
| `log_level` | yes | `info` | Verbosity of cloudflared's own logs: `debug`, `info`, `warn`, `error`, `fatal` |

## Behavior

- The connector dials out to Cloudflare; nothing listens on the host and no
  port is published.
- cloudflared runs as an unprivileged user. The token is handed to it through
  the environment, so it is not visible in the process list.
- If the internet connection drops, cloudflared keeps retrying and reconnects
  by itself.
- The image has a Docker health check on cloudflared's readiness endpoint,
  which reports healthy while at least one connection to Cloudflare is up.
  With **Watchdog** enabled on the app's Info tab, Supervisor restarts the app
  after it has been unhealthy for about five minutes. During an internet
  outage that means a restart every few minutes until the connection returns,
  which is harmless.
- If cloudflared exits with an error, the app stops instead of restarting in a
  loop, so the failure is visible in Supervisor.

## One tunnel per connector

Every connector that uses the same token serves the same tunnel, and
Cloudflare spreads requests across all of them. If another machine already
runs a connector for a tunnel whose routes point at that machine's own
services, do not reuse its token here: this connector would receive a share of
those requests and could not reach the services. Create a separate tunnel for
Home Assistant.

## Updates

The app version is the bundled cloudflared version. A new cloudflared release
is picked up automatically once it is 7 days old and the tests pass; Home
Assistant then offers the update. Cloudflare supports each cloudflared version
for one year.

## Troubleshooting

- **`tunnel_token is not set`** in the log: set the option and start the app.
- **`Register tunnel error ... Failed to get tunnel`** or **`Unauthorized`**:
  the token is wrong, incomplete, or the tunnel was deleted. Copy it again
  from the dashboard.
- **The tunnel shows as healthy in the dashboard but the hostname returns
  `400 Bad Request`**: Home Assistant does not trust the proxy. Its log names
  the address it rejected
  (`Received X-Forwarded-For header from an untrusted proxy ...`); make sure
  both networks from step 4 are listed. The IPv6 entry is from a report by
  another cloudflared app's user on Home Assistant 2026.12; if your log shows
  a different address, trust that network instead.
- **`502 Bad Gateway`**: the tunnel works but cannot reach the service. Check
  the service URL in the dashboard (`http://homeassistant:8123`, `http` not
  `https` unless Home Assistant itself serves TLS).
- **More detail**: set `log_level` to `debug` and restart the app.

Not tested in CI: a real Home Assistant OS host and a real tunnel token. CI
runs the image with Docker, checks the token handling with a made-up token,
and connects an account-less quick tunnel to prove the bundled binary works.
