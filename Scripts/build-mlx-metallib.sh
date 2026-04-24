#!/bin/zsh

set -euo pipefail

SCRIPT_DIR=${0:A:h}
ROOT_DIR=${SCRIPT_DIR:h}
CONFIGURATION=${1:-debug}

BIN_DIR=$(swift build --configuration "${CONFIGURATION}" --show-bin-path --package-path "${ROOT_DIR}")
KERNELS_DIR="${ROOT_DIR}/.build/checkouts/mlx-swift/Source/Cmlx/mlx/mlx/backend/metal/kernels"
SOURCE_ROOT="${ROOT_DIR}/.build/checkouts/mlx-swift/Source/Cmlx/mlx"
OUT="${BIN_DIR}/mlx.metallib"
TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/cormac-mlx-metal.XXXXXX")

cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

if [[ ! -d "${KERNELS_DIR}" ]]; then
  echo "MLX Metal kernels not found at ${KERNELS_DIR}" >&2
  exit 1
fi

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

xcrun -sdk macosx metallib "${airs[@]}" -o "${OUT}"
echo "Created ${OUT}"

