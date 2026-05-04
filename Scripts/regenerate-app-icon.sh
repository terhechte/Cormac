#!/usr/bin/env bash

# Regenerates every macOS AppIcon size from a single `icon.png` at the
# repo root. Writes the derived PNGs and a fresh Contents.json into
# App/Assets.xcassets/AppIcon.appiconset/.
#
# Usage:
#   Scripts/regenerate-app-icon.sh
#   Scripts/regenerate-app-icon.sh path/to/source.png   # override source

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE="${1:-$ROOT_DIR/icon.png}"
ICONSET_DIR="$ROOT_DIR/App/Assets.xcassets/AppIcon.appiconset"

if [[ ! -f "$SOURCE" ]]; then
  echo "Source image not found: $SOURCE" >&2
  echo "Place a 1024x1024 PNG at $ROOT_DIR/icon.png or pass a path." >&2
  exit 1
fi

if ! command -v sips >/dev/null 2>&1; then
  echo "sips not found — this script requires macOS." >&2
  exit 1
fi

read -r WIDTH HEIGHT < <(sips -g pixelWidth -g pixelHeight "$SOURCE" \
  | awk '/pixelWidth/  {w=$2} /pixelHeight/ {h=$2} END {print w, h}')

if [[ "$WIDTH" != "1024" || "$HEIGHT" != "1024" ]]; then
  echo "Warning: source is ${WIDTH}x${HEIGHT}, expected 1024x1024." >&2
  echo "         Continuing — sips will resample, but a 1024 master gives the cleanest results." >&2
fi

mkdir -p "$ICONSET_DIR"

# Master copy at 1024 (used for the 512@2x slot).
cp "$SOURCE" "$ICONSET_DIR/icon-cormac.png"

# Derived sizes. Each value here is reused across multiple slots in
# Contents.json (e.g. 32 covers both 16@2x and 32@1x).
for size in 16 32 64 128 256 512; do
  sips -z "$size" "$size" "$SOURCE" --out "$ICONSET_DIR/icon-cormac-${size}.png" >/dev/null
done

cat > "$ICONSET_DIR/Contents.json" <<'JSON'
{
  "images" : [
    {
      "filename" : "icon-cormac-16.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "16x16"
    },
    {
      "filename" : "icon-cormac-32.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "16x16"
    },
    {
      "filename" : "icon-cormac-32.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "32x32"
    },
    {
      "filename" : "icon-cormac-64.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "32x32"
    },
    {
      "filename" : "icon-cormac-128.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "128x128"
    },
    {
      "filename" : "icon-cormac-256.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "128x128"
    },
    {
      "filename" : "icon-cormac-256.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "256x256"
    },
    {
      "filename" : "icon-cormac-512.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "256x256"
    },
    {
      "filename" : "icon-cormac-512.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "512x512"
    },
    {
      "filename" : "icon-cormac.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "512x512"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

echo "Regenerated AppIcon set from $SOURCE"
echo "  -> $ICONSET_DIR"
