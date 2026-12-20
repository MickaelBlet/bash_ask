#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# tests/test_versions.sh  –  Run tests/test_ask.sh under several Bash versions
#
#   bash tests/test_versions.sh           # all supported versions
#   bash tests/test_versions.sh 4.2 5.3   # only these versions
#
# Uses the official `bash:<version>` Docker images (pulled on first use).
# ------------------------------------------------------------------------------
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

DEFAULT_VERSIONS=(4.2 4.3 4.4 5.0 5.1 5.2 5.3)

usage() {
    sed -n '3,8p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    return 0
}

main() {
    local -a versions=()
    local version
    local failed=0

    while [[ ${#} -gt 0 ]]; do
        case "${1}" in
            -h|--help)
                usage
                return 0
                ;;
            -*)
                echo "unknown option: ${1}" >&2
                usage >&2
                return 2
                ;;
            *)
                versions+=("${1}")
                shift
                ;;
        esac
    done

    if [[ ${#versions[@]} -eq 0 ]]; then
        versions=("${DEFAULT_VERSIONS[@]}")
    fi
    if ! command -v docker > /dev/null; then
        echo "docker is required" >&2
        return 1
    fi

    for version in "${versions[@]}"; do
        if ! docker run --rm -v "${ROOT_DIR}:/w:ro" -w /w \
            "bash:${version}" bash tests/test_ask.sh; then
            echo "FAILED: bash ${version}" >&2
            failed=1
        fi
    done

    if [[ ${failed} -ne 0 ]]; then
        return 1
    fi
    return 0
}

main "${@}"
