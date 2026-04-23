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

REQUIRED_ZIG="0.15.2"
ZIG_VERSION=$("$ZIG_BIN" version 2>/dev/null || true)
if [[ -z "$ZIG_VERSION" ]] || \
   [[ "$(printf '%s\n%s\n' "$REQUIRED_ZIG" "$ZIG_VERSION" | sort -V | head -1)" != "$REQUIRED_ZIG" ]]; then
  cat >&2 <<EOF
Error: zig at '$ZIG_BIN' is missing, broken, or older than $REQUIRED_ZIG.
       Detected version: ${ZIG_VERSION:-<failed to run>}

Ghostty requires Zig >= $REQUIRED_ZIG. The stock Homebrew 'zig' keg is often
too old (0.11.0) and can also abort on startup with a libz3 dylib load
error ("Library not loaded: libz3.4.12.dylib") after a z3 upgrade.

Fix:
    brew install zig@0.15

(or set ZIG_BIN to a zig >= $REQUIRED_ZIG before running this script)
EOF
  exit 1
fi

if ! xcrun -sdk macosx metal --version >/dev/null 2>&1; then
  cat >&2 <<EOF
Error: Xcode's Metal Toolchain is not installed.
       Ghostty's shaders cannot be compiled without it; the zig build will
       fail with "cannot execute tool 'metal' due to missing Metal Toolchain".

Fix:
    xcodebuild -downloadComponent MetalToolchain
EOF
  exit 1
fi

cd "$GHOSTTY_DIR"
"$ZIG_BIN" build -Demit-xcframework=true -Demit-macos-app=false -Dxcframework-target=native -Doptimize=ReleaseFast
