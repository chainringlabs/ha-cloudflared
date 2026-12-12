#!/usr/bin/env bash
# End-to-end test of the app image. It checks that:
#   1. the app version equals the bundled cloudflared version
#   2. the app stops with an error when no tunnel token is set
#   3. with a token, cloudflared runs unprivileged, serves the health endpoint,
#      and the token is in neither the process list nor the logs
#   4. the bundled binary can connect to Cloudflare (a throwaway quick tunnel)
#
# No Cloudflare account or secret is involved: step 3 uses a made-up token,
# which Cloudflare rejects, and step 4 uses an account-less quick tunnel.
#
# Usage: tests/e2e.sh <image>     (or set APP_IMAGE)
# Needs: docker, jq, python3.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

readonly APP_IMAGE="${1:-${APP_IMAGE:-}}"
if [[ -z "${APP_IMAGE}" ]]; then
    echo "usage: $0 <image>  (or set APP_IMAGE)" >&2
    exit 2
fi

readonly TIMEOUT_SECONDS=60
readonly QUICK_TUNNEL_ATTEMPTS=3
readonly CONTAINER=ha-cloudflared-e2e
readonly READY_URL=http://127.0.0.1:20241/ready
workdir=$(mktemp -d)
failed=0

fail() {
    echo "FAIL: $*" >&2
    failed=1
}

cleanup() {
    if [[ "${failed}" -ne 0 ]]; then
        echo "--- app logs ---" >&2
        docker logs --tail 80 "${CONTAINER}" >&2 2>/dev/null || true
    fi
    docker rm --force "${CONTAINER}" >/dev/null 2>&1 || true
    rm -rf "${workdir}"
}
trap cleanup EXIT

# Prints the HTTP status of the health endpoint, or nothing if it is not up.
ready_status() {
    docker exec "${CONTAINER}" curl -s -o /dev/null -w '%{http_code}' "${READY_URL}" 2>/dev/null || true
}

# --- 1. The app version must equal the bundled cloudflared version ----------

config_version=$(sed -n 's/^version: "\(.*\)"$/\1/p' ../cloudflared/config.yaml)
image_version=$(docker run --rm --entrypoint /usr/bin/cloudflared "${APP_IMAGE}" --version \
    | sed -n 's/^cloudflared version \([^ ]*\).*/\1/p')
# An app-only release adds a fourth component, e.g. 2026.12.0.1. A hyphen
# suffix (2026.12.0-1) is rejected: Home Assistant reads it as a pre-release
# that is older than 2026.12.0 and never offers it as an update.
if [[ ! "${config_version}" =~ ^([0-9]+\.[0-9]+\.[0-9]+)(\.[0-9]+)?$ ]]; then
    fail "config.yaml version '${config_version}' must look like 2026.12.0 or 2026.12.0.1"
    exit 1
fi
if [[ "${BASH_REMATCH[1]}" != "${image_version}" ]]; then
    fail "config.yaml version '${config_version}' does not match cloudflared '${image_version}' in the image"
    exit 1
fi
echo "ok: app version ${config_version} matches cloudflared ${image_version}"

# --- 2. No token: the app must stop with an error ---------------------------

echo '{"tunnel_token": null, "log_level": "info"}' > "${workdir}/options-none.json"
set +e
output=$(timeout "${TIMEOUT_SECONDS}" docker run --rm --name "${CONTAINER}" \
    --volume "${workdir}/options-none.json:/data/options.json:ro" "${APP_IMAGE}" 2>&1)
status=$?
set -e
if [[ "${status}" -eq 0 || "${status}" -eq 124 ]]; then
    fail "no token: expected the app to stop with an error, got exit status ${status}"
elif ! grep -q "tunnel_token is not set" <<<"${output}"; then
    fail "no token: the app stopped (status ${status}) without saying why"
else
    echo "ok: no token: the app stops with status ${status} and says why"
fi

# --- 3. With a token: unprivileged, healthy endpoint, token kept private ----

