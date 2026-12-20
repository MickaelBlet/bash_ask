#!/usr/bin/env bash
# bash_ask - interactive multiple-choice prompts for bash (>= 4.2).
#
#   source ask.sh
#   ask [OPTION]... "Question?" [choice...]
#
# Without choices, the menu offers "Yes" / "No".
#
# Options:
#   -m, --multi           multi-select (Space toggles, Enter or the
#                         clickable [ Confirm ] button confirms)
#   -M, --no-mouse        disable mouse support
#   -c, --columns COLS    multi-column layout: number of visible columns
#   -r, --rows ROWS       multi-column layout: max rows per column
#                         Items fill columns top to bottom, then left to
#                         right. With -c only, rows = ceil(n / COLS); with
#                         -r only, all columns are shown; with both, extra
#                         columns scroll horizontally. Rows are capped by
#                         the terminal height.
#   -C, --compact         compact columns (with -c/-r): each column is as
#                         wide as its longest label instead of an equal
#                         share of the terminal width
#   -d, --default DEFAULT default choice: 1-based number or exact label
#                         (repeatable with -m to pre-check several choices)
#   --                    end of options
#
# Short options can be bundled (-mC) and take their value attached or
# separate (-c3, -c 3); long options take it as --name=VALUE or
# --name VALUE, and may be abbreviated to a unique prefix (--col).
# `--` is never taken as an option value.
#
# Results:
#   return code   index of the chosen item (0-based) in single mode,
#                 0 in multi mode, 255 if cancelled, 254 on usage error
#                 (usage line, then "ask: MESSAGE", printed on stderr)
#   ASK_INDEX     chosen index (single mode, -1 if cancelled)
#   ASK_REPLY     chosen label (multi mode: labels joined with ", ")
#   ASK_INDEXES   array of checked indexes (multi mode)
#   ASK_REPLIES   array of checked labels (multi mode)
#   stdout        chosen label(s), one per line, only when stdout is
#                 not a terminal, so that `x=$(ask ...)` works
#
# The menu is drawn on stderr and keys are read from stdin. When either
# is not a terminal, a plain line-based prompt is used instead.
#
# Environment:
#   NO_COLOR     disable colors
#   ASK_HINT     override the footer hint text
#   ASK_CONFIRM  label of the multi-select confirm button (default: Confirm)
#
# Globals: only the public ASK_* results above and the private associative
# array __ASK. Everything else is local to `ask` and seen by the __ask_*
# helpers through bash dynamic scoping. Safe under `set -euo pipefail`.

if [[ ${BASH_VERSINFO[0]} -lt 4 || ( ${BASH_VERSINFO[0]} -eq 4 && ${BASH_VERSINFO[1]} -lt 2 ) ]]; then
    printf 'ask.sh: bash >= 4.2 required (found %s)\n' "${BASH_VERSION}" >&2
    return 1 2>/dev/null || exit 1
fi

# Private state, read by signal traps (they may run outside `ask`):
#   raw          1 while the terminal is in raw mode
#   resized      set by the WINCH trap
#   interrupted  set by the INT trap
declare -gA __ASK=([raw]=0 [resized]=0 [interrupted]=0)

# Public results.
# shellcheck disable=SC2034
declare -g ASK_INDEX=-1
# shellcheck disable=SC2034
declare -g ASK_REPLY=''
# shellcheck disable=SC2034
declare -ga ASK_INDEXES=()
# shellcheck disable=SC2034
declare -ga ASK_REPLIES=()

