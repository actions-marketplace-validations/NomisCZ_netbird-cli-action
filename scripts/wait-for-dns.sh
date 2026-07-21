#!/usr/bin/env bash
# Wait until the local NetBird DNS resolver is ready (and optionally resolves a host).
set -euo pipefail

TIMEOUT="${DNS_TIMEOUT:-60}"
CHECK_HOST="${DNS_CHECK_HOST:-}"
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
  # Prefer the first nameserver NetBird wrote into resolv.conf.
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
  # Last resort: UDP connect probe to port 53.
  timeout 1 bash -c "echo >/dev/udp/${ns}/53" 2>/dev/null
}

host_resolves() {
  local host="$1"
  local ns="$2"

  if command -v dig >/dev/null 2>&1; then
    local out
    out="$(dig +time=1 +tries=1 +short @"$ns" "$host" 2>/dev/null || true)"
    # Ignore CNAME-only empty A/AAAA chains by requiring a non-empty answer.
    if printf '%s' "$out" | grep -Eq '[0-9a-fA-F:.]+'; then
      return 0
    fi
  fi

  if getent hosts "$host" >/dev/null 2>&1; then
    return 0
  fi

  if command -v nslookup >/dev/null 2>&1; then
    nslookup -timeout=1 "$host" "$ns" 2>/dev/null | grep -qiE 'Address:|Name:'
    return $?
  fi

  return 1
}

echo "Waiting up to ${TIMEOUT}s for local NetBird DNS..."
deadline=$((SECONDS + TIMEOUT))

while [ "$SECONDS" -lt "$deadline" ]; do
  ns="$(local_nameserver)"
  if [ -z "$ns" ]; then
    echo "No nameserver in /etc/resolv.conf yet..."
  elif [ -n "$CHECK_HOST" ]; then
    if host_resolves "$CHECK_HOST" "$ns"; then
      echo "Local DNS ready — resolved '${CHECK_HOST}' via ${ns}"
      exit 0
    fi
    echo "Waiting for '${CHECK_HOST}' via ${ns}..."
  else
    if resolver_answers "$ns"; then
      echo "Local DNS resolver at ${ns} is responding"
      exit 0
    fi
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