# Shaped like a real token (base64 JSON of account, tunnel ID and secret) with
# random contents, wrapped in the install command the dashboard shows, which
# the run script must accept.
fake_token=$(python3 -c '
import base64, json, os, uuid
print(base64.b64encode(json.dumps({
    "a": "0" * 32,
    "t": str(uuid.uuid4()),
    "s": base64.b64encode(os.urandom(32)).decode(),
}).encode()).decode())')
jq -n --arg token "cloudflared service install ${fake_token}" \
    '{tunnel_token: $token, log_level: "info"}' > "${workdir}/options-token.json"

docker run --detach --name "${CONTAINER}" \
    --volume "${workdir}/options-token.json:/data/options.json:ro" "${APP_IMAGE}" >/dev/null

code=""
for ((i = 0; i < TIMEOUT_SECONDS; i++)); do
    code=$(ready_status)
    [[ "${code}" == "200" || "${code}" == "503" ]] && break
    sleep 1
done
# 503 is the right answer here: Cloudflare rejects the made-up token, so there
# is no connection. What matters is that the endpoint the HEALTHCHECK polls is
# being served.
if [[ "${code}" == "503" ]]; then
    echo "ok: token: health endpoint is served and reports no connection (503)"
else
    fail "token: health endpoint answered '${code}', expected 503"
fi

# "uid cmdline" of every process in the container.
processes=$(docker exec "${CONTAINER}" sh -c '
    for p in /proc/[0-9]*; do
        printf "%s %s\n" "$(awk "/^Uid:/ {print \$2}" "$p/status" 2>/dev/null)" \
            "$(tr "\0" " " < "$p/cmdline" 2>/dev/null)"
    done')
connector=$(grep -E '^[0-9]+ /usr/bin/cloudflared tunnel ' <<<"${processes}" || true)
if [[ -z "${connector}" ]]; then
    fail "token: cloudflared is not running"
elif [[ "${connector%% *}" == "0" ]]; then
    fail "token: cloudflared runs as root"
else
    echo "ok: token: cloudflared runs as uid ${connector%% *}"
fi
if grep -qF "${fake_token}" <<<"${processes}"; then
    fail "token: the token is visible in the process list"
else
    echo "ok: token: the token is not in the process list"
fi

# Long enough for a few rejected connection attempts to be logged.
sleep 10
app_logs=$(docker logs "${CONTAINER}" 2>&1)
if grep -qF "${fake_token}" <<<"${app_logs}"; then
    fail "token: the token is in the logs"
else
    echo "ok: token: the token is not in the logs"
fi
if [[ "$(docker inspect --format '{{.State.Running}}' "${CONTAINER}")" == "true" ]]; then
    echo "ok: token: the app keeps running and retrying"
else
    fail "token: the app stopped"
fi
docker rm --force "${CONTAINER}" >/dev/null

# --- 4. The bundled binary can connect to Cloudflare -------------------------

# A quick tunnel needs no account. It runs cloudflared directly, without the
# run script (which only does token tunnels), so this proves the binary, the
# base image and the health endpoint on this architecture. trycloudflare.com
# is a free service with no uptime promise, hence the retries.
connected=0
for ((attempt = 1; attempt <= QUICK_TUNNEL_ATTEMPTS; attempt++)); do
    docker rm --force "${CONTAINER}" >/dev/null 2>&1 || true
    docker run --detach --name "${CONTAINER}" --entrypoint /usr/bin/cloudflared "${APP_IMAGE}" \
        tunnel --no-autoupdate --metrics 127.0.0.1:20241 --url http://127.0.0.1:9 >/dev/null
    for ((i = 0; i < TIMEOUT_SECONDS; i++)); do
        if [[ "$(ready_status)" == "200" ]]; then
            connected=1
            break 2
        fi
        sleep 1
    done
    echo "quick tunnel: attempt ${attempt} did not connect within ${TIMEOUT_SECONDS}s" >&2
done
if [[ "${connected}" -eq 1 ]]; then
    echo "ok: quick tunnel: connected to Cloudflare after ~${i}s (attempt ${attempt})"
else
    fail "quick tunnel: no connection to Cloudflare in ${QUICK_TUNNEL_ATTEMPTS} attempts"
fi

if [[ "${failed}" -ne 0 ]]; then
    echo "E2E FAILED" >&2
    exit 1
fi
echo "E2E PASSED"
