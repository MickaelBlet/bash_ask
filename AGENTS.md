# AGENTS.md

This file provides guidance to AI coding agents working with code in this repository.

## Project

`bash_ask`: a single sourceable bash library (`ask.sh`) providing `ask`, an interactive multiple-choice prompt (arrow keys, mouse, multi-select, multi-column, plain-text fallback). Bash >= 4.2. No dependencies, no build step. User docs live in `README.md`; the header comment of `ask.sh` mirrors them and must stay in sync.

## Commands

```bash
shellcheck ask.sh examples/demo.sh scripts/make_gif.sh tests/*.sh   # must be clean
bash tests/test_ask.sh                                   # plain-mode tests
bash tests/test_versions.sh [VERSION...]                 # same tests in Docker bash:<v>, 4.2 → 5.3
./examples/demo.sh                                       # interactive TUI
printf '2\n\n\n1,3\n5\n' | ./examples/demo.sh            # non-interactive fallback path
bash scripts/make_gif.sh                                 # regenerate docs/demo.gif (needs python3, agg)
```

The TUI path has no automated test: drive it manually.

## Constraints

- Must run on Bash 4.2+: no namerefs (`local -n`, 4.3), no `EPOCHREALTIME`, no `${ cmd; }` (5.3).
- No `eval`. Saved traps are restored by `__ask_restore_traps`, which unquotes `trap -p` output.
- All code must be valid under `set -euo pipefail` (no unset-variable errors, no unguarded non-zero exits, no broken pipes). Note the `${arr[@]+"${arr[@]}"}` idiom for possibly empty arrays under bash 4.2 `set -u`.
- Use `[[ ... ]]` for all conditionals; never `[ ... ]`.
- Code must pass `shellcheck` with no warnings.
- Limit `(( ... ))` to `for` loops and arithmetic calculation only; do not use it for conditionals.
- Don't chain a bracket condition with `&&`/`||` operators (e.g. `[[ ... ]] && cmd`); use an `if` block instead.
- Prefer multi-line statements; don't use `;` to pack commands onto one line. The only exception is the inline condition keyword of `if`/`while`/`until`/`for` (e.g. `if ...; then`, `while ...; do`).
- Declare one variable per `local`; don't chain multiple declarations on one line (e.g. not `local a=1 b=2`).
- Prefer explicit, descriptive variable names over terse abbreviations (e.g. `column` not `col`). Loop counters may use `i`/`j`.
- Every function ends with explicit `return 0`; `${var}` braces.

## Architecture (ask.sh)

- **Globals**: only public `ASK_INDEX`, `ASK_REPLY`, `ASK_INDEXES`, `ASK_REPLIES`, and private assoc array `__ASK` (`raw`, `resized`, `interrupted`), which signal traps read since they may fire outside `ask`.
- **Dynamic scoping**: `ask` declares all state as locals (`items`, `count`, `cursor`, `checked`, `multi`, `grid`, `status`, `found`, ...). The `__ask_*` helpers read and set these caller-scope locals directly instead of taking args/returning values. Helper doc comments list what they set. Adding a helper means relying on this convention; adding state means declaring it `local` in `ask` or `__ask_tui`.
- **Mode selection**: `[[ -t 0 && -t 2 ]]` → `__ask_tui`, else `__ask_plain`. Menu goes to stderr, keys from stdin; stdout gets the label(s) only when not a terminal (so `x=$(ask ...)` works).
- **TUI flow** (`__ask_tui`): save traps → raw stty → `__ask_size` (cursor-position query `\e[6n`, no `stty size` subshell) → `__ask_reserve` (scroll space, save cursor `\e7`) → `__ask_locate` (menu top row `menu_top` for mouse mapping; disables mouse if terminal doesn't answer) → loop of `__ask_draw` (whole frame in one write) / `__ask_readkey` (polls with 0.2s timeout so INT/WINCH traps are noticed) + `__ask_mouse` (SGR mouse events) → `__ask_restore` + one-line summary → restore saved traps.
- **Return codes**: chosen 0-based index (single), 0 (multi), 255 cancelled, 254 usage error. Max 254 choices for that reason.

## GIF pipeline

`scripts/make_gif.sh` → `scripts/record_cast.py` runs `examples/demo.sh` in a pty, replays the timed `KEYS` list, writes an asciicast, then `agg` renders `docs/demo.gif`. `KEYS` is coupled to the exact sequence of prompts in `examples/demo.sh`: changing the demo requires updating `KEYS`.