# Ask a multiple-choice question (see the header for usage).
#   Returns:
#     index of the chosen item, 0 in multi mode, 255 if cancelled,
#     254 on usage error
ask() {
    local multi=0
    local mouse=1
    local requested_columns=0
    local requested_rows=0
    local compact=0
    local flag=''
    local flags=''
    local option_name=''
    local option_value=''
    local has_value=0
    local found=-1
    local -a defaults=()

    # Option parsing: bundled short flags (-mC), -cN or -c N,
    # --name, --name=VALUE or --name VALUE (unique prefixes accepted);
    # `--` ends options and is never taken as an option value.
    while [[ "${1-}" == -?* ]]; do
        if [[ "${1}" == "--" ]]; then
            shift
            break
        fi
        if [[ "${1}" == --* ]]; then
            option_name="${1#--}"
            option_value=''
            has_value=0
            if [[ "${option_name}" == *=* ]]; then
                option_value="${option_name#*=}"
                option_name="${option_name%%=*}"
                has_value=1
            fi
            shift
            if ! __ask_long_option "${option_name}"; then
                return 254
            fi
            if [[ "${flag}" == [cdr] ]]; then
                if [[ ${has_value} -eq 0 ]]; then
                    if [[ ${#} -eq 0 || "${1}" == "--" ]]; then
                        __ask_error "option '--${option_name}' requires an argument"
                        return 254
                    fi
                    option_value="${1}"
                    shift
                fi
            elif [[ ${has_value} -eq 1 ]]; then
                __ask_error "option '--${option_name}' doesn't take an argument"
                return 254
            fi
            if ! __ask_option "${flag}" "${option_value}" "--${option_name}"; then
                return 254
            fi
            continue
        fi
        flags="${1:1}"
        shift
        while [[ -n "${flags}" ]]; do
            flag="${flags:0:1}"
            flags="${flags:1}"
            option_value=''
            case "${flag}" in
                m|M|C)
                    ;;
                c|r|d)
                    if [[ -z "${flags}" ]]; then
                        if [[ ${#} -eq 0 || "${1}" == "--" ]]; then
                            __ask_error "option '-${flag}' requires an argument"
                            return 254
                        fi
                        flags="${1}"
                        shift
                    fi
                    option_value="${flags}"
                    flags=''
                    ;;
                *)
                    __ask_error "invalid option -- '-${flag}'"
                    return 254
                    ;;
            esac
            if ! __ask_option "${flag}" "${option_value}" "-${flag}"; then
                return 254
            fi
        done
    done
    if [[ ${#} -eq 0 ]]; then
        __ask_error "missing question"
        return 254
    fi

    local prompt="${1}"
    shift
    local yes_no=0
    local -a items=("${@}")
    if [[ ${#items[@]} -eq 0 ]]; then
        items=(Yes No)
        yes_no=1
    fi
    local count=${#items[@]}
    if [[ ${count} -gt 254 ]]; then
        __ask_error "too many choices (max 254)"
        return 254
    fi

    local grid=0
    local cursor=0
    local status=-1
    local i
    local default_choice
    local -a checked=()
    if [[ ${requested_columns} -gt 0 || ${requested_rows} -gt 0 ]]; then
        grid=1
    fi
    for (( i = 0; i < count; i++ )); do
        checked[i]=0
    done
    for default_choice in ${defaults[@]+"${defaults[@]}"}; do
        __ask_find "${default_choice}"
        if [[ ${found} -ge 0 ]]; then
            cursor=${found}
            checked[found]=1
        fi
    done

    ASK_INDEX=-1
    ASK_REPLY=''
    ASK_INDEXES=()
    ASK_REPLIES=()

    if [[ -t 0 && -t 2 ]]; then
        __ask_tui
    else
        __ask_plain
    fi

    if [[ ${status} -eq 255 ]]; then
        return 255
    fi
    if [[ ${multi} -eq 1 ]]; then
        for (( i = 0; i < count; i++ )); do
            if [[ ${checked[i]} -eq 1 ]]; then
                ASK_INDEXES+=("${i}")
                ASK_REPLIES+=("${items[i]}")
                ASK_REPLY+="${ASK_REPLY:+, }${items[i]}"
            fi
        done
        if [[ ! -t 1 && ${#ASK_REPLIES[@]} -gt 0 ]]; then
            printf '%s\n' "${ASK_REPLIES[@]}"
        fi
        return 0
    fi
    # shellcheck disable=SC2034
    ASK_INDEX=${cursor}
    ASK_REPLY="${items[cursor]}"
    if [[ ! -t 1 ]]; then
        printf '%s\n' "${ASK_REPLY}"
    fi
    return "${cursor}"
}

# Print the usage line, then an error message, on stderr.
#   Parameters:
#     $1 - The error message.
__ask_error() {
    printf 'usage: ask [-m] [-M] [-c COLS] [-r ROWS] [-C] [-d DEFAULT]... "Question?" [choice...]\n' >&2
    printf 'ask: %s\n' "${1}" >&2
    return 0
}

# Resolve a long option name, exact or abbreviated to a unique prefix.
#   Parameters:
#     $1 - The option name, without the leading `--`.
#   Returns: 1 if unknown or ambiguous (message printed on stderr).
#   Sets (caller scope):
#     flag        - matching short option letter.
#     option_name - full long option name.
__ask_long_option() {
    local wanted="${1}"
    local entry
    local candidates=''
    local -a matches=()
    local -a long_options=(multi:m no-mouse:M columns:c rows:r compact:C default:d)
    if [[ -n "${wanted}" ]]; then
        for entry in "${long_options[@]}"; do
            if [[ "${entry%%:*}" == "${wanted}" ]]; then
                matches=("${entry}")
                break
            fi
            if [[ "${entry%%:*}" == "${wanted}"* ]]; then
                matches+=("${entry}")
            fi
        done
    fi
    if [[ ${#matches[@]} -eq 0 ]]; then
        __ask_error "invalid option -- '--${wanted}'"
        return 1
    fi
    if [[ ${#matches[@]} -gt 1 ]]; then
        for entry in "${matches[@]}"; do
            candidates+=" --${entry%%:*}"
        done
        __ask_error "ambiguous option: '--${wanted}' could match:${candidates}"
        return 1
    fi
    option_name="${matches[0]%%:*}"
    flag="${matches[0]#*:}"
    return 0
}

# Apply one option, identified by its short letter.
#   Parameters:
#     $1 - Option letter (m, M, C, c, r or d).
#     $2 - Option value (ignored for m, M and C).
#     $3 - Option name as given, for error messages.
#   Returns: 1 on invalid value (message printed on stderr).
#   Sets (caller scope):
#     multi, mouse, compact, requested_columns, requested_rows, defaults
__ask_option() {
    local flag="${1}"
    local value="${2}"
    local name="${3}"
    case "${flag}" in
        m)
            multi=1
            ;;
        M)
            mouse=0
            ;;
        C)
            compact=1
            ;;
        d)
            defaults+=("${value}")
            ;;
        c|r)
            if [[ ! "${value}" =~ ^[1-9][0-9]*$ ]]; then
                __ask_error "option '${name}' expects a positive integer"
                return 1
            fi
            if [[ "${flag}" == "c" ]]; then
                requested_columns=${value}
            else
                requested_rows=${value}
            fi
            ;;
    esac
    return 0
}

# Find a choice given as 1-based number or label (case-insensitive).
#   Parameters:
#     $1 - The number or label.
#   Sets (caller scope):
#     found - index in `items`, or -1.
__ask_find() {
    local wanted="${1,,}"
    local number
    local j
    found=-1
    # Bounded length: avoids arithmetic overflow; 10# avoids octal parsing.
    if [[ "${wanted}" =~ ^[0-9]{1,9}$ ]]; then
        number=$(( 10#${wanted} ))
        if [[ ${number} -ge 1 && ${number} -le ${count} ]]; then
            found=$(( number - 1 ))
            return 0
        fi
    fi
    for (( j = 0; j < count; j++ )); do
        if [[ "${items[j],,}" == "${wanted}" ]]; then
            found=${j}
            return 0
        fi
    done
    return 0
}

# Save the current EXIT/WINCH/INT traps. `trap -p` in a command
# substitution reports the traps of the calling shell (bash >= 4.2).
#   Sets (caller scope):
#     old_traps - associative array: signal name -> `trap -p SIGNAL` output.
__ask_save_traps() {
    local signal
    for signal in EXIT WINCH INT; do
        old_traps[${signal}]="$(trap -p "${signal}")"
    done
    return 0
}

# Restore the traps saved by __ask_save_traps, without `eval`: the action
# is extracted from `trap -- 'ACTION' SIGNAL` and unquoted.
#   Reads (caller scope): old_traps.
__ask_restore_traps() {
    local signal
    local action
    for signal in EXIT WINCH INT; do
        action="${old_traps[${signal}]-}"
        if [[ -z "${action}" ]]; then
            trap - "${signal}"
            continue
        fi
        action="${action#"trap -- '"}"
        action="${action%\' *}"
        action="${action//"'\\''"/"'"}"
        trap -- "${action}" "${signal}"
    done
    return 0
}

# Set the style escape sequences (caller scope `style`), honoring NO_COLOR.
__ask_style() {
    if [[ -z "${NO_COLOR-}" ]]; then
        style=(
            [reset]=$'\e[0m' [bold]=$'\e[1m' [dim]=$'\e[2m' [selected]=$'\e[1;36m'
            [ok]=$'\e[32m' [answer]=$'\e[36m' [button]=$'\e[1;32m' [hover]=$'\e[1;7;32m'
            [row_hover]=''
        )
        # Gray background under the mouse, when the terminal has colors.
        if [[ -n "${COLORTERM-}" || "${TERM-}" == *256color* || "${TERM-}" == *direct* ]]; then
            style[row_hover]=$'\e[48;5;238m'
        elif [[ "${TERM-}" != @(dumb|linux|vt*|) ]]; then
            style[row_hover]=$'\e[100m'
        fi
    else
        style=(
            [reset]='' [bold]='' [dim]='' [selected]=''
            [ok]='' [answer]='' [button]='' [hover]=$'\e[7m' [row_hover]=''
        )
    fi
    return 0
}

# ---------------------------------------------------------------- plain mode

# Line-based prompt, used when stdin or stderr is not a terminal.
#   Sets (caller scope): status, cursor, checked.
__ask_plain() {
    local line=''
    local eof=0
    local i
    local token
    local valid
    local -a picks=()
    local -a tokens=()
    while :; do
        if [[ ${yes_no} -eq 1 && ${multi} -eq 0 ]]; then
            if [[ ${cursor} -eq 0 ]]; then
                printf '%s [Y/n] ' "${prompt}" >&2
            else
                printf '%s [y/N] ' "${prompt}" >&2
            fi
        else
            printf '%s\n' "${prompt}" >&2
            for (( i = 0; i < count; i++ )); do
                printf '  %d. %s\n' "$(( i + 1 ))" "${items[i]}" >&2
            done
            if [[ ${multi} -eq 1 ]]; then
                picks=()
                for (( i = 0; i < count; i++ )); do
                    if [[ ${checked[i]} -eq 1 ]]; then
                        picks+=("$(( i + 1 ))")
                    fi
                done
                printf 'Choices, e.g. 1,3 (default: %s): ' "${picks[*]:-none}" >&2
            else
                printf 'Choice [1-%d] (default %d): ' "${count}" "$(( cursor + 1 ))" >&2
            fi
        fi
        if ! IFS= read -r line; then
            eof=1
        fi
        if [[ ! -t 0 ]]; then
            printf '%s\n' "${line}" >&2
        fi
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        if [[ -z "${line}" ]]; then
            status=0
            return 0
        fi

        valid=1
        if [[ ${multi} -eq 1 ]]; then
            picks=()
            IFS=' ' read -ra tokens <<< "${line//,/ }"
            for token in ${tokens[@]+"${tokens[@]}"}; do
                __ask_find "${token}"
                if [[ ${found} -lt 0 ]]; then
                    valid=0
                    break
                fi
                picks+=("${found}")
            done
            if [[ ${valid} -eq 1 ]]; then
                for (( i = 0; i < count; i++ )); do
                    checked[i]=0
                done
                for i in ${picks[@]+"${picks[@]}"}; do
                    checked[i]=1
                done
                status=0
                return 0
            fi
        else
            i=-1
            if [[ ${yes_no} -eq 1 ]]; then
                case "${line,,}" in
                    y|yes|o|oui)
                        i=0
                        ;;
                    n|no|non)
                        i=1
                        ;;
                    *);;
                esac
            fi
            if [[ ${i} -lt 0 ]]; then
                __ask_find "${line}"
                i=${found}
            fi
            if [[ ${i} -ge 0 ]]; then
                cursor=${i}
                status=0
                return 0
            fi
        fi

        if [[ ${eof} -eq 1 ]]; then
            status=0
            return 0
        fi
        printf 'Invalid choice: %s\n' "${line}" >&2
    done
}

# ------------------------------------------------------------------ TUI mode

# Interactive menu on the terminal.
#   Sets (caller scope): status, cursor, checked.
__ask_tui() {
    local term_rows=24
    local term_columns=80
    local visible=1
    local offset=0
    local menu_top=0
    local height=0
    local grid_rows=1
    local grid_columns=1
    local grid_total_columns=1
    local column_width=80
    local column_offset=0
    local -a column_widths=()
    local pressed=-1
    local redraw=1
    local step=0
    local mouse_row=0
    local mouse_column=0
    local on_button=0
    local button_hover=0
    local previous_hover=0
    local hover_item=-1
    local previous_hover_item=-1
    local key=''
    local mouse_button=0
    local mouse_x=0
    local mouse_y=0
    local mouse_type=''
    local index=0
    local button=0
    local previous=0
    local answer=''
    local -A old_traps=()
    local -A style=()

    __ask_style
    __ask_save_traps

    __ASK[raw]=1
    __ASK[resized]=0
    __ASK[interrupted]=0
    trap '__ask_restore' EXIT
    trap '__ASK[resized]=1' WINCH
    # `read -n` turns ISIG back on, so Ctrl-C is caught with a trap.
    trap '__ASK[interrupted]=1' INT
    stty -echo -icanon min 1 time 0

    printf '\e7' >&2    # __ask_size returns to the saved position
    __ask_size
    __ask_reserve
    __ask_locate
    printf '\e[?25l' >&2
    if [[ ${mouse} -eq 1 ]]; then
        printf '\e[?1000h\e[?1003h\e[?1006h' >&2
    fi

    while [[ ${status} -lt 0 ]]; do
        if [[ ${__ASK[resized]} -eq 1 ]]; then
            __ASK[resized]=0
            __ask_size
            __ask_locate
            redraw=1
        fi
        if [[ ${redraw} -eq 1 ]]; then
            __ask_draw
        fi
        redraw=1
        previous=${cursor}
        previous_hover=${button_hover}
        previous_hover_item=${hover_item}

        __ask_readkey
        if [[ ${__ASK[interrupted]} -eq 1 ]]; then
            key=cancel
        fi
        # Keyboard navigation hides the mouse highlight until the next move.
        if [[ "${key}" != "mouse" ]]; then
            hover_item=-1
        fi
        case "${key}" in
            up)
                cursor=$(( (cursor - 1 + count) % count ))
                ;;
            down)
                cursor=$(( (cursor + 1) % count ))
                ;;
            home)
                cursor=0
                ;;
            end)
                cursor=$(( count - 1 ))
                ;;
            left)
                if [[ ${grid} -eq 1 ]]; then
                    cursor=$(( cursor - grid_rows < 0 ? 0 : cursor - grid_rows ))
                fi
                ;;
            right)
                if [[ ${grid} -eq 1 ]]; then
                    cursor=$(( cursor + grid_rows >= count ? count - 1 : cursor + grid_rows ))
                fi
                ;;
            pgup|pgdn)
                step=${visible}
                if [[ ${grid} -eq 1 ]]; then
                    step=$(( grid_rows * grid_columns ))
                fi
                if [[ "${key}" == "pgup" ]]; then
                    cursor=$(( cursor - step < 0 ? 0 : cursor - step ))
                else
                    cursor=$(( cursor + step >= count ? count - 1 : cursor + step ))
                fi
                ;;
            enter)
                status=0
                ;;
            space)
                if [[ ${multi} -eq 1 ]]; then
                    checked[cursor]=$(( 1 - checked[cursor] ))
                else
                    status=0
                fi
                ;;
            esc|cancel)
                status=255
                ;;
            [1-9])
                if [[ ${key} -le ${count} ]]; then
                    cursor=$(( key - 1 ))
                    if [[ ${multi} -eq 1 ]]; then
                        checked[cursor]=$(( 1 - checked[cursor] ))
                    else
                        status=0
                    fi
                fi
                ;;
            mouse)
                __ask_mouse
                ;;
            *)
                ;;
        esac
    done

    # Erase the menu and leave a one-line summary.
    if [[ ${status} -eq 255 ]]; then
        answer="${style[dim]}cancelled${style[reset]}"
    elif [[ ${multi} -eq 1 ]]; then
        for (( index = 0; index < count; index++ )); do
            if [[ ${checked[index]} -eq 1 ]]; then
                answer+="${answer:+, }${items[index]}"
            fi
        done
        answer="${style[answer]}${answer:-(none)}${style[reset]}"
    else
        answer="${style[answer]}${items[cursor]}${style[reset]}"
    fi
    __ask_restore
    printf '\e8\e[J%s?%s %s%s%s %s›%s %s\n' \
        "${style[ok]}" "${style[reset]}" "${style[bold]}" "${prompt}" "${style[reset]}" \
        "${style[dim]}" "${style[reset]}" "${answer}" >&2

    __ask_restore_traps
    return 0
}

