#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

APP_NAME="${APP_NAME:-Cormac}"
PROJECT="${PROJECT:-Cormac.xcodeproj}"
SCHEME="${SCHEME:-Cormac}"
CONFIGURATION="${CONFIGURATION:-Release}"
BUILD_ROOT="${BUILD_ROOT:-${ROOT_DIR}/Build}"
ARCHIVE_PATH="${ARCHIVE_PATH:-${BUILD_ROOT}/${APP_NAME}.xcarchive}"
RELEASE_DIR="${RELEASE_DIR:-${BUILD_ROOT}/Release}"
ENTITLEMENTS="${ENTITLEMENTS:-${ROOT_DIR}/App/Cormac.entitlements}"

TAG=""
TITLE=""
NOTES_FILE=""
REPO=""
DRAFT="${DRAFT:-0}"
PRERELEASE="${PRERELEASE:-0}"
SKIP_GHOSTTYKIT="${SKIP_GHOSTTYKIT:-0}"
SKIP_CODESIGN="${SKIP_CODESIGN:-0}"
SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"
SKIP_UPLOAD="${SKIP_UPLOAD:-0}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:-}"
DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-}"
CODE_SIGN_STYLE="${CODE_SIGN_STYLE:-}"
ARCHIVE_SIGNING_IDENTITY="${ARCHIVE_SIGNING_IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
ALLOW_PROVISIONING_UPDATES="${ALLOW_PROVISIONING_UPDATES:-0}"

usage() {
  cat <<EOF
Usage:
  Scripts/release-github.sh <tag> [options]

Builds a release archive, extracts Cormac.app, signs it, optionally notarizes
and staples it, zips the final app, and uploads it to a GitHub release.

Options:
  --tag <tag>              Release tag. May also be the first positional arg.
  --title <title>          GitHub release title. Defaults to the tag.
  --notes <file>           Release notes file. Defaults to GitHub generated notes.
  --repo <owner/repo>      GitHub repo for gh, if the current remote is not enough.
  --draft                  Create a draft release when the release does not exist.
  --prerelease             Mark a newly created release as a prerelease.
  --skip-ghosttykit        Do not rebuild Vendor/ghostty/macos/GhosttyKit.xcframework.
  --skip-codesign          Do not force re-sign the extracted app.
  --skip-notarize          Do not submit to Apple notary service or staple.
  --skip-upload            Stop after producing the zip.
  -h, --help               Show this help.

Environment:
  SIGNING_IDENTITY         Developer ID Application identity. If unset, the
                           first Keychain "Developer ID Application" identity
                           is used for the final signing pass.
  DEVELOPMENT_TEAM         Apple Developer Team ID for xcodebuild. If unset,
                           inferred from SIGNING_IDENTITY when possible.
  CODE_SIGN_STYLE          Optional xcodebuild archive override.
  ARCHIVE_SIGNING_IDENTITY Optional xcodebuild archive identity override.
                           Usually leave unset; the app is re-signed after
                           archive extraction.
  ALLOW_PROVISIONING_UPDATES
                           Set to 1 to pass -allowProvisioningUpdates.
  NOTARY_PROFILE           notarytool keychain profile name. Required unless
                           --skip-notarize is used.
  BUILD_ROOT               Defaults to Build.
  ARCHIVE_PATH             Defaults to Build/Cormac.xcarchive.
  RELEASE_DIR              Defaults to Build/Release.

Examples:
  NOTARY_PROFILE=cormac-notary Scripts/release-github.sh v0.1.0 --draft
  SIGNING_IDENTITY="Developer ID Application: Example, Inc. (TEAMID)" \\
    NOTARY_PROFILE=cormac-notary Scripts/release-github.sh v0.1.0
EOF
}

fail() {
  echo "error: $*" >&2
  exit 1
}

log() {
  echo "==> $*"
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "'$1' is required but was not found in PATH"
}

require_value_arg() {
  local option="$1"
  local value="${2:-}"
  [[ -n "$value" ]] || fail "$option requires a value"
}

