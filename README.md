# bash_ask

Interactive multiple-choice prompts for bash (>= 4.2), in the style of Claude Code menus:
arrow-key navigation, mouse hover and click, multi-select, plain-text fallback.

<p align="center">
  <img src="docs/demo.gif" >
</p>

```bash
source ask.sh

if ask "Continue?"; then echo yes; fi          # Yes / No by default

ask -d 2 "Pick a color:" Red Green Blue
echo "$? $ASK_INDEX $ASK_REPLY"                # 1 1 Green

fruit=$(ask "Fruit?" Apple Banana Cherry)      # label on stdout when captured

ask -m -d Bash "Shells?" Bash Zsh Fish         # multi-select
printf '%s\n' "${ASK_REPLIES[@]}"
```

## Usage

```
ask [OPTION]... "Question?" [choice...]
```

| Option | Effect |
| --- | --- |
| `-m`, `--multi` | Multi-select (checkboxes) |
| `-M`, `--no-mouse` | Disable mouse |
| `-c COLS`, `--columns COLS` | Multi-column layout: number of visible columns |
| `-r ROWS`, `--rows ROWS` | Multi-column layout: max rows per column |
| `-C`, `--compact` | Compact columns: each column as wide as its longest label |
| `-d DEFAULT`, `--default DEFAULT` | Default choice: 1-based number or label. Repeatable with `-m` |
| `--` | End of options |

Short options can be bundled (`-mC`) and take their value attached or separate (`-c3`, `-c 3`). Long options take it as `--name=VALUE` or `--name VALUE`, and may be abbreviated to a unique prefix (`--col 3`). `--` is never taken as an option value.

On a usage error, `ask` prints the usage line then the error on stderr and returns 254:

```
usage: ask [-m] [-M] [-c COLS] [-r ROWS] [-C] [-d DEFAULT]... "Question?" [choice...]
ask: ambiguous option: '--co' could match: --columns --compact
```

### Multi-column

Items fill columns top to bottom, then left to right.

- `-c COLS` only: rows = ceil(n / COLS)
- `-r ROWS` only: as many columns as needed, all shown
- both: `COLS` columns visible, extra columns scroll horizontally
- `-C`: columns shrink to their longest label instead of sharing the terminal width equally

Rows are capped by the terminal height (extra columns scroll). Non-interactive fallback stays a single list.

```bash
ask -c 3 "Letter?" {a..z}
ask -m -r 5 -c 2 "Letters?" {a..z}
ask -C -r 4 "Month?" January February March April May June July
```

## Results

| | |
| --- | --- |
| `$?` | Chosen index (0-based); `0` in multi mode; `255` cancelled; `254` usage error |
| `ASK_INDEX` | Chosen index (single mode) |
| `ASK_REPLY` | Chosen label (multi mode: `a, b`) |
| `ASK_INDEXES` / `ASK_REPLIES` | Checked indexes / labels (multi mode) |
| stdout | Label(s), one per line, only when stdout is not a terminal |

Under `set -e`, use `if ask ...` or `ask ... || true`: any choice other than the first returns non-zero.

## Keys and mouse

- `↑`/`↓`, `k`/`j`, `Home`/`End`, `PgUp`/`PgDn`: move
- `←`/`→`, `h`/`l`: previous / next column (multi-column)
- `1`-`9`: select directly (toggle in multi mode)
- `Enter`: confirm; `Space`: toggle (multi) or confirm
- `Esc`, `Ctrl-C`: cancel
- Mouse: hover highlights (gray background when the terminal has colors), click confirms (toggles in multi mode), wheel moves
- Multi mode: a clickable `[ Confirm ]` button under the list validates the selection

Long lists scroll inside the terminal height. Once confirmed, the menu is replaced by a one-line summary.

## Non-interactive fallback

When stdin or stderr is not a terminal, `ask` shows a numbered list and reads a line:
a number, a label, `y`/`n` (yes/no questions), or `1,3` (multi). An empty line or EOF keeps the default.

```bash
printf '2\n\n\n1,3\n5\n' | ./examples/demo.sh
```

## Environment

- `NO_COLOR`: disable colors
- `ASK_HINT`: replace the footer hint text
- `ASK_CONFIRM`: label of the multi-select confirm button (default `Confirm`)

## Regenerating the GIF

Requires `python3` and [agg](https://github.com/asciinema/agg).

```bash
bash scripts/make_gif.sh       # plays examples/demo.sh with scripted keys into docs/demo.gif
```

## Compatibility

Bash 4.2 and later (tested on 4.2 and 5.1), including scripts using `set -euo pipefail`.

## License

[MIT](LICENSE)