# Handle one mouse event (SGR 1006 report).
#   Sets (caller scope): cursor, checked, status, pressed, button_hover,
#   hover_item, redraw.
__ask_mouse() {
    index=-1
    mouse_row=$(( mouse_y - menu_top - 1 ))
    if [[ ${grid} -eq 1 ]]; then
        __ask_mouse_column
        if [[ ${mouse_row} -ge 0 && ${mouse_row} -lt ${grid_rows}
              && ${mouse_column} -ge 0 && ${mouse_column} -lt ${grid_columns} ]]; then
            index=$(( (column_offset + mouse_column) * grid_rows + mouse_row ))
            if [[ ${index} -ge ${count} ]]; then
                index=-1
            fi
        fi
    elif [[ ${mouse_row} -ge 0 && ${mouse_row} -lt ${visible}
            && $(( offset + mouse_row )) -lt ${count} ]]; then
        index=$(( offset + mouse_row ))
    fi
    # Multi mode: confirm button row, two lines below the items.
    on_button=0
    if [[ ${multi} -eq 1 && ${mouse_y} -eq $(( menu_top + visible + 2 )) ]]; then
        on_button=1
    fi
    button_hover=${on_button}
    # Strip the Shift/Meta/Ctrl modifier bits.
    button=$(( mouse_button & ~28 ))
    if [[ ${button} -eq 64 ]]; then
        cursor=$(( cursor > 0 ? cursor - 1 : 0 ))
        # The window may scroll: the item under the mouse is unknown.
        hover_item=-1
    elif [[ ${button} -eq 65 ]]; then
        cursor=$(( cursor < count - 1 ? cursor + 1 : count - 1 ))
        hover_item=-1
    elif [[ ${button} -ge 32 ]]; then
        hover_item=${index}
        if [[ ${index} -ge 0 ]]; then
            cursor=${index}
        fi
        if [[ ${cursor} -eq ${previous} && ${button_hover} -eq ${previous_hover}
              && ${hover_item} -eq ${previous_hover_item} ]]; then
            redraw=0
        fi
    elif [[ ${button} -eq 0 ]]; then
        hover_item=${index}
        if [[ "${mouse_type}" == "M" ]]; then
            pressed=${index}
            if [[ ${on_button} -eq 1 ]]; then
                pressed=-2
            fi
            if [[ ${index} -ge 0 ]]; then
                cursor=${index}
            fi
        else
            if [[ ${on_button} -eq 1 && ${pressed} -eq -2 ]]; then
                status=0
            elif [[ ${index} -ge 0 && ${index} -eq ${pressed} ]]; then
                cursor=${index}
                if [[ ${multi} -eq 1 ]]; then
                    checked[cursor]=$(( 1 - checked[cursor] ))
                else
                    status=0
                fi
            fi
            pressed=-1
        fi
    else
        redraw=0
    fi
    return 0
}

