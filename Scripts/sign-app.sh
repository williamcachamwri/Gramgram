#!/usr/bin/env bash
set -euo pipefail

# Inside-out macOS signing for Gramgram.app + Sparkle 2 nested bundles.
# Uses a persistent self-signed identity (no paid Apple Developer cert needed)
# so macOS TCC permissions and Gatekeeper allowance persist across Sparkle updates.
APP_DIR="${1:?Usage: ./Scripts/sign-app.sh /path/to/Gramgram.app}"

if [[ ! -d "$APP_DIR" ]]; then
  echo "Error: App bundle not found at $APP_DIR" >&2
  exit 1
fi

IDENTITY="${GRAMGRAM_SIGNING_IDENTITY:--}"
KEYCHAIN_PATH="${GRAMGRAM_SIGNING_KEYCHAIN:-}"
BUNDLE_ID="app.gramgram.macos"

CODESIGN_KC_ARGS=()
FIND_KC_ARGS=()
if [[ -n "$KEYCHAIN_PATH" && -f "$KEYCHAIN_PATH" ]]; then
  if [[ -n "${GRAMGRAM_SIGNING_KEYCHAIN_PASSWORD:-}" ]]; then
    security unlock-keychain -p "$GRAMGRAM_SIGNING_KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH" 2>/dev/null || true
  fi
  CODESIGN_KC_ARGS=(--keychain "$KEYCHAIN_PATH")
  FIND_KC_ARGS=("$KEYCHAIN_PATH")
fi

SIGN_TARGET="$IDENTITY"
if [[ "$IDENTITY" != "-" ]]; then
  if ! security find-identity -p codesigning ${FIND_KC_ARGS[@]+"${FIND_KC_ARGS[@]}"} 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    echo "Warning: Signing identity '$IDENTITY' not found; falling back to ad-hoc signing." >&2
    SIGN_TARGET="-"
  fi
fi

# Re-signing with --force would drop the entitlements run-gramgram.sh embedded (camera, microphone,
# library validation), so read them first and sign again with the same set.
ENT_FILE="$(mktemp -t gramgram-ent)"
ENT_ARGS=()
if codesign -d --entitlements :- "$APP_DIR" > "$ENT_FILE" 2>/dev/null && grep -q "<key>" "$ENT_FILE"; then
  ENT_ARGS=(--entitlements "$ENT_FILE")
fi

sign_nested() {
  local target="$1"
  if [[ -e "$target" ]]; then
    codesign --force --sign "$SIGN_TARGET" ${CODESIGN_KC_ARGS[@]+"${CODESIGN_KC_ARGS[@]}"} --timestamp=none "$target"
  fi
}

SPARKLE_DIR="$APP_DIR/Contents/Frameworks/Sparkle.framework"
if [[ -d "$SPARKLE_DIR" ]]; then
  sign_nested "$SPARKLE_DIR/Versions/B/XPCServices/Downloader.xpc"
  sign_nested "$SPARKLE_DIR/Versions/B/XPCServices/Installer.xpc"
  sign_nested "$SPARKLE_DIR/Versions/B/Autoupdate"
  sign_nested "$SPARKLE_DIR/Versions/B/Updater.app"
  sign_nested "$SPARKLE_DIR"
fi

if [[ -d "$APP_DIR/Contents/Frameworks/TDLibFramework.framework" ]]; then
  sign_nested "$APP_DIR/Contents/Frameworks/TDLibFramework.framework"
fi

for DYLIB in "$APP_DIR"/Contents/Frameworks/*.dylib; do
  sign_nested "$DYLIB"
done

REQ="designated => identifier \"${BUNDLE_ID}\""
codesign --force --sign "$SIGN_TARGET" ${CODESIGN_KC_ARGS[@]+"${CODESIGN_KC_ARGS[@]}"} --timestamp=none ${ENT_ARGS[@]+"${ENT_ARGS[@]}"} -r="$REQ" "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

echo "Signed $APP_DIR (identity: $SIGN_TARGET)"
