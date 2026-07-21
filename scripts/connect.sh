#!/usr/bin/env bash
# Start the NetBird daemon and register this runner as an ephemeral peer.
set -euo pipefail

: "${NB_SETUP_KEY:?setup-key is required}"
MGMT_URL="${NB_MANAGEMENT_URL:-https://api.netbird.io:443}"
HOSTNAME_ARG="${NB_HOSTNAME:-}"
PSK="${NB_PRESHARED_KEY:-}"
ALLOW_SSH="${ALLOW_SSH:-false}"

SUDO=()
if [ "$(id -u)" -ne 0 ]; then
  SUDO=(sudo)
fi

"${SUDO[@]}" netbird service install 2>/dev/null || true
"${SUDO[@]}" netbird service start
sleep 2

# Fall back if no hostname was provided.
if [ -z "$HOSTNAME_ARG" ]; then
  HOSTNAME_ARG="gh-runner-${GITHUB_REPOSITORY##*/}"
fi

args=(--setup-key "$NB_SETUP_KEY" --management-url "$MGMT_URL")
[ -n "$HOSTNAME_ARG" ] && args+=(--hostname "$HOSTNAME_ARG")
[ -n "$PSK" ] && args+=(--preshared-key "$PSK")

# --- optionally enable the NetBird SSH server on the runner ---
if [ "$ALLOW_SSH" = "true" ]; then
  args+=(--allow-server-ssh --enable-ssh-local-port-forwarding \
    --enable-ssh-remote-port-forwarding --enable-ssh-sftp --enable-ssh-root \
    --network-monitor=true --disable-ssh-auth)
fi

"${SUDO[@]}" netbird up "${args[@]}"

# Wait until management reports Connected so peers/DNS can come up.
echo "Waiting for NetBird management connection..."
deadline=$((SECONDS + 60))
while [ "$SECONDS" -lt "$deadline" ]; do
  if "${SUDO[@]}" netbird status 2>/dev/null | grep -q 'Management: Connected'; then
    echo "NetBird management is connected"
    exit 0
  fi
  sleep 2
done

echo "::warning::Timed out waiting for Management: Connected; continuing anyway"
"${SUDO[@]}" netbird status || true
