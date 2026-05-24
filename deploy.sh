#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_NOTARY_PROFILE="my-signer"

usage() {
  cat <<EOF
Usage:
  ./deploy.sh <version> [release-github options]

Examples:
  ./deploy.sh 0.1.0
  ./deploy.sh v0.1.0 --skip-upload

Runs Scripts/release-github.sh with:
  NOTARY_PROFILE=${DEFAULT_NOTARY_PROFILE}
  tag v<version>
  --draft

Set NOTARY_PROFILE in the environment to override the default.
EOF
}

list_versions() {
  if ! command -v gh >/dev/null 2>&1; then
    echo "gh is not installed, so existing GitHub release versions cannot be listed." >&2
    usage
    return 1
  fi

  echo "Existing GitHub release versions:"
  if ! gh release list --limit 100 --json tagName --jq '.[] | .tagName | sub("^v"; "")'; then
    echo "Unable to list GitHub releases. Check gh auth status and repository remote." >&2
    return 1
  fi
}

if (($# == 0)); then
  list_versions
  exit $?
fi

case "$1" in
  -h|--help)
    usage
    exit 0
    ;;
  -*)
    echo "error: version must be the first argument" >&2
    usage
    exit 2
    ;;
esac

version="$1"
shift

if [[ -z "$version" ]]; then
  echo "error: version cannot be empty" >&2
  exit 2
fi

if [[ "$version" == v* ]]; then
  tag="$version"
else
  tag="v${version}"
fi

export NOTARY_PROFILE="${NOTARY_PROFILE:-$DEFAULT_NOTARY_PROFILE}"

exec "${ROOT_DIR}/Scripts/release-github.sh" "$tag" --draft "$@"
