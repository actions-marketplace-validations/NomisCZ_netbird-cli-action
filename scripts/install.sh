#!/usr/bin/env bash
# Install NetBird via the official installer:
# https://docs.netbird.io/get-started/install/linux
set -euo pipefail

# Official script knobs (see https://pkgs.netbird.io/install.sh)
export NETBIRD_RELEASE="${NB_VERSION:-latest}"
# Binary install is faster and more predictable on ephemeral CI runners.
export USE_BIN_INSTALL="${USE_BIN_INSTALL:-true}"

echo "Installing NetBird (release=${NETBIRD_RELEASE}) via pkgs.netbird.io..."
curl -fsSL https://pkgs.netbird.io/install.sh | sh

echo "Installed: $(netbird version)"
