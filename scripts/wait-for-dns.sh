#!/usr/bin/env bash
# Wait until the local NetBird DNS resolver is ready.
set -euo pipefail

TIMEOUT="${DNS_TIMEOUT:-60}"
INTERVAL=2

SUDO=()
if [ "$(id -u)" -ne 0 ]; then
  SUDO=(sudo)
fi

if ! [[ "$TIMEOUT" =~ ^[0-9]+$ ]] || [ "$TIMEOUT" -le 0 ]; then
  echo "::error::dns-timeout must be a positive integer (got '${TIMEOUT}')" >&2
  exit 1
fi

local_nameserver() {
  awk '/^nameserver[[:space:]]+/ { print $2; exit }' /etc/resolv.conf 2>/dev/null || true
}

resolver_answers() {
  local ns="$1"
  if command -v dig >/dev/null 2>&1; then
    dig +time=1 +tries=1 +short @"$ns" . NS >/dev/null 2>&1
    return $?
  fi
  if command -v nslookup >/dev/null 2>&1; then
    nslookup -timeout=1 . "$ns" >/dev/null 2>&1
    return $?
  fi
  timeout 1 bash -c "echo >/dev/udp/${ns}/53" 2>/dev/null
}

echo "Waiting up to ${TIMEOUT}s for local NetBird DNS..."
deadline=$((SECONDS + TIMEOUT))

while [ "$SECONDS" -lt "$deadline" ]; do
  ns="$(local_nameserver)"
  if [ -z "$ns" ]; then
    echo "No nameserver in /etc/resolv.conf yet..."
  elif resolver_answers "$ns"; then
    echo "Local DNS resolver at ${ns} is responding"
    exit 0
  else
    echo "Waiting for local DNS resolver at ${ns}..."
  fi

  "${SUDO[@]}" netbird status 2>/dev/null | grep -E 'Management:|DNS|FQDN:|NetBird IP:' || true
  sleep "$INTERVAL"
done

echo "::error::Timed out after ${TIMEOUT}s waiting for local DNS" >&2
echo "::group::netbird status"
"${SUDO[@]}" netbird status || true
echo "::endgroup::"
echo "::group::/etc/resolv.conf"
cat /etc/resolv.conf || true
echo "::endgroup::"
exit 1
