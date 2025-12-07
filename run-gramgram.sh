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
    echo "==> Embedding dynamic TDLibFramework.framework..."
    ditto "$XCFRAMEWORK_MAC_SLICE" "$FRAMEWORKS_DIR/TDLibFramework.framework"
    codesign --force --sign - "$FRAMEWORKS_DIR/TDLibFramework.framework" >/dev/null 2>&1 || true
  fi
fi

for DYLIB_CANDIDATE in "$ROOT_DIR/.Frameworks/"*.dylib "$BIN_DIR/"*.dylib; do
  if [[ -f "$DYLIB_CANDIDATE" ]]; then
    DYLIB_NAME="$(basename "$DYLIB_CANDIDATE")"
    echo "==> Embedding dynamic library $DYLIB_NAME..."
    cp -L "$DYLIB_CANDIDATE" "$FRAMEWORKS_DIR/$DYLIB_NAME"
    chmod +x "$FRAMEWORKS_DIR/$DYLIB_NAME"
    install_name_tool -id "@rpath/$DYLIB_NAME" "$FRAMEWORKS_DIR/$DYLIB_NAME" 2>/dev/null || true
    OLD_REF="$(otool -L "$MACOS_DIR/Gramgram" | awk '/'"$DYLIB_NAME"'/ {print $1; exit}')"
    if [[ -n "$OLD_REF" && "$OLD_REF" != "@rpath/$DYLIB_NAME" ]]; then
      install_name_tool -change "$OLD_REF" "@rpath/$DYLIB_NAME" "$MACOS_DIR/Gramgram" 2>/dev/null || true
    fi
    codesign --force --sign - "$FRAMEWORKS_DIR/$DYLIB_NAME" >/dev/null 2>&1 || true
  fi
done

if ! otool -l "$MACOS_DIR/Gramgram" | grep -A2 LC_RPATH | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/Gramgram" 2>/dev/null || true
fi

ICON_PNG="$ROOT_DIR/Design/gramgram-icon/apple/macOS/Default.png"
ICON_COMPOSER_BUNDLE="$ROOT_DIR/Icon/AppIcon.icon"

if [[ -f "$ICON_PNG" ]]; then
  cp "$ICON_PNG" "$RESOURCES_DIR/gramgram-icon.png"
fi

if [[ -d "$ICON_COMPOSER_BUNDLE" ]] && command -v actool >/dev/null 2>&1; then
  echo "==> Compiling native macOS 26 Liquid Glass Icon/AppIcon.icon via actool..."
  PARTIAL_PLIST="$ROOT_DIR/build/assetcatalog_generated_info.plist"
  actool "$ICON_COMPOSER_BUNDLE" \
    --compile "$RESOURCES_DIR" \
    --output-format human-readable-text \
    --notices --warnings --errors \
    --output-partial-info-plist "$PARTIAL_PLIST" \
    --app-icon AppIcon \
    --include-all-app-icons \
