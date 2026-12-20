#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# tests/test_ask.sh  –  Non-interactive tests for ask.sh (plain-text fallback)
#
#   bash tests/test_ask.sh
#
# Runs under `set -euo pipefail`; stdin is always a pipe, so `ask` uses the
# line-based prompt. Exits non-zero if any check fails.
# ------------------------------------------------------------------------------
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=SCRIPTDIR/../ask.sh
source "${ROOT_DIR}/ask.sh"

PASSED=0
FAILED=0

# Compare an actual value with the expected one.
#   Parameters:
#     $1 - Test name.
#     $2 - Expected value.
#     $3 - Actual value.
check() {
    if [[ "${2}" == "${3}" ]]; then
        PASSED=$(( PASSED + 1 ))
    else
        FAILED=$(( FAILED + 1 ))
        printf 'FAIL: %s\n  expected: %q\n  actual:   %q\n' "${1}" "${2}" "${3}" >&2
    fi
    return 0
}

# Run `ask` with the given input, in the current shell.
#   Parameters:
#     $1 - Text fed on stdin.
#     $@ - Arguments for `ask`.
#   Sets: STATUS, OUTPUT (stdout of ask), ERROR (last stderr line of ask).
run_ask() {
    local input="${1}"
    local output_file
    local error_file
    shift
    output_file="$(mktemp)"
    error_file="$(mktemp)"
    if ask "${@}" < <(printf '%s' "${input}") > "${output_file}" 2> "${error_file}"; then
        STATUS=0
    else
        STATUS=${?}
    fi
    OUTPUT="$(cat "${output_file}")"
    ERROR="$(tail -n 1 "${error_file}")"
    rm -f "${output_file}" "${error_file}"
    return 0
}

test_yes_no() {
    run_ask $'\n' "Continue?"
    check "yes/no default" "0 Yes" "${STATUS} ${OUTPUT}"
    run_ask $'n\n' "Continue?"
    check "yes/no n" "1 No" "${STATUS} ${OUTPUT}"
    run_ask $'oui\n' -d 2 "Continue?"
    check "yes/no oui" "0 Yes" "${STATUS} ${OUTPUT}"
    run_ask $'\n' -d no "Continue?"
    check "yes/no default label" "1 No" "${STATUS} ${OUTPUT}"
    return 0
}

test_single() {
    run_ask $'\n' -d 2 "Color?" Red Green Blue
    check "single default" "1 Green" "${STATUS} ${OUTPUT}"
    run_ask $'3\n' "Color?" Red Green Blue
    check "single number" "2 Blue" "${STATUS} ${OUTPUT}"
    run_ask $'red\n' "Color?" Red Green Blue
    check "single label" "0 Red" "${STATUS} ${OUTPUT}"
    run_ask $'09\n2\n' "Color?" Red Green Blue
    check "single invalid then valid" "1 Green" "${STATUS} ${OUTPUT}"
    run_ask $'02\n' "Color?" Red Green Blue
    check "single leading zero" "1 Green" "${STATUS} ${OUTPUT}"
    run_ask $'99999999999999999999\n1\n' "Color?" Red Green Blue
    check "single huge number" "0 Red" "${STATUS} ${OUTPUT}"
    run_ask '' "Color?" Red Green Blue
    check "single eof" "0 Red" "${STATUS} ${OUTPUT}"
    run_ask $'2\n' "Color?" Red Green Blue
    check "ASK_INDEX" "1" "${ASK_INDEX}"
    check "ASK_REPLY" "Green" "${ASK_REPLY}"
    return 0
}

