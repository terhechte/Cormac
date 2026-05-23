#!/bin/zsh

# Builds Cormac's mlx.metallib from the kernels shipped inside the
# mlx-swift checkout, then drops it where the running app expects it.
#
# Two callers, two environments:
#
#   1. Swift Package Manager / make-app-bundle.sh
#      - Invokes us with `$1 = configuration` (debug/release).
#      - We resolve checkouts via `swift build --show-bin-path` and
#        write `${BIN_DIR}/mlx.metallib` (matches the SPM convention).
#
#   2. Xcode build phase (Cormac target)
#      - BUILD_DIR / BUILT_PRODUCTS_DIR / UNLOCALIZED_RESOURCES_FOLDER_PATH
#        are set. Xcode normal builds and archive builds place BUILD_DIR at
#        different depths, so we walk upward until we find
#        SourcePackages/checkouts.
#      - We write the metallib into the .app's Resources/ only —
#        anything inside Contents/MacOS/ has to be a signed Mach-O,
#        and codesign rejects an unsigned metallib there. Resources/
#        is what MLX's `MTLDevice.makeDefaultLibrary()` probes anyway.

set -euo pipefail

SCRIPT_DIR=${0:A:h}
ROOT_DIR=${SCRIPT_DIR:h}

find_xcode_checkouts_dir() {
  local dir="${1:A}"

  while [[ "${dir}" != "/" ]]; do
    local candidate="${dir}/SourcePackages/checkouts"
    if [[ -d "${candidate}/mlx-swift" ]]; then
      echo "${candidate}"
      return 0
    fi
    dir="${dir:h}"
  done

  return 1
}

if [[ -n "${BUILD_DIR:-}" ]]; then
  # Inside an Xcode build phase.
  if ! CHECKOUTS_DIR=$(find_xcode_checkouts_dir "${BUILD_DIR}"); then
    echo "Unable to locate Xcode SourcePackages/checkouts from BUILD_DIR=${BUILD_DIR}" >&2
    exit 1
  fi
else
  CONFIGURATION=${1:-debug}
  BIN_DIR=$(swift build --configuration "${CONFIGURATION}" --show-bin-path --package-path "${ROOT_DIR}")
  CHECKOUTS_DIR="${ROOT_DIR}/.build/checkouts"
fi

KERNELS_DIR="${CHECKOUTS_DIR}/mlx-swift/Source/Cmlx/mlx/mlx/backend/metal/kernels"
SOURCE_ROOT="${CHECKOUTS_DIR}/mlx-swift/Source/Cmlx/mlx"

if [[ ! -d "${KERNELS_DIR}" ]]; then
  echo "MLX Metal kernels not found at ${KERNELS_DIR}" >&2
  echo "Run 'swift build' (or let Xcode resolve packages) once before " \
       "calling this script so the mlx-swift checkout is populated." >&2
  exit 1
fi

# Output destinations.
out_paths=()
if [[ -n "${BUILT_PRODUCTS_DIR:-}" && -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]]; then
  out_paths+=("${BUILT_PRODUCTS_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/mlx.metallib")
fi
if (( ${#out_paths[@]} == 0 )); then
  # SwiftPM / make-app-bundle.sh path. The bundler script copies the
  # output into the .app afterwards.
  out_paths=("${BIN_DIR}/mlx.metallib")
fi

# Skip the (slow) rebuild when every output is already newer than every
# kernel. Xcode runs build phases on every incremental build, and a
# from-scratch metallib compile takes ~30s.
needs_rebuild=0
for out in "${out_paths[@]}"; do
  if [[ ! -f "${out}" ]]; then
    needs_rebuild=1
    break
  fi
  if [[ -n $(find "${KERNELS_DIR}" -name '*.metal' -newer "${out}" -print -quit) ]]; then
    needs_rebuild=1
    break
  fi
done

if (( needs_rebuild == 0 )); then
  echo "mlx.metallib up-to-date"
  exit 0
fi

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/cormac-mlx-metal.XXXXXX")
cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

airs=()
while IFS= read -r source; do
  rel="${source#${KERNELS_DIR}/}"
  case "${rel}" in
    *"_nax"*|fence.metal|steel/conv/kernels/steel_conv_3d.metal)
      continue
      ;;
  esac

  air="${TMP_DIR}/${rel//\//_}.air"
  xcrun -sdk macosx metal \
    -x metal \
    -Wall \
    -Wextra \
    -fno-fast-math \
    -Wno-c++17-extensions \
    -Wno-c++20-extensions \
    -mmacosx-version-min=14.0 \
    -c "${source}" \
    -I"${SOURCE_ROOT}" \
    -o "${air}"
  airs+=("${air}")
done < <(find "${KERNELS_DIR}" -name '*.metal' | sort)

primary="${out_paths[1]}"
mkdir -p "$(dirname "${primary}")"
xcrun -sdk macosx metallib "${airs[@]}" -o "${primary}"

# Mirror to the other destinations (Xcode wants the file in two places
# inside the .app).
for ((i = 2; i <= ${#out_paths[@]}; i++)); do
  dst="${out_paths[i]}"
  mkdir -p "$(dirname "${dst}")"
  cp "${primary}" "${dst}"
done

for out in "${out_paths[@]}"; do
  echo "Created ${out}"
done
