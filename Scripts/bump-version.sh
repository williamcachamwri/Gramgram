#!/usr/bin/env bash
set -euo pipefail

# Usage: ./Scripts/bump-version.sh <version> [build-number]
VERSION="${1:?Usage: bump-version.sh <version> [build-number]}"
BUILD_NUM="${2:-}"

if [[ -z "$BUILD_NUM" ]]; then
  IFS='.' read -r MAJ MIN PAT <<< "$VERSION"
  BUILD_NUM="$(printf "90%d%02d%02d" "${MAJ:-0}" "${MIN:-1}" "${PAT:-0}")"
fi

sed -i '' -E "s/GRAMGRAM_VERSION=\"\\$\\{GRAMGRAM_VERSION:-[0-9]+\\.[0-9]+\\.[0-9]+\\}\"/GRAMGRAM_VERSION=\"\${GRAMGRAM_VERSION:-${VERSION}}\"/" run-gramgram.sh
sed -i '' -E "s/GRAMGRAM_BUILD_NUMBER=\"\\$\\{GRAMGRAM_BUILD_NUMBER:-[0-9]+\\}\"/GRAMGRAM_BUILD_NUMBER=\"\${GRAMGRAM_BUILD_NUMBER:-${BUILD_NUM}}\"/" run-gramgram.sh
sed -i '' -E "s/\"CFBundleShortVersionString\": \"[0-9]+\\.[0-9]+\\.[0-9]+\"/\"CFBundleShortVersionString\": \"${VERSION}\"/" Project.swift
sed -i '' -E "s/\"CFBundleVersion\": \"[0-9]+\"/\"CFBundleVersion\": \"${BUILD_NUM}\"/" Project.swift
sed -i '' -E "s/\\?\\? \"[0-9]+\\.[0-9]+\\.[0-9]+\"/?? \"${VERSION}\"/" Sources/Gramgram/App/AboutGramgramWindow.swift

echo "Bumped Gramgram version to ${VERSION} (${BUILD_NUM})"
