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

echo "==> Building native arm64 Gramgram (fast incremental build reusing prebuilt TDLib & CTDesktopBridge)..."
# Pass GRAMGRAM_UNIVERSAL=1 only when explicitly packaging a dual-arch distribution binary
if [[ "${GRAMGRAM_UNIVERSAL:-0}" == "1" ]]; then
  SWIFT_BUILD_FLAGS=(-c release --arch arm64 --arch x86_64 -Xcc -O3)
elif [[ "${GRAMGRAM_RELEASE:-0}" == "1" ]]; then
  SWIFT_BUILD_FLAGS=(-c release --arch arm64 -Xcc -O3)
else
  SWIFT_BUILD_FLAGS=(--arch arm64)
fi

swift build "${SWIFT_BUILD_FLAGS[@]}"
BIN_DIR="$(swift build "${SWIFT_BUILD_FLAGS[@]}" --show-bin-path)"
BIN_PATH="$BIN_DIR/Gramgram"
echo "==> Mach-O architectures: $(lipo -archs "$BIN_PATH" 2>/dev/null || echo unknown)"

APP_BUNDLE="$ROOT_DIR/build/Gramgram.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$FRAMEWORKS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/Gramgram"
chmod +x "$MACOS_DIR/Gramgram"

# Bundle any dynamic TDLibFramework, Sparkle.framework, or libtdjson dylibs if dynamically linked or present
XCFRAMEWORK_MAC_SLICE="$ROOT_DIR/.Frameworks/TDLibFramework.xcframework/macos-arm64_x86_64/TDLibFramework.framework"
if [[ -d "$XCFRAMEWORK_MAC_SLICE" ]]; then
  if otool -L "$MACOS_DIR/Gramgram" | grep -q "TDLibFramework"; then
    echo "==> Embedding dynamic TDLibFramework.framework..."
    ditto "$XCFRAMEWORK_MAC_SLICE" "$FRAMEWORKS_DIR/TDLibFramework.framework"
    codesign --force --sign - "$FRAMEWORKS_DIR/TDLibFramework.framework" >/dev/null 2>&1 || true
  fi
fi

SPARKLE_FRAMEWORK_CANDIDATE=""
for CANDIDATE in \
  "$BIN_DIR/Sparkle.framework" \
  "$ROOT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"; do
  if [[ -d "$CANDIDATE" ]]; then
    SPARKLE_FRAMEWORK_CANDIDATE="$CANDIDATE"
    break
  fi
done
if [[ -n "$SPARKLE_FRAMEWORK_CANDIDATE" ]]; then
  echo "==> Embedding Sparkle.framework..."
  ditto "$SPARKLE_FRAMEWORK_CANDIDATE" "$FRAMEWORKS_DIR/Sparkle.framework"
  codesign --force --deep --sign - "$FRAMEWORKS_DIR/Sparkle.framework" >/dev/null 2>&1 || true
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

if [[ "${GRAMGRAM_BUNDLE_HOMEBREW_DYLIBS:-0}" == "1" ]]; then
  while IFS= read -r BREW_REF; do
    [[ -z "$BREW_REF" || ! -f "$BREW_REF" ]] && continue
    BREW_NAME="$(basename "$BREW_REF")"
    if [[ ! -f "$FRAMEWORKS_DIR/$BREW_NAME" ]]; then
      echo "==> Bundling Homebrew dylib $BREW_NAME..."
      cp -L "$BREW_REF" "$FRAMEWORKS_DIR/$BREW_NAME"
      chmod +w,+x "$FRAMEWORKS_DIR/$BREW_NAME"
      install_name_tool -id "@rpath/$BREW_NAME" "$FRAMEWORKS_DIR/$BREW_NAME" 2>/dev/null || true
      codesign --force --sign - "$FRAMEWORKS_DIR/$BREW_NAME" >/dev/null 2>&1 || true
    fi
    install_name_tool -change "$BREW_REF" "@rpath/$BREW_NAME" "$MACOS_DIR/Gramgram" 2>/dev/null || true
  done < <(otool -L "$MACOS_DIR/Gramgram" | awk '/\/(opt\/homebrew|usr\/local)\// {print $1}')
