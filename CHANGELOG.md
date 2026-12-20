# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `ask`: interactive multiple-choice prompt for bash >= 4.2 (`ask.sh`), with a
  Yes / No menu when no choices are given.
- Keyboard navigation: arrows, `j`/`k`, `Home`/`End`, `PgUp`/`PgDn`, `1`-`9`
  direct selection, `Enter`/`Space` to confirm, `Esc`/`Ctrl-C` to cancel.
- Mouse support (hover with gray background, click, wheel); `-M` / `--no-mouse` disables it.
- Multi-select with `-m` / `--multi` and a clickable `[ Confirm ]` button.
- Default choice with `-d` / `--default`, as a 1-based number or a label,
  repeatable in multi mode.
- Multi-column layout with `-c` / `--columns`, `-r` / `--rows` and
  `-C` / `--compact`, with horizontal scrolling and `←`/`→`, `h`/`l` column
  navigation.
- Long options, as `--name VALUE` or `--name=VALUE`, abbreviable to a unique
  prefix.
- Usage errors print the usage line then `ask: MESSAGE` on stderr and return
  254; ambiguous long option abbreviations are reported.
- Results in `$?`, `ASK_INDEX`, `ASK_REPLY`, `ASK_INDEXES`, `ASK_REPLIES`, and
  on stdout when it is not a terminal.
- Plain line-based fallback when stdin or stderr is not a terminal.
- `NO_COLOR`, `ASK_HINT` and `ASK_CONFIRM` environment variables.
- Demo script (`examples/demo.sh`) and GIF pipeline (`scripts/make_gif.sh`).
- Plain-mode tests (`tests/test_ask.sh`) and Docker test matrix for bash 4.2
  to 5.3 (`tests/test_versions.sh`).
