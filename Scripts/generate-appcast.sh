#!/usr/bin/env bash
set -euo pipefail

# Usage: ./Scripts/generate-appcast.sh <version> <build> <archive-path> <output-xml> [repo]
VERSION="${1:?Usage: generate-appcast.sh <version> <build> <archive-path> <output-xml> [repo]}"
BUILD_NUM="${2:?Missing build number}"
ARCHIVE_PATH="${3:?Missing archive path}"
OUTPUT_XML="${4:-appcast.xml}"
REPO="${5:-williamcachamwri/Gramgram}"

ARCHIVE_NAME="$(basename "$ARCHIVE_PATH")"
ARCHIVE_SIZE="$(stat -f%z "$ARCHIVE_PATH")"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
DOWNLOAD_URL="https://github.com/${REPO}/releases/download/v${VERSION}/${ARCHIVE_NAME}"

ED_SIG_ATTR=""
if [[ -n "${SPARKLE_EDDSA_PRIVATE_KEY:-}" ]]; then
  ED_SIG="$(swift Scripts/sign-eddsa.swift "$ARCHIVE_PATH")"
  ED_SIG_ATTR=" sparkle:edSignature=\"${ED_SIG}\""
fi

mkdir -p "$(dirname "$OUTPUT_XML")"

cat > "$OUTPUT_XML" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Gramgram Updates</title>
    <link>https://github.com/${REPO}/releases</link>
    <description>Official Sparkle 2 update feed for Gramgram for macOS.</description>
    <language>en</language>
    <item>
      <title>Gramgram ${VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <sparkle:version>${BUILD_NUM}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <link>https://github.com/${REPO}/releases/tag/v${VERSION}</link>
      <enclosure url="${DOWNLOAD_URL}" length="${ARCHIVE_SIZE}" type="application/octet-stream"${ED_SIG_ATTR} />
    </item>
  </channel>
</rss>
XML

echo "Generated Sparkle appcast at ${OUTPUT_XML} for v${VERSION} (${BUILD_NUM})"
