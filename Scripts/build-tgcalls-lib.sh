#!/usr/bin/env bash
# Stage 2: builds libtgcalls.a against the tg_owt install produced by build-tgcalls.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.tools/tgcalls"
BREW="$(brew --prefix)"

cmake -S "$ROOT/Scripts/tgcalls" -B "$WORK/tgcalls-out" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
  -DCMAKE_INSTALL_PREFIX="$WORK/install" \
  -DCMAKE_PREFIX_PATH="$WORK/install" \
  -DTGCALLS_ROOT="$WORK/tgcalls" \
  -DRNNOISE_ROOT="$WORK/rnnoise" \
  -DBREW_PREFIX="$BREW"
cmake --build "$WORK/tgcalls-out" -j "$(sysctl -n hw.ncpu)"
cmake --install "$WORK/tgcalls-out"
echo "==> tgcalls done"
