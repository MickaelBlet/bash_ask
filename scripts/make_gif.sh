#!/usr/bin/env bash
# Record examples/demo.sh with scripted keystrokes and render docs/demo.gif.
#
#   bash scripts/make_gif.sh
#
# Requires: python3, agg (cargo install agg)
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

readonly COLUMNS_COUNT=72
readonly ROWS_COUNT=14
readonly CAST_FILE="docs/demo.cast"
readonly GIF_FILE="docs/demo.gif"

missing=0
for tool in python3 agg; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
        echo "missing tool: ${tool}" >&2
        missing=1
    fi
done
if [[ ${missing} -ne 0 ]]; then
    echo "install agg with: cargo install agg" >&2
    exit 1
fi

mkdir -p docs

python3 scripts/record_cast.py "${CAST_FILE}" "${COLUMNS_COUNT}" "${ROWS_COUNT}"

agg --theme monokai --font-size 16 --idle-time-limit 1.5 --last-frame-duration 4 \
    "${CAST_FILE}" "${GIF_FILE}"

rm -f "${CAST_FILE}"

echo "wrote ${GIF_FILE}"