# Restore the terminal: mouse off, cursor visible, cooked stty settings.
# Also the EXIT trap while the menu is shown.
__ask_restore() {
    printf '\e[?1006l\e[?1003l\e[?1000l\e[?25h' >&2
    # Drop pending input (e.g. trailing mouse events).
    while IFS= read -rsn1 -t 0.02 _; do
        :
    done
    if [[ ${__ASK[raw]} -eq 1 ]]; then
        stty echo icanon 2>/dev/null || :
        __ASK[raw]=0
    fi
    return 0
}

# Map the mouse x position to a visible grid column.
#   Sets (caller scope): mouse_column (grid_columns if past the last column).
__ask_mouse_column() {
    local left=1
    mouse_column=0
    while [[ ${mouse_column} -lt ${grid_columns} ]]; do
        left=$(( left + ${column_widths[mouse_column]-${column_width}} ))
        if [[ ${mouse_x} -lt ${left} ]]; then
            break
        fi
        mouse_column=$(( mouse_column + 1 ))
    done
    return 0
}

# Read a cursor-position report (`\e[ROW;COLUMNR`) after a `\e[6n` query.
#   Sets (caller scope): report_row, report_column (empty on timeout).
__ask_read_report() {
    report_row=''
    report_column=''
    if ! IFS='[;' read -rs -d R -t 0.5 _ report_row report_column; then
        report_row=''
        report_column=''
    fi
    return 0
}

