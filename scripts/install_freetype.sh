#!/usr/bin/env bash
# Install FreeType 2 development files used by Crune's runtime font engine.
set -euo pipefail

if pkg-config --exists freetype2 2>/dev/null; then
  echo "FreeType is already installed: $(pkg-config --modversion freetype2)"
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

if command -v apt-get >/dev/null 2>&1; then
  $SUDO apt-get update
  $SUDO apt-get install -y libfreetype-dev
elif command -v brew >/dev/null 2>&1; then
  brew install freetype
elif command -v dnf >/dev/null 2>&1; then
  $SUDO dnf install -y freetype-devel
elif command -v pacman >/dev/null 2>&1; then
  $SUDO pacman -S --needed --noconfirm freetype2 pkgconf
else
  echo "error: no supported package manager found; install FreeType 2 development files" >&2
  exit 1
fi

if ! pkg-config --exists freetype2 2>/dev/null; then
  echo "error: FreeType was installed but pkg-config cannot find freetype2" >&2
  exit 1
fi
echo "FreeType installed: $(pkg-config --modversion freetype2)"
