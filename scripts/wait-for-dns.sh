#!/usr/bin/env bash
# Wait until the local NetBird DNS resolver is ready, and optionally until
# given hostnames resolve to private IPs only (NetBird CGNAT / RFC1918).
set -euo pipefail

TIMEOUT="${DNS_TIMEOUT:-60}"
INTERVAL=2
HOSTS_RAW="${DNS_HOSTS:-}"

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

# Accept hostname or URL; return bare hostname.
normalize_host() {
  local raw="$1"
  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"
  [ -z "$raw" ] && return 0

  raw="${raw#*://}"
  raw="${raw%%/*}"
  raw="${raw%%\?*}"
  raw="${raw%%\#*}"
  raw="${raw#*@}"

  if [[ "$raw" == \[* ]]; then
    raw="${raw#\[}"
    raw="${raw%%\]*}"
  else
    raw="${raw%%:*}"
  fi

  printf '%s\n' "$raw"
}

# NetBird CGNAT 100.64/10 or RFC1918.
is_private_ip() {
  local ip="$1"
  [[ "$ip" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || return 1
  local a=${BASH_REMATCH[1]} b=${BASH_REMATCH[2]}
  ((a == 10)) && return 0
  ((a == 192 && b == 168)) && return 0
  ((a == 172 && b >= 16 && b <= 31)) && return 0
  ((a == 100 && b >= 64 && b <= 127)) && return 0
  return 1
}

resolve_ipv4() {
  getent ahostsv4 "$1" 2>/dev/null | awk '{print $1}' | sort -u
}

# True when there is at least one IP and every IP is private.
all_private_ips() {
  local ip
  [ "$#" -eq 0 ] && return 1
  for ip in "$@"; do
    is_private_ip "$ip" || return 1
  done
}

dump_status_hint() {
  "${SUDO[@]}" netbird status 2>/dev/null | grep -E 'Management:|DNS|FQDN:|NetBird IP:' || true
}

dump_debug() {
  echo "::group::netbird status"
  "${SUDO[@]}" netbird status || true
  echo "::endgroup::"
  echo "::group::/etc/resolv.conf"
  cat /etc/resolv.conf || true
  echo "::endgroup::"
}

deadline=$((SECONDS + TIMEOUT))

# --- 1) local NetBird DNS resolver ---
echo "Waiting up to ${TIMEOUT}s for local NetBird DNS..."

while [ "$SECONDS" -lt "$deadline" ]; do
  ns="$(local_nameserver)"
  if [ -z "$ns" ]; then
    echo "No nameserver in /etc/resolv.conf yet..."
  elif resolver_answers "$ns"; then
    echo "Local DNS resolver at ${ns} is responding"
    break
  else
    echo "Waiting for local DNS resolver at ${ns}..."
  fi

  dump_status_hint
  sleep "$INTERVAL"
done

if [ "$SECONDS" -ge "$deadline" ]; then
  echo "::error::Timed out after ${TIMEOUT}s waiting for local DNS" >&2
  dump_debug
  exit 1
fi

# --- 2) optional hostnames must resolve to private IPs only ---
if [ -z "${HOSTS_RAW//[[:space:],]/}" ]; then
  exit 0
fi

declare -a hosts=()
declare -A seen=()
IFS=$' ,\t\n' read -r -a raw_hosts <<< "$HOSTS_RAW"
for raw in "${raw_hosts[@]}"; do
  host="$(normalize_host "$raw")"
  [ -z "$host" ] && continue
  [ -n "${seen[$host]+x}" ] && continue
  seen["$host"]=1
  hosts+=("$host")
done

if [ "${#hosts[@]}" -eq 0 ]; then
  echo "::error::dns-hosts was set but no valid hostname could be parsed from: ${HOSTS_RAW}" >&2
  exit 1
fi

echo "Waiting for private-only DNS: ${hosts[*]}"

while [ "$SECONDS" -lt "$deadline" ]; do
  pending=()
  remaining=()

  for host in "${hosts[@]}"; do
    mapfile -t ips < <(resolve_ipv4 "$host")
    if all_private_ips "${ips[@]}"; then
      echo "Resolved ${host} -> ${ips[*]} (internal)"
      continue
    fi

    remaining+=("$host")
    if [ "${#ips[@]}" -eq 0 ]; then
      pending+=("$host (unresolved)")
    else
      pending+=("$host -> ${ips[*]}")
    fi
  done

  hosts=("${remaining[@]}")
  if [ "${#hosts[@]}" -eq 0 ]; then
    echo "All dns-hosts resolve to private IPs only"
    exit 0
  fi

  echo "Waiting for private-only DNS: ${pending[*]}"
  dump_status_hint
  sleep "$INTERVAL"
done

echo "::error::Timed out after ${TIMEOUT}s waiting for private-only DNS" >&2
for host in "${hosts[@]}"; do
  echo "::group::resolve ${host}"
  resolve_ipv4 "$host" || true
  getent ahosts "$host" || true
  echo "::endgroup::"
done
dump_debug
exit 1