while (($#)); do
  case "$1" in
    --tag)
      require_value_arg "$1" "${2:-}"
      TAG="$2"
      shift 2
      ;;
    --title)
      require_value_arg "$1" "${2:-}"
      TITLE="$2"
      shift 2
      ;;
    --notes)
      require_value_arg "$1" "${2:-}"
      NOTES_FILE="$2"
      shift 2
      ;;
    --repo)
      require_value_arg "$1" "${2:-}"
      REPO="$2"
      shift 2
      ;;
    --draft)
      DRAFT=1
      shift
      ;;
    --prerelease)
      PRERELEASE=1
      shift
      ;;
    --skip-ghosttykit)
      SKIP_GHOSTTYKIT=1
      shift
      ;;
    --skip-codesign)
      SKIP_CODESIGN=1
      shift
      ;;
    --skip-notarize)
      SKIP_NOTARIZE=1
      shift
      ;;
    --skip-upload)
      SKIP_UPLOAD=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --*)
      fail "unknown option: $1"
      ;;
    *)
      if [[ -z "$TAG" ]]; then
        TAG="$1"
        shift
      else
        fail "unexpected argument: $1"
      fi
      ;;
  esac
done

[[ -n "$TAG" ]] || {
  usage
  exit 2
}
TITLE="${TITLE:-$TAG}"

require_command git
require_command xcodebuild
require_command xcrun
require_command ditto
require_command codesign
require_command security
if [[ "$SKIP_NOTARIZE" != "1" ]]; then
  require_command spctl
fi
if [[ "$SKIP_UPLOAD" != "1" ]]; then
  require_command gh
fi

if [[ "$SKIP_CODESIGN" == "1" && "$SKIP_NOTARIZE" != "1" ]]; then
  fail "--skip-codesign requires --skip-notarize"
fi

if [[ -n "$NOTES_FILE" && ! -f "$NOTES_FILE" ]]; then
  fail "release notes file not found: $NOTES_FILE"
fi

find_signing_identity() {
  /usr/bin/security find-identity -v -p codesigning 2>/dev/null \
    | /usr/bin/awk -F '"' '/Developer ID Application/ { print $2; exit }'
}

