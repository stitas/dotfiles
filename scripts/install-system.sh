#!/usr/bin/env bash

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Installing greetd configuration..."

sudo install -D -o root -g root -m 644 \
    "$DOTFILES_DIR/system/etc/greetd/config.toml" \
    /etc/greetd/config.toml

echo "Enabling greetd service..."

sudo systemctl enable greetd.service

echo "System configuration installed successfully."
