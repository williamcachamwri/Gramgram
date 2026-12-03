#!/usr/bin/env bash
set -euo pipefail

# Usage: ./Scripts/generate-release-notes.sh <output.md> <tag>
OUT_FILE="${1:?Usage: generate-release-notes.sh <output.md> <tag>}"
TAG="${2:-v0.1.0}"

PREV_TAG="$(git describe --tags --abbrev=0 "${TAG}^" 2>/dev/null || true)"
if [[ -n "$PREV_TAG" ]]; then
  RANGE="${PREV_TAG}..HEAD"
else
  RANGE="HEAD~40..HEAD"
fi

mkdir -p "$(dirname "$OUT_FILE")"

{
  echo "## Gramgram ${TAG}"
  echo ""
  echo "Native Swift 6 + SwiftUI + AppKit Telegram client for **macOS 26 Tahoe Liquid Glass**, powered by **TDLib 1.8.71**."
  echo ""

  FEATS="$(git log "$RANGE" --pretty=format:'- %s (%h)' --grep='^feat' 2>/dev/null || true)"
  FIXES="$(git log "$RANGE" --pretty=format:'- %s (%h)' --grep='^fix' 2>/dev/null || true)"
  PERFS="$(git log "$RANGE" --pretty=format:'- %s (%h)' --grep='^perf' 2>/dev/null || true)"

  if [[ -n "$FEATS" ]]; then
    echo "### Features"
    echo "$FEATS"
    echo ""
  fi
  if [[ -n "$FIXES" ]]; then
    echo "### Bug Fixes"
    echo "$FIXES"
    echo ""
  fi
  if [[ -n "$PERFS" ]]; then
    echo "### Performance"
    echo "$PERFS"
    echo ""
  fi

  echo "### Installation & Auto-Updates"
  echo "- Download the \`.dmg\` or \`.zip\` asset below and drag **Gramgram.app** to \`/Applications\`."
  echo "- Automatic updates are delivered via **Sparkle 2** (\`appcast.xml\`)."
} > "$OUT_FILE"

echo "Generated release notes at ${OUT_FILE}"
