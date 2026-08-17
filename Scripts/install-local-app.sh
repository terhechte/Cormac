#!/bin/zsh

set -euo pipefail

ROOT_DIR=${0:A:h:h}
CONFIGURATION=debug
LIVE=0

usage() {
  cat <<'USAGE'
Usage: Scripts/install-local-app.sh [debug|release] --live

Builds Cormac, signs it with the local Apple Development identity, installs it
in ~/Applications, and opens it. Run without --live to preview the action.
USAGE
}

for argument in "$@"; do
  case "$argument" in
  debug|release)
    CONFIGURATION="$argument"
    ;;
  --live)
    LIVE=1
    ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
  esac
done

APP_SOURCE="${ROOT_DIR}/Build/Cormac.app"
APP_DESTINATION="${CORMAC_APP_DESTINATION:-${HOME}/Applications/Cormac.app}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:-$(/usr/bin/security find-identity -v -p codesigning 2>/dev/null | /usr/bin/awk -F '"' '/Apple Development: Carl Kibler/ { print $2; exit }')}"

if [[ -z "$SIGNING_IDENTITY" ]]; then
  echo "No Apple Development identity for Carl Kibler is available. Set SIGNING_IDENTITY to use another identity." >&2
  exit 1
fi

if (( LIVE == 0 )); then
  echo "Dry run: would build ${CONFIGURATION}, sign with ${SIGNING_IDENTITY}, install at ${APP_DESTINATION}, and open it."
  exit 0
fi

"${ROOT_DIR}/Scripts/make-app-bundle.sh" "$CONFIGURATION"

# The identifier and signing team are stable across local rebuilds, so macOS
# retains permissions granted to the installed app.
/usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime "${APP_SOURCE}/Contents/MacOS/CormacAgentHook"
/usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime --entitlements "${ROOT_DIR}/App/Cormac.entitlements" "$APP_SOURCE"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_SOURCE"

/bin/mkdir -p "${APP_DESTINATION:h}"
/bin/rm -rf "$APP_DESTINATION"
/usr/bin/ditto "$APP_SOURCE" "$APP_DESTINATION"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_DESTINATION"
/usr/bin/open -n "$APP_DESTINATION"
