# bashQuestion

Interactive multiple-choice prompts for bash (>= 4.2), in the style of Claude Code menus:
arrow-key navigation, mouse hover and click, multi-select, plain-text fallback.

![demo](docs/demo.gif)

```bash
source question.sh

if ask "Continue?"; then echo yes; fi          # Yes / No by default

ask -d 2 "Pick a color:" Red Green Blue
echo "$? $ASK_INDEX $ASK_REPLY"                # 1 1 Green

fruit=$(ask "Fruit?" Apple Banana Cherry)      # label on stdout when captured

ask -m -d Bash "Shells?" Bash Zsh Fish         # multi-select
printf '%s\n' "${ASK_REPLIES[@]}"
```

## Usage

```
ask [-m] [-M] [-d DEFAULT]... "Question?" [choice...]
```

| Option | Effect |
| --- | --- |
| `-m` | Multi-select (checkboxes) |
| `-M` | Disable mouse |
| `-d DEFAULT` | Default choice: 1-based number or label. Repeatable with `-m` |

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
- `1`-`9`: select directly (toggle in multi mode)
- `Enter`: confirm; `Space`: toggle (multi) or confirm
- `Esc`, `Ctrl-C`: cancel
- Mouse: hover highlights, click confirms (toggles in multi mode), wheel moves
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