fi

if ! otool -l "$MACOS_DIR/Gramgram" | grep -A2 LC_RPATH | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/Gramgram" 2>/dev/null || true
fi

ICON_PNG="$ROOT_DIR/Design/gramgram-icon/apple/macOS/Default.png"
ICON_COMPOSER_BUNDLE="$ROOT_DIR/Icon/AppIcon.icon"

if [[ -d "$ROOT_DIR/Resources/Sounds" ]]; then
  mkdir -p "$RESOURCES_DIR/Sounds"
  cp -f "$ROOT_DIR/Resources/Sounds/"*.mp3 "$RESOURCES_DIR/Sounds/" 2>/dev/null || true
fi
XCODE_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
ICTOOL_BIN="$XCODE_DEV_DIR/../Applications/Icon Composer.app/Contents/Executables/ictool"

ICON_CACHE_DIR="$ROOT_DIR/build/.icon-cache"
PREBUILT_ICON_DIR="$ROOT_DIR/Resources/PrebuiltIcon"
mkdir -p "$ICON_CACHE_DIR"
ICON_JSON="$ICON_COMPOSER_BUNDLE/icon.json"
HOST_MACOS_MAJOR="$(sw_vers -productVersion 2>/dev/null | cut -d. -f1 || echo 15)"

if [[ -f "$ICON_CACHE_DIR/Assets.car" && -f "$ICON_CACHE_DIR/AppIcon.icns" && ( ! -f "$ICON_JSON" || "$ICON_CACHE_DIR/Assets.car" -nt "$ICON_JSON" ) ]]; then
  echo "==> Reusing cached Liquid Glass Assets.car & AppIcon.icns..."
  cp -f "$ICON_CACHE_DIR/Assets.car" "$RESOURCES_DIR/Assets.car"
  cp -f "$ICON_CACHE_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
  [[ -f "$ICON_CACHE_DIR/gramgram-icon.png" ]] && cp -f "$ICON_CACHE_DIR/gramgram-icon.png" "$RESOURCES_DIR/gramgram-icon.png"
elif [[ "${HOST_MACOS_MAJOR:-15}" -lt 26 && -f "$PREBUILT_ICON_DIR/Assets.car" && -f "$PREBUILT_ICON_DIR/AppIcon.icns" ]]; then
  echo "==> Using precompiled macOS 26 Liquid Glass icon assets (host macOS ${HOST_MACOS_MAJOR})..."
  cp -f "$PREBUILT_ICON_DIR/Assets.car" "$RESOURCES_DIR/Assets.car"
  cp -f "$PREBUILT_ICON_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
  [[ -f "$PREBUILT_ICON_DIR/gramgram-icon.png" ]] && cp -f "$PREBUILT_ICON_DIR/gramgram-icon.png" "$RESOURCES_DIR/gramgram-icon.png"