# Read the terminal size and compute the layout.
#   Sets (caller scope): term_rows, term_columns, visible, grid_rows,
#   grid_columns, grid_total_columns, column_width, height.
__ask_size() {
    local report_row=''
    local report_column=''
    # Move to the far corner and query the cursor position, then go back to
    # the saved position: no `stty size` subshell.
    printf '\e[9999;9999H\e[6n\e8' >&2
    __ask_read_report
    if [[ "${report_row}" =~ ^[0-9]+$ && "${report_column}" =~ ^[0-9]+$ ]]; then
        term_rows=${report_row}
        term_columns=${report_column}
    else
        if [[ "${LINES-}" =~ ^[0-9]+$ ]]; then
            term_rows=${LINES}
        fi
        if [[ "${COLUMNS-}" =~ ^[0-9]+$ ]]; then
            term_columns=${COLUMNS}
        fi
    fi
    # Layout: prompt, items, blank line, [confirm button,] footer.
    visible=$(( term_rows - 4 - multi ))
    if [[ ${visible} -lt 1 ]]; then
        visible=1
    fi
    if [[ ${grid} -eq 1 ]]; then
        if [[ ${requested_rows} -gt 0 ]]; then
            grid_rows=${requested_rows}
        else
            grid_rows=$(( (count + requested_columns - 1) / requested_columns ))
        fi
        if [[ ${grid_rows} -gt ${visible} ]]; then
            grid_rows=${visible}
        fi
        if [[ ${grid_rows} -gt ${count} ]]; then
            grid_rows=${count}
        fi
        grid_total_columns=$(( (count + grid_rows - 1) / grid_rows ))
        if [[ ${requested_columns} -gt 0 ]]; then
            grid_columns=${requested_columns}
        else
            grid_columns=${grid_total_columns}
        fi
        if [[ ${grid_columns} -gt ${grid_total_columns} ]]; then
            grid_columns=${grid_total_columns}
        fi
        # Keep columns at least 6 cells wide.
        if [[ ${grid_columns} -gt $(( term_columns / 6 )) ]]; then
            grid_columns=$(( term_columns / 6 ))
        fi
        if [[ ${grid_columns} -lt 1 ]]; then
            grid_columns=1
        fi
        column_width=$(( term_columns / grid_columns ))
        visible=${grid_rows}
    fi
    if [[ ${visible} -gt ${count} ]]; then
        visible=${count}
    fi
    height=$(( visible + 3 + multi ))
    return 0
}

