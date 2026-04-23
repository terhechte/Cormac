#!/bin/zsh

set -euo pipefail

SCRIPT_DIR=${0:A:h}
ROOT_DIR=${SCRIPT_DIR:h}
CONFIGURATION=${1:-debug}
APP_DIR="${ROOT_DIR}/Build/Cormac.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

swift build --configuration "${CONFIGURATION}" --package-path "${ROOT_DIR}"
BIN_DIR=$(swift build --configuration "${CONFIGURATION}" --show-bin-path --package-path "${ROOT_DIR}")
EXECUTABLE_PATH="${BIN_DIR}/Cormac"

if [[ ! -x "${EXECUTABLE_PATH}" ]]; then
  echo "Expected executable at ${EXECUTABLE_PATH}" >&2
  exit 1
fi

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${EXECUTABLE_PATH}" "${MACOS_DIR}/Cormac"
cp -R "${ROOT_DIR}/Vendor/ghostty/zig-out/share/terminfo" "${RESOURCES_DIR}/terminfo"
cp -R "${ROOT_DIR}/Vendor/ghostty/zig-out/share/ghostty" "${RESOURCES_DIR}/ghostty"

# SPM's `Bundle.module` looks for `Cormac_Cormac.bundle` next to the binary.
# Copy it alongside the executable inside MacOS/ so `Bundle.module` resolves
# at runtime (bundled app) and the Inconsolata UI font registers.
RESOURCE_BUNDLE="${BIN_DIR}/Cormac_Cormac.bundle"
if [[ -d "${RESOURCE_BUNDLE}" ]]; then
  cp -R "${RESOURCE_BUNDLE}" "${MACOS_DIR}/Cormac_Cormac.bundle"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>Cormac</string>
  <key>CFBundleIdentifier</key>
  <string>dev.terhechte.Cormac</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Cormac</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "Created ${APP_DIR}"
