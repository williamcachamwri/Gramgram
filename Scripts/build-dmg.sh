#!/usr/bin/env bash
set -euo pipefail

# Usage: ./Scripts/build-dmg.sh <path/to/Gramgram.app> <output.dmg> [volume-name]
APP_PATH="${1:?Usage: build-dmg.sh <Gramgram.app> <output.dmg> [volume-name]}"
OUT_DMG="${2:?Usage: build-dmg.sh <Gramgram.app> <output.dmg> [volume-name]}"
VOL_NAME="${3:-Gramgram}"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/gramgram-dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

mkdir -p "$(dirname "$OUT_DMG")"
rm -f "$OUT_DMG"

ditto "$APP_PATH" "$STAGE_DIR/Gramgram.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$OUT_DMG" >/dev/null

echo "Created DMG: $OUT_DMG ($(du -h "$OUT_DMG" | awk '{print $1}'))"
