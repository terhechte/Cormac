#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHOSTTY_DIR="$ROOT_DIR/Vendor/ghostty"

if [[ ! -d "$GHOSTTY_DIR" ]]; then
  echo "Ghostty checkout not found at $GHOSTTY_DIR" >&2
  exit 1
fi

if [[ -x /opt/homebrew/opt/zig@0.15/bin/zig ]]; then
  ZIG_BIN=/opt/homebrew/opt/zig@0.15/bin/zig
elif [[ -n "${ZIG_BIN:-}" ]]; then
  :
else
  ZIG_BIN=zig
fi

cd "$GHOSTTY_DIR"
"$ZIG_BIN" build -Demit-xcframework=true -Demit-macos-app=false -Dxcframework-target=native -Doptimize=ReleaseFast
