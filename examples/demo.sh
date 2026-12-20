#!/usr/bin/env bash
# Demo of ask.sh. Works interactively or with piped input:
#   ./examples/demo.sh
#   printf '2\n\n1,3\n' | ./examples/demo.sh
set -euo pipefail

# shellcheck source-path=SCRIPTDIR/..
# shellcheck source=ask.sh
source "$(dirname "${BASH_SOURCE[0]}")/../ask.sh"

# Yes / No (default). Index 0 = Yes, so `if ask ...` means "yes".
if ask "Continue?"; then
    echo "-> yes"
else
    echo "-> no (code ${?})"
fi

# Explicit choices with a default (status != 0 is not an error here).
ask -d 2 "Pick a color:" Red Green Blue || true
echo "-> index ${ASK_INDEX}, label '${ASK_REPLY}'"

# Capture the label via stdout.
fruit=$(ask "Favorite fruit?" Apple Banana Cherry) || true
echo "-> fruit: '${fruit}'"

# Multi-select with pre-checked items.
if ask -m -d Bash -d Zsh "Which shells do you use?" Bash Zsh Fish Dash Ksh; then
    echo "-> ${#ASK_REPLIES[@]} selected: ${ASK_REPLY}"
else
    echo "-> cancelled"
fi

# Long list (scrolls when taller than the terminal).
months=()
for (( month = 1; month <= 12; month++ )); do
    months+=("$(date -d "2026-${month}-01" +%B)")
done
ask "Month?" "${months[@]}" || true
echo "-> ${ASK_REPLY}"

# Multi-column: 3 columns, compact 3 columns, or at most 4 rows per column.
ask -c 3 "Month (3 columns)?" "${months[@]}" || true
echo "-> ${ASK_REPLY}"
ask -C -c 3 "Month (compact)?" "${months[@]}" || true
echo "-> ${ASK_REPLY}"
ask -m -r 4 "Months (4 rows max)?" "${months[@]}" || true
echo "-> ${ASK_REPLY}"