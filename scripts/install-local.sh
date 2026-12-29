#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build and install ReyPanel locally into ~/.local (no root required)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFIX="${PREFIX:-$HOME/.local}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"

cmake -B "$BUILD_DIR" -S "$ROOT_DIR" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$PREFIX"
cmake --build "$BUILD_DIR" -j"$(nproc)"
cmake --install "$BUILD_DIR"

# Install user systemd unit and enable it when running under systemd
if command -v systemctl >/dev/null 2>&1; then
  mkdir -p "$HOME/.config/systemd/user"
  cp "$BUILD_DIR/reypanel.service" "$HOME/.config/systemd/user/reypanel.service"
  systemctl --user daemon-reload || true
  echo "Installed systemd user unit: ~/.config/systemd/user/reypanel.service"
  echo "Enable & start with: systemctl --user enable --now reypanel.service"
fi

echo "ReyPanel installed to $PREFIX/bin/reypanel"
