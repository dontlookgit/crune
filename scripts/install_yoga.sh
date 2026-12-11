#!/usr/bin/env bash
# Install Meta's Yoga C library so Crystal can link `LibYoga` (-lyogacore).
#
# Ubuntu/Debian: installs the distro package when available.
# Other systems: builds Yoga from source with CMake into /usr/local.
set -euo pipefail

find_yoga_lib() {
  find /usr/lib /usr/lib64 /usr/local/lib /usr/lib/x86_64-linux-gnu \
    -maxdepth 2 \( -name 'libyogacore.so*' -o -name 'libyogacore.a' \) \
    -print -quit 2>/dev/null || true
}

have_yoga_headers() {
  [ -f /usr/include/yoga/Yoga.h ] || [ -f /usr/local/include/yoga/Yoga.h ]
}

YOGA_LIB="$(find_yoga_lib)"
if [ -n "$YOGA_LIB" ] && have_yoga_headers; then
  echo "Yoga is already installed: $YOGA_LIB"
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

if command -v apt-get >/dev/null 2>&1; then
  echo "Installing libyoga-dev with apt..."
  $SUDO apt-get update
  $SUDO apt-get install -y libyoga-dev
  YOGA_LIB="$(find_yoga_lib)"
  if [ -n "$YOGA_LIB" ] && have_yoga_headers; then
    echo "Yoga installed: $YOGA_LIB"
    exit 0
  fi
  echo "The apt package did not provide libyogacore; falling back to a source build."
fi

for tool in git cmake c++; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: $tool is required to build Yoga from source" >&2
    exit 1
  fi
done

YOGA_TAG="${YOGA_TAG:-v3.2.1}"
BUILD_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/crune-yoga.XXXXXX")"
trap 'rm -rf "$BUILD_ROOT"' EXIT

echo "Building Yoga ${YOGA_TAG} from source in ${BUILD_ROOT}..."
git clone --depth 1 --branch "$YOGA_TAG" https://github.com/facebook/yoga.git "$BUILD_ROOT/yoga"
cmake -S "$BUILD_ROOT/yoga" -B "$BUILD_ROOT/yoga/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  -DYOGA_BUILD_UNIT_TESTS=OFF \
  -DYOGA_BUILD_BENCHMARKS=OFF
cmake --build "$BUILD_ROOT/yoga/build" --parallel
$SUDO cmake --install "$BUILD_ROOT/yoga/build"
if command -v ldconfig >/dev/null 2>&1; then
  $SUDO ldconfig || true
fi

YOGA_LIB="$(find_yoga_lib)"
if [ -z "$YOGA_LIB" ]; then
  echo "error: Yoga was built but libyogacore could not be found" >&2
  exit 1
fi
echo "Yoga installed: $YOGA_LIB"