# Make room below the cursor (scrolling if needed) and save the top position.
__ask_reserve() {
    local i
    local buffer=''
    for (( i = 1; i < height; i++ )); do
        buffer+=$'\n'
    done
    printf '%s\e[%dA\r\e7' "${buffer}" "$(( height - 1 ))" >&2
    return 0
}

# Find the screen row of the menu top, needed to map mouse clicks.
#   Sets (caller scope): menu_top, or mouse=0 when the terminal does not answer.
__ask_locate() {
    local report_row=''
    local report_column=''
    printf '\e8\e[6n' >&2
    __ask_read_report
    if [[ "${report_row}" =~ ^[0-9]+$ ]]; then
        menu_top=${report_row}
    elif [[ ${mouse} -eq 1 ]]; then
        mouse=0
        printf '\e[?1006l\e[?1003l\e[?1000l' >&2
    fi
    return 0
}

# Format one item label (caller scope `label`): "N. [x] text".
#   Parameters:
#     $1 - The item index.
__ask_label() {
    local number=''
    local box=''
    printf -v number '%*d.' "${#count}" "$(( ${1} + 1 ))"
    if [[ ${multi} -eq 1 ]]; then
        if [[ ${checked[${1}]} -eq 1 ]]; then
            box='[x] '
        else
            box='[ ] '
        fi
    fi
    label="${number} ${box}${items[${1}]}"
    return 0
}