else
  if [[ -d "$ICON_COMPOSER_BUNDLE" && -x "$ICTOOL_BIN" ]]; then
    "$ICTOOL_BIN" "$ICON_COMPOSER_BUNDLE" \
      --export-image \
      --output-file "$RESOURCES_DIR/gramgram-icon.png" \
      --platform macOS \
      --rendition Default \
      --width 1024 --height 1024 --scale 1 >/dev/null 2>&1 || true
  elif [[ -f "$ICON_PNG" ]]; then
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
      --enable-on-demand-resources NO \
      --development-region en \
      --target-device mac \
      --minimum-deployment-target 26.0 \
      --platform macosx
    [[ -f "$RESOURCES_DIR/Assets.car" ]] && cp -f "$RESOURCES_DIR/Assets.car" "$ICON_CACHE_DIR/Assets.car"
    [[ -f "$RESOURCES_DIR/AppIcon.icns" ]] && cp -f "$RESOURCES_DIR/AppIcon.icns" "$ICON_CACHE_DIR/AppIcon.icns"
    [[ -f "$RESOURCES_DIR/gramgram-icon.png" ]] && cp -f "$RESOURCES_DIR/gramgram-icon.png" "$ICON_CACHE_DIR/gramgram-icon.png"
  elif [[ -f "$ICON_PNG" ]]; then
  echo "==> Fallback packaging multi-resolution AppIcon.icns..."
  ICONSET_DIR="$ROOT_DIR/build/AppIcon.iconset"
  rm -rf "$ICONSET_DIR"
  mkdir -p "$ICONSET_DIR"

  sips -z 16 16     "$ICON_PNG" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
  sips -z 32 32     "$ICON_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
  sips -z 32 32     "$ICON_PNG" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
  sips -z 64 64     "$ICON_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
  sips -z 128 128   "$ICON_PNG" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
  sips -z 256 256   "$ICON_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
  sips -z 256 256   "$ICON_PNG" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
  sips -z 512 512   "$ICON_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
  sips -z 512 512   "$ICON_PNG" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
  cp "$ICON_PNG" "$ICONSET_DIR/icon_512x512@2x.png"

  iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
  rm -rf "$ICONSET_DIR"
  fi
fi

GRAMGRAM_VERSION="${GRAMGRAM_VERSION:-0.1.0}"
GRAMGRAM_BUILD_NUMBER="${GRAMGRAM_BUILD_NUMBER:-1}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_EDDSA_PUBLIC_KEY:-vT34hUF6aqwD+I0+vUn2wBM4msIKz8Xls23oX/y6m+g=}"
TELEGRAM_API_ID_VAL="${GRAMGRAM_TELEGRAM_API_ID:-}"
TELEGRAM_API_HASH_VAL="${GRAMGRAM_TELEGRAM_API_HASH:-}"

cat > "$CONTENTS_DIR/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Gramgram</string>
    <key>CFBundleExecutable</key>
    <string>Gramgram</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>app.gramgram.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Gramgram</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${GRAMGRAM_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${GRAMGRAM_BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.social-networking</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>SUFeedURL</key>
    <string>https://raw.githubusercontent.com/williamcachamwri/Gramgram/main/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string>${SPARKLE_PUBLIC_ED_KEY}</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
    <key>SUScheduledCheckInterval</key>
    <integer>86400</integer>
    <key>GramgramTelegramAPIID</key>
    <string>${TELEGRAM_API_ID_VAL}</string>
    <key>GramgramTelegramAPIHash</key>
    <string>${TELEGRAM_API_HASH_VAL}</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Gramgram uses your microphone for voice and video calls, group voice chats, and voice messages.</string>
    <key>NSCameraUsageDescription</key>
    <string>Gramgram uses your camera for video calls, group video chats, and video messages.</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>Gramgram uses your Mac location only when you choose to share a location pin in a conversation.</string>
</dict>
</plist>
PLIST

printf "APPL????" > "$CONTENTS_DIR/PkgInfo"

ENTITLEMENTS_PLIST="$ROOT_DIR/build/Gramgram.entitlements"
cat > "$ENTITLEMENTS_PLIST" << 'ENTPLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.device.camera</key>
    <true/>
    <key>com.apple.security.device.audio-input</key>
    <true/>
    <key>com.apple.security.cs.disable-library-validation</key>
    <true/>
</dict>
</plist>
ENTPLIST

codesign --force --deep --entitlements "$ENTITLEMENTS_PLIST" --sign - "$APP_BUNDLE" >/dev/null 2>&1 || codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
touch "$APP_BUNDLE"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "==> Built signed macOS app bundle at: $APP_BUNDLE"
if [[ "${GRAMGRAM_NO_LAUNCH:-0}" != "1" ]]; then
  GRAMGRAM_TDESKTOP_ROOT="$ROOT_DIR/tdesktop" open "$APP_BUNDLE"
  echo "==> Launched Gramgram.app"
fi
