#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v xcodegen >/dev/null 2>&1; then
  cat >&2 <<'EOF'
Error: xcodegen is not installed.

Install via Homebrew:
    brew install xcodegen
EOF
  exit 1
fi

xcodegen generate
echo "Regenerated Cormac.xcodeproj"