# Compute the width of each visible grid column: an equal share of the
# terminal, or with -C the longest label plus marker and gap (never wider
# than the equal share).
#   Sets (caller scope): column_widths.
__ask_column_widths() {
    local i
    local j
    local index
    local label=''
    local longest=0
    column_widths=()
    for (( j = 0; j < grid_columns; j++ )); do
        column_widths[j]=${column_width}
        if [[ ${compact} -eq 0 ]]; then
            continue
        fi
        longest=0
        for (( i = 0; i < grid_rows; i++ )); do
            index=$(( (column_offset + j) * grid_rows + i ))
            if [[ ${index} -ge ${count} ]]; then
                break
            fi
            __ask_label "${index}"
            if [[ ${#label} -gt ${longest} ]]; then
                longest=${#label}
            fi
        done
        if [[ $(( longest + 4 )) -lt ${column_width} ]]; then
            column_widths[j]=$(( longest + 4 ))
        fi
    done
    return 0
}

# Style of the item at index ${1}: cursor and/or mouse hover.
#   Sets (caller scope): marker ('❯ ' at the cursor, else two spaces),
#   background (gray under the mouse, else empty), item_style (escape
#   sequences to print before the marker).
__ask_marker() {
    marker='  '
    background=''
    item_style=''
    if [[ ${1} -eq ${cursor} ]]; then
        marker='❯ '
        item_style="${style[selected]}"
    fi
    if [[ ${1} -eq ${hover_item} ]]; then
        background="${style[row_hover]}"
        item_style+="${background}"
    fi
    return 0
}

# Draw the whole menu in a single write.
__ask_draw() {
    local buffer=''
    local i
    local j
    local index
    local label=''
    local hint=''
    local position=''
    local button_text=''
    local line=''
    local padding=''
    local marker=''
    local background=''
    local item_style=''
    local cursor_column=0
    # Keep the cursor visible in the window.
    if [[ ${cursor} -lt ${offset} ]]; then
        offset=${cursor}
    fi
    if [[ ${cursor} -ge $(( offset + visible )) ]]; then
        offset=$(( cursor - visible + 1 ))
    fi
    if [[ ${offset} -gt $(( count - visible )) ]]; then
        offset=$(( count - visible ))
    fi
    if [[ ${offset} -lt 0 ]]; then
        offset=0
    fi

    buffer=$'\e8\e[2K'"${style[bold]}${prompt:0:term_columns-1}${style[reset]}"
    if [[ ${grid} -eq 1 ]]; then
        cursor_column=$(( cursor / grid_rows ))
        if [[ ${cursor_column} -lt ${column_offset} ]]; then
            column_offset=${cursor_column}
        fi
        if [[ ${cursor_column} -ge $(( column_offset + grid_columns )) ]]; then
            column_offset=$(( cursor_column - grid_columns + 1 ))
        fi
        if [[ ${column_offset} -gt $(( grid_total_columns - grid_columns )) ]]; then
            column_offset=$(( grid_total_columns - grid_columns ))
        fi
        if [[ ${column_offset} -lt 0 ]]; then
            column_offset=0
        fi
        __ask_column_widths
        for (( i = 0; i < grid_rows; i++ )); do
            line=''
            for (( j = 0; j < grid_columns; j++ )); do
                index=$(( (column_offset + j) * grid_rows + i ))
                if [[ ${index} -ge ${count} ]]; then
                    break
                fi
                __ask_label "${index}"
                label="${label:0:column_widths[j]-3}"
                __ask_marker "${index}"
                padding=''
                if [[ ${j} -lt $(( grid_columns - 1 )) || -n "${background}" ]]; then
                    printf -v padding '%*s' "$(( column_widths[j] - 2 - ${#label} ))" ''
                fi
                line+="${item_style}${marker}${label}${padding}"
                if [[ -n "${item_style}" ]]; then
                    line+="${style[reset]}"
                fi
            done
            buffer+=$'\n\e[2K'"${line}"
        done
    else
        for (( i = 0; i < visible; i++ )); do
            index=$(( offset + i ))
            __ask_label "${index}"
            label="${label:0:term_columns-3}"
            __ask_marker "${index}"
            buffer+=$'\n\e[2K'"${item_style}${marker}${label}"
            if [[ -n "${background}" ]]; then
                # Extend the background to the end of the line.
                buffer+=$'\e[K'
            fi
            if [[ -n "${item_style}" ]]; then
                buffer+="${style[reset]}"
            fi
        done
    fi

    if [[ -n "${ASK_HINT-}" ]]; then
        hint="${ASK_HINT}"
    else
        if [[ ${grid} -eq 1 ]]; then
            hint='↑/↓/←/→'
        else
            hint='↑/↓'
        fi
        if [[ ${multi} -eq 1 ]]; then
            hint+=' navigate · Space toggle · Enter confirm · Esc cancel'
        else
            hint+=' navigate · Enter select · Esc cancel'
        fi
    fi
    if [[ ${grid} -eq 1 ]]; then
        if [[ ${grid_total_columns} -gt ${grid_columns} ]]; then
            position=" · $(( cursor + 1 ))/${count}"
        fi
    elif [[ ${count} -gt ${visible} ]]; then
        position=" · $(( cursor + 1 ))/${count}"
    fi
    hint+="${position}"
    buffer+=$'\n\e[2K'
    if [[ ${multi} -eq 1 ]]; then
        button_text="[ ${ASK_CONFIRM:-Confirm} ]"
        if [[ ${button_hover} -eq 1 ]]; then
            buffer+=$'\n\e[2K'"  ${style[hover]}${button_text}${style[reset]}"
        else
            buffer+=$'\n\e[2K'"  ${style[button]}${button_text}${style[reset]}"
        fi
    fi
    buffer+=$'\n\e[2K'"${style[dim]}${hint:0:term_columns-1}${style[reset]}"$'\e[J'
    printf '%s' "${buffer}" >&2
    return 0
}

# Read one key.
#   Sets (caller scope): key; mouse events also set mouse_button, mouse_x,
#   mouse_y, mouse_type.
__ask_readkey() {
    local char=''
    local sequence=''
    local body=''
    local rest=''
    local read_status=0
    key=''
    # Poll so that trapped signals (INT, WINCH) are noticed promptly.
    while :; do
        if IFS= read -rsn1 -t 0.2 char; then
            break
        else
            read_status=${?}
        fi
        if [[ ${read_status} -le 128 ]]; then
            key=cancel    # EOF on the terminal
            return 0
        fi
        if [[ ${__ASK[interrupted]} -eq 1 || ${__ASK[resized]} -eq 1 ]]; then
            key=none
            return 0
        fi
    done
    case "${char}" in
        $'\e')
            if ! IFS= read -rsn1 -t 0.05 char; then
                key=esc
                return 0
            fi
            if [[ "${char}" != "[" && "${char}" != "O" ]]; then
                key=none    # Alt+key: ignored
                return 0
            fi
            sequence="${char}"
            while IFS= read -rsn1 -t 0.05 char; do
                sequence+="${char}"
                if [[ "${char}" == [[:alpha:]~] ]]; then
                    break
                fi
            done
            case "${sequence}" in
                '[A'|'OA')
                    key=up
                    ;;
                '[B'|'OB')
                    key=down
                    ;;
                '[C'|'OC')
                    key=right
                    ;;
                '[D'|'OD')
                    key=left
                    ;;
                '[H'|'OH'|'[1~'|'[7~')
                    key=home
                    ;;
                '[F'|'OF'|'[4~'|'[8~')
                    key=end
                    ;;
                '[5~')
                    key=pgup
                    ;;
                '[6~')
                    key=pgdn
                    ;;
                '[<'*[Mm])
                    mouse_type="${sequence: -1}"
                    body="${sequence:2:${#sequence}-3}"
                    mouse_button="${body%%;*}"
                    rest="${body#*;}"
                    mouse_x="${rest%%;*}"
                    mouse_y="${rest#*;}"
                    if [[ "${mouse_button}${mouse_x}${mouse_y}" =~ ^[0-9]+$ ]]; then
                        key=mouse
                    else
                        key=none
                    fi
                    ;;
                *)
                    key=none
                    ;;
            esac
            ;;
        '')
            key=enter
            ;;
        ' ')
            key=space
            ;;
        k)
            key=up
            ;;
        j)
            key=down
            ;;
        h)
            key=left
            ;;
        l)
            key=right
            ;;
        [1-9])
            key="${char}"
            ;;
        $'\x03'|$'\x04')
            key=cancel
            ;;
        *)
            key=none
            ;;
    esac
    return 0
}
