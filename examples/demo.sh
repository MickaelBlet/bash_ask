#!/usr/bin/env bash
# Demo of question.sh. Works interactively or with piped input:
#   ./examples/demo.sh
#   printf '2\n\n1,3\n' | ./examples/demo.sh
set -euo pipefail

# shellcheck source-path=SCRIPTDIR/..
# shellcheck source=question.sh
source "$(dirname "${BASH_SOURCE[0]}")/../question.sh"

# Yes / No (default). Index 0 = Yes, so `if ask ...` means "yes".
if ask "Continue?"; then
    echo "-> yes"
else
    echo "-> no (code $?)"
fi

# Explicit choices with a default (status != 0 is not an error here).
ask -d 2 "Pick a color:" Red Green Blue || true
echo "-> index $ASK_INDEX, label '$ASK_REPLY'"

# Capture the label via stdout.
fruit=$(ask "Favorite fruit?" Apple Banana Cherry) || true
echo "-> fruit: '$fruit'"

# Multi-select with pre-checked items.
if ask -m -d Bash -d Zsh "Which shells do you use?" Bash Zsh Fish Dash Ksh; then
    echo "-> ${#ASK_REPLIES[@]} selected: $ASK_REPLY"
else
    echo "-> cancelled"
fi

# Long list (scrolls when taller than the terminal).
mapfile -t months < <(for m in {1..12}; do date -d "2026-$m-01" +%B; done)
ask "Month?" "${months[@]}" || true
echo "-> $ASK_REPLY"