test_multi() {
    run_ask $'1,3\n' -m "Shells?" Bash Zsh Fish
    check "multi status" "0" "${STATUS}"
    check "multi stdout" $'Bash\nFish' "${OUTPUT}"
    check "multi ASK_REPLY" "Bash, Fish" "${ASK_REPLY}"
    check "multi ASK_INDEXES" "0 2" "${ASK_INDEXES[*]}"
    run_ask $'\n' -m -d Zsh -d 3 "Shells?" Bash Zsh Fish
    check "multi defaults" "Zsh, Fish" "${ASK_REPLY}"
    run_ask $'\n' -m "Shells?" Bash Zsh Fish
    check "multi none" "0 " "${STATUS} ${ASK_REPLY}"
    check "multi none indexes" "0" "${#ASK_INDEXES[@]}"
    run_ask $'1 x\n2\n' -m "Shells?" Bash Zsh Fish
    check "multi invalid then valid" "Zsh" "${ASK_REPLY}"
    run_ask $'1\n' -mc2 -r 1 "Shells?" Bash Zsh Fish
    check "bundled flags" "Bash" "${ASK_REPLY}"
    run_ask $'2\n' -Cr 2 "Shells?" Bash Zsh Fish
    check "compact columns" "Zsh" "${ASK_REPLY}"
    return 0
}

test_long_options() {
    run_ask $'\n' --multi --default Zsh --default=3 "Shells?" Bash Zsh Fish
    check "long multi defaults" "Zsh, Fish" "${ASK_REPLY}"
    run_ask $'2\n' --no-mouse --compact --columns=2 --rows 1 "Shells?" Bash Zsh Fish
    check "long layout" "1 Zsh" "${STATUS} ${OUTPUT}"
    run_ask $'\n' --default= "Q?" "" A
    check "long empty value" "0 " "${STATUS} ${OUTPUT}"
    run_ask $'\n' --mul --def=2 "Shells?" Bash Zsh Fish
    check "long abbreviations" "Zsh" "${ASK_REPLY}"
    run_ask $'2\n' --row=1 --col 2 "Shells?" Bash Zsh Fish
    check "long abbreviated layout" "1 Zsh" "${STATUS} ${OUTPUT}"
    run_ask '' --co 2 "Q?"
    check "long ambiguous option" \
        "254 ask: ambiguous option: '--co' could match: --columns --compact" \
        "${STATUS} ${ERROR}"
    run_ask '' --bogus "Q?"
    check "long invalid option" "254 ask: invalid option -- '--bogus'" "${STATUS} ${ERROR}"
    run_ask '' --multi=1 "Q?"
    check "long unexpected argument" \
        "254 ask: option '--multi' doesn't take an argument" "${STATUS} ${ERROR}"
    run_ask '' --columns
    check "long missing argument" \
        "254 ask: option '--columns' requires an argument" "${STATUS} ${ERROR}"
    run_ask '' --default -- "Q?"
    check "long double dash value" \
        "254 ask: option '--default' requires an argument" "${STATUS} ${ERROR}"
    run_ask '' --rows=0 "Q?"
    check "long non-positive integer" \
        "254 ask: option '--rows' expects a positive integer" "${STATUS} ${ERROR}"
    return 0
}

test_usage() {
    run_ask '' -x "Q?"
    check "invalid option" "254 ask: invalid option -- '-x'" "${STATUS} ${ERROR}"
    run_ask '' -c
    check "missing argument" "254 ask: option '-c' requires an argument" "${STATUS} ${ERROR}"
    run_ask '' -d -- "Q?"
    check "double dash value" "254 ask: option '-d' requires an argument" "${STATUS} ${ERROR}"
    run_ask '' -c 0 "Q?"
    check "non-positive integer" \
        "254 ask: option '-c' expects a positive integer" "${STATUS} ${ERROR}"
    run_ask ''
    check "no question" "254 ask: missing question" "${STATUS} ${ERROR}"
    local -a many=()
    local i
    for (( i = 0; i < 255; i++ )); do
        many+=("item${i}")
    done
    run_ask '' "Q?" "${many[@]}"
    check "too many choices" "254 ask: too many choices (max 254)" "${STATUS} ${ERROR}"
    run_ask $'1\n' -- "-dash?" A B
    check "double dash" "0 A" "${STATUS} ${OUTPUT}"
    return 0
}

main() {
    test_yes_no
    test_single
    test_multi
    test_long_options
    test_usage
    printf 'bash %s: %d passed, %d failed\n' "${BASH_VERSION}" "${PASSED}" "${FAILED}"
    if [[ ${FAILED} -ne 0 ]]; then
        return 1
    fi
    return 0
}

main "${@}"
