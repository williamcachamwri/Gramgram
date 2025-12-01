#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

"$ROOT_DIR/stop-gramgram.sh"

echo "==> Verifying untouched tdesktop macOS backend..."
if [[ -d "$ROOT_DIR/tdesktop/.git" ]]; then
  DIFF_OUT="$(git -C "$ROOT_DIR/tdesktop" status --porcelain)"
  if [[ -n "$DIFF_OUT" ]]; then
    echo "ERROR: Upstream tdesktop backend has unexpected modifications:" >&2
    echo "$DIFF_OUT" >&2
    exit 1
  fi
  echo "    tdesktop working tree is 100% clean."
fi

echo "==> Building Universal Gramgram (arm64 + x86_64, Swift 6 + TDLib + C++20 CTDesktopBridge)..."
SWIFT_UNIVERSAL_FLAGS=(-c release --arch arm64 --arch x86_64 -Xcc -O3)

swift build "${SWIFT_UNIVERSAL_FLAGS[@]}"
BIN_DIR="$(swift build "${SWIFT_UNIVERSAL_FLAGS[@]}" --show-bin-path)"
BIN_PATH="$BIN_DIR/Gramgram"
echo "==> Universal Mach-O architectures: $(lipo -archs "$BIN_PATH" 2>/dev/null || echo unknown)"

APP_BUNDLE="$ROOT_DIR/build/Gramgram.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$FRAMEWORKS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/Gramgram"
chmod +x "$MACOS_DIR/Gramgram"

# Bundle any dynamic TDLibFramework or libtdjson dylibs if dynamically linked or present
XCFRAMEWORK_MAC_SLICE="$ROOT_DIR/.Frameworks/TDLibFramework.xcframework/macos-arm64_x86_64/TDLibFramework.framework"
if [[ -d "$XCFRAMEWORK_MAC_SLICE" ]]; then
  if otool -L "$MACOS_DIR/Gramgram" | grep -q "TDLibFramework"; then