team_id_from_identity() {
  local identity="$1"
  if [[ "$identity" =~ \(([A-Z0-9]{10})\)$ ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
}

if [[ "$SKIP_CODESIGN" != "1" && -z "$SIGNING_IDENTITY" ]]; then
  SIGNING_IDENTITY="$(find_signing_identity)"
fi

if [[ "$SKIP_CODESIGN" != "1" && -z "$SIGNING_IDENTITY" ]]; then
  fail "no Developer ID Application signing identity found. Set SIGNING_IDENTITY or use --skip-codesign --skip-notarize."
fi

if [[ -z "$DEVELOPMENT_TEAM" && -n "$SIGNING_IDENTITY" ]]; then
  DEVELOPMENT_TEAM="$(team_id_from_identity "$SIGNING_IDENTITY")"
fi

if [[ "$SKIP_NOTARIZE" != "1" && -z "$NOTARY_PROFILE" ]]; then
  fail "NOTARY_PROFILE is required for notarization. Set it to a notarytool keychain profile name, or use --skip-notarize."
fi

if [[ ! -d "${ROOT_DIR}/${PROJECT}" ]]; then
  fail "Xcode project not found: ${ROOT_DIR}/${PROJECT}"
fi

if [[ "$SKIP_GHOSTTYKIT" != "1" ]]; then
  log "Building GhosttyKit"
  "${ROOT_DIR}/Scripts/build-ghosttykit.sh"
else
  log "Skipping GhosttyKit rebuild"
fi

log "Preparing release directory"
rm -rf "$RELEASE_DIR"
mkdir -p "$RELEASE_DIR"

log "Archiving ${SCHEME}"
rm -rf "$ARCHIVE_PATH"
if [[ -n "$DEVELOPMENT_TEAM" ]]; then
  log "Using Xcode development team ${DEVELOPMENT_TEAM}"
else
  log "No DEVELOPMENT_TEAM set for Xcode archive"
fi
archive_args=(
  -project "${ROOT_DIR}/${PROJECT}"
  -scheme "$SCHEME"
  -configuration "$CONFIGURATION"
  -destination "generic/platform=macOS"
  -archivePath "$ARCHIVE_PATH"
  archive
)
if [[ "$ALLOW_PROVISIONING_UPDATES" == "1" ]]; then
  archive_args=(-allowProvisioningUpdates "${archive_args[@]}")
fi
if [[ -n "$DEVELOPMENT_TEAM" ]]; then
  archive_args+=("DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM}")
fi
if [[ -n "$CODE_SIGN_STYLE" ]]; then
  archive_args+=("CODE_SIGN_STYLE=${CODE_SIGN_STYLE}")
fi
if [[ -n "$ARCHIVE_SIGNING_IDENTITY" ]]; then
  archive_args+=("CODE_SIGN_IDENTITY=${ARCHIVE_SIGNING_IDENTITY}")
fi
xcodebuild "${archive_args[@]}"

ARCHIVE_APP="${ARCHIVE_PATH}/Products/Applications/${APP_NAME}.app"
[[ -d "$ARCHIVE_APP" ]] || fail "archived app not found at $ARCHIVE_APP"

EXTRACTED_APP="${RELEASE_DIR}/${APP_NAME}.app"
log "Extracting app from archive"
rm -rf "$EXTRACTED_APP"
ditto "$ARCHIVE_APP" "$EXTRACTED_APP"

sign_item() {
  local path="$1"
  [[ -e "$path" ]] || return 0
  /usr/bin/codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$path"
}

if [[ "$SKIP_CODESIGN" != "1" ]]; then
  log "Signing extracted app with ${SIGNING_IDENTITY}"

  if [[ -d "${EXTRACTED_APP}/Contents/Frameworks" ]]; then
    while IFS= read -r item; do
      sign_item "$item"
    done < <(find "${EXTRACTED_APP}/Contents/Frameworks" -depth \( -name "*.framework" -o -name "*.dylib" \) -print)
  fi

  sign_item "${EXTRACTED_APP}/Contents/MacOS/CormacAgentHook"

  /usr/bin/codesign \
    --force \
    --options runtime \
    --timestamp \
    --entitlements "$ENTITLEMENTS" \
    --sign "$SIGNING_IDENTITY" \
    "$EXTRACTED_APP"

  log "Verifying signature"
  /usr/bin/codesign --verify --deep --strict --verbose=2 "$EXTRACTED_APP"
fi

SAFE_TAG="${TAG//\//-}"
NOTARY_ZIP="${RELEASE_DIR}/${APP_NAME}-${SAFE_TAG}-notary.zip"
FINAL_ZIP="${RELEASE_DIR}/${APP_NAME}-${SAFE_TAG}.zip"

if [[ "$SKIP_NOTARIZE" != "1" ]]; then
  log "Creating notarization zip"
  rm -f "$NOTARY_ZIP"
  ditto -c -k --keepParent "$EXTRACTED_APP" "$NOTARY_ZIP"

  log "Submitting to Apple notary service"
  xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait

  log "Stapling notarization ticket"
  xcrun stapler staple "$EXTRACTED_APP"
  xcrun stapler validate "$EXTRACTED_APP"

  log "Assessing notarized app"
  spctl --assess --type execute --verbose=4 "$EXTRACTED_APP"
else
  log "Skipping notarization"
fi

log "Creating final zip"
rm -f "$FINAL_ZIP"
ditto -c -k --keepParent "$EXTRACTED_APP" "$FINAL_ZIP"

if [[ "$SKIP_UPLOAD" == "1" ]]; then
  log "Skipping GitHub upload"
  echo "Created ${FINAL_ZIP}"
  exit 0
fi

gh_args=()
if [[ -n "$REPO" ]]; then
  gh_args+=(-R "$REPO")
fi

log "Uploading ${FINAL_ZIP} to GitHub release ${TAG}"
if gh "${gh_args[@]}" release view "$TAG" >/dev/null 2>&1; then
  gh "${gh_args[@]}" release upload "$TAG" "$FINAL_ZIP" --clobber
else
  create_args=(release create "$TAG" "$FINAL_ZIP" --title "$TITLE")
  if [[ "$DRAFT" == "1" ]]; then
    create_args+=(--draft)
  fi
  if [[ "$PRERELEASE" == "1" ]]; then
    create_args+=(--prerelease)
  fi
  if [[ -n "$NOTES_FILE" ]]; then
    create_args+=(--notes-file "$NOTES_FILE")
  else
    create_args+=(--generate-notes)
  fi
  gh "${gh_args[@]}" "${create_args[@]}"
fi

echo "Created and uploaded ${FINAL_ZIP}"
