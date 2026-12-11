#!/usr/bin/env bash
# Install the GLFW system library used by Crune's desktop window mode.
set -euo pipefail

if pkg-config --exists glfw3 2>/dev/null; then
  echo "GLFW is already installed: $(pkg-config --modversion glfw3)"
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

if command -v apt-get >/dev/null 2>&1; then
  $SUDO apt-get update
  $SUDO apt-get install -y libglfw3-dev
elif command -v brew >/dev/null 2>&1; then
  brew install glfw
elif command -v dnf >/dev/null 2>&1; then
  $SUDO dnf install -y glfw-devel
elif command -v pacman >/dev/null 2>&1; then
  $SUDO pacman -S --needed --noconfirm glfw
else
  echo "error: no supported package manager found; install GLFW 3.4 development files" >&2
  exit 1
fi

if ! pkg-config --exists glfw3 2>/dev/null; then
  echo "error: GLFW was installed but pkg-config cannot find glfw3" >&2
  exit 1
fi
echo "GLFW installed: $(pkg-config --modversion glfw3)"
