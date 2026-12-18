#!/usr/bin/env bash
# bashQuestion - interactive multiple-choice prompts for bash (>= 4.2).
#
#   source question.sh
#   ask [-m] [-M] [-d DEFAULT]... "Question?" [choice...]
#
# Without choices, the menu offers "Yes" / "No".
#
# Options:
#   -m          multi-select (Space toggles, Enter or the clickable
#               [ Confirm ] button confirms)
#   -M          disable mouse support
#   -d DEFAULT  default choice: 1-based number or exact label
#               (repeatable with -m to pre-check several choices)
#
# Results:
#   return code   index of the chosen item (0-based) in single mode,
#                 0 in multi mode, 255 if cancelled, 254 on usage error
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
#   NO_COLOR   disable colors
#   ASK_HINT     override the footer hint text
#   ASK_CONFIRM  label of the multi-select confirm button (default: Confirm)

if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 2) )); then
    printf 'question.sh: bash >= 4.2 required (found %s)\n' "$BASH_VERSION" >&2
    return 1 2>/dev/null || exit 1
fi

if [[ -z ${NO_COLOR-} ]]; then
    _ASK_RESET=$'\e[0m'
    _ASK_BOLD=$'\e[1m'
    _ASK_DIM=$'\e[2m'
    _ASK_SEL=$'\e[1;36m'
    _ASK_OK=$'\e[32m'
    _ASK_ANS=$'\e[36m'
    _ASK_BTN=$'\e[1;32m'
    _ASK_BTN_HOVER=$'\e[1;7;32m'
else
    _ASK_RESET='' _ASK_BOLD='' _ASK_DIM='' _ASK_SEL='' _ASK_OK='' _ASK_ANS=''
    _ASK_BTN='' _ASK_BTN_HOVER=$'\e[7m'
fi
_ASK_MOUSE_ON=$'\e[?1000h\e[?1003h\e[?1006h'
_ASK_MOUSE_OFF=$'\e[?1006l\e[?1003l\e[?1000l'
_ASK_STTY=''
_ask_resized=0
# shellcheck disable=SC2034  # public result variables
ASK_INDEX=-1
ASK_REPLY=''
ASK_INDEXES=()
ASK_REPLIES=()

ask() {
    local multi=0 mouse=1 opt OPTIND=1
    local -a defs=()
    while getopts ':mMd:' opt; do
        case $opt in
            m) multi=1 ;;
            M) mouse=0 ;;
            d) defs+=("$OPTARG") ;;
            :) printf 'ask: option -%s requires an argument\n' "$OPTARG" >&2; return 254 ;;
            *) printf 'ask: invalid option -%s\n' "$OPTARG" >&2; return 254 ;;
        esac
    done
    shift $((OPTIND - 1))
    if (( $# == 0 )); then
        printf 'usage: ask [-m] [-M] [-d DEFAULT]... "Question?" [choice...]\n' >&2
        return 254
    fi

    local prompt=$1
    shift
    local yesno=0
    local -a items=("$@")
    if (( ${#items[@]} == 0 )); then
        items=(Yes No)
        yesno=1
    fi
    local n=${#items[@]}
    if (( n > 254 )); then
        printf 'ask: too many choices (max 254)\n' >&2
        return 254
    fi

    local cur=0 i d status=-1
    local -a checked=()
    for (( i = 0; i < n; i++ )); do checked[i]=0; done
    for d in ${defs[@]+"${defs[@]}"}; do
        i=$(_ask_find "$d" "${items[@]}")
        if (( i >= 0 )); then
            cur=$i
            checked[i]=1
        fi
    done

    ASK_INDEX=-1 ASK_REPLY=''
    ASK_INDEXES=() ASK_REPLIES=()

    if [[ -t 0 && -t 2 ]]; then
        _ask_tui
    else
        _ask_plain
    fi

    if (( status == 255 )); then
        return 255
    fi
    if (( multi )); then
        for (( i = 0; i < n; i++ )); do
            if (( checked[i] )); then
                ASK_INDEXES+=("$i")
                ASK_REPLIES+=("${items[i]}")
                ASK_REPLY+="${ASK_REPLY:+, }${items[i]}"
            fi
        done
        if [[ ! -t 1 ]] && (( ${#ASK_REPLIES[@]} )); then
            printf '%s\n' "${ASK_REPLIES[@]}"
        fi
        return 0
    fi
    # shellcheck disable=SC2034
    ASK_INDEX=$cur
    ASK_REPLY=${items[cur]}
    if [[ ! -t 1 ]]; then
        printf '%s\n' "$ASK_REPLY"
    fi
    return "$cur"
}

# Print the index of a choice given as 1-based number or label, or -1.
_ask_find() {
    local want=$1 i
    shift
    local -a list=("$@")
    if [[ $want =~ ^[0-9]+$ ]] && (( want >= 1 && want <= ${#list[@]} )); then
        echo $((want - 1))
        return 0
    fi
    for i in "${!list[@]}"; do
        if [[ ${list[i],,} == "${want,,}" ]]; then
            echo "$i"
            return 0
        fi
    done
    echo -1
}

# ---------------------------------------------------------------- plain mode

_ask_plain() {
    local line eof=0 i tok ok
    local -a picks toks
    while :; do
        if (( yesno && ! multi )); then
            if (( cur == 0 )); then
                printf '%s [Y/n] ' "$prompt" >&2
            else
                printf '%s [y/N] ' "$prompt" >&2
            fi
        else
            printf '%s\n' "$prompt" >&2
            for (( i = 0; i < n; i++ )); do
                printf '  %d. %s\n' "$((i + 1))" "${items[i]}" >&2
            done
            if (( multi )); then
                picks=()
                for (( i = 0; i < n; i++ )); do
                    if (( checked[i] )); then picks+=("$((i + 1))"); fi
                done
                printf 'Choices, e.g. 1,3 (default: %s): ' "${picks[*]:-none}" >&2
            else
                printf 'Choice [1-%d] (default %d): ' "$n" "$((cur + 1))" >&2
            fi
        fi
        if ! IFS= read -r line; then
            eof=1
        fi
        [[ -t 0 ]] || printf '%s\n' "$line" >&2
        line=${line#"${line%%[![:space:]]*}"}
        line=${line%"${line##*[![:space:]]}"}
        if [[ -z $line ]]; then
            status=0
            return 0
        fi

        ok=1
        if (( multi )); then
            picks=()
            IFS=' ' read -ra toks <<< "${line//,/ }"
            for tok in ${toks[@]+"${toks[@]}"}; do
                i=$(_ask_find "$tok" "${items[@]}")
                if (( i < 0 )); then ok=0; break; fi
                picks+=("$i")
            done
            if (( ok )); then
                for (( i = 0; i < n; i++ )); do checked[i]=0; done
                for i in ${picks[@]+"${picks[@]}"}; do checked[i]=1; done
                status=0
                return 0
            fi
        else
            i=-1
            if (( yesno )); then
                case ${line,,} in
                    y|yes|o|oui) i=0 ;;
                    n|no|non) i=1 ;;
                esac
            fi
            if (( i < 0 )); then
                i=$(_ask_find "$line" "${items[@]}")
            fi
            if (( i >= 0 )); then
                cur=$i
                status=0
                return 0
            fi
        fi

        if (( eof )); then
            status=0
            return 0
        fi
        printf 'Invalid choice: %s\n' "$line" >&2
    done
}

# ------------------------------------------------------------------ TUI mode

_ask_tui() {
    local rows=24 cols=80 vis=1 off=0 top=0 height=0 pressed=-1 redraw
    local onbtn btnhover=0 prevhover
    local key='' mb=0 mx=0 my=0 mt='' idx b prev
    local old_exit old_winch old_int
    old_exit=$(trap -p EXIT)
    old_winch=$(trap -p WINCH)
    old_int=$(trap -p INT)

    _ASK_STTY=$(stty -g)
    trap '_ask_restore' EXIT
    trap '_ask_resized=1' WINCH
    # `read -n` turns ISIG back on, so Ctrl-C is caught with a trap.
    _ask_interrupted=0
    trap '_ask_interrupted=1' INT
    stty -echo -icanon min 1 time 0

    _ask_size
    _ask_reserve
    _ask_locate
    printf '\e[?25l' >&2
    if (( mouse )); then printf '%s' "$_ASK_MOUSE_ON" >&2; fi

    redraw=1
    while (( status < 0 )); do
        if (( _ask_resized )); then
            _ask_resized=0
            _ask_size
            _ask_locate
            redraw=1
        fi
        if (( redraw )); then _ask_draw; fi
        redraw=1
        prev=$cur
        prevhover=$btnhover

        _ask_readkey
        if (( _ask_interrupted )); then key=cancel; fi
        case $key in
            up) cur=$(( (cur - 1 + n) % n )) ;;
            down) cur=$(( (cur + 1) % n )) ;;
            home) cur=0 ;;
            end) cur=$((n - 1)) ;;
            pgup) cur=$(( cur - vis < 0 ? 0 : cur - vis )) ;;
            pgdn) cur=$(( cur + vis >= n ? n - 1 : cur + vis )) ;;
            enter) status=0 ;;
            space)
                if (( multi )); then
                    checked[cur]=$(( 1 - checked[cur] ))
                else
                    status=0
                fi
                ;;
            esc|cancel) status=255 ;;
            [1-9])
                if (( key <= n )); then
                    cur=$((key - 1))
                    if (( multi )); then
                        checked[cur]=$(( 1 - checked[cur] ))
                    else
                        status=0
                    fi
                fi
                ;;
            mouse)
                idx=$(( my - top - 1 ))
                if (( idx >= 0 && idx < vis && off + idx < n )); then
                    idx=$(( off + idx ))
                else
                    idx=-1
                fi
                # Multi mode: confirm button row, two lines below the items.
                onbtn=0
                if (( multi && my == top + vis + 2 )); then onbtn=1; fi
                btnhover=$onbtn
                b=$(( mb & ~28 ))
                if (( b == 64 )); then
                    cur=$(( cur > 0 ? cur - 1 : 0 ))
                elif (( b == 65 )); then
                    cur=$(( cur < n - 1 ? cur + 1 : n - 1 ))
                elif (( b >= 32 )); then
                    if (( idx >= 0 )); then cur=$idx; fi
                    if (( cur == prev && btnhover == prevhover )); then redraw=0; fi
                elif (( b == 0 )); then
                    if [[ $mt == M ]]; then
                        pressed=$idx
                        if (( onbtn )); then pressed=-2; fi
                        if (( idx >= 0 )); then cur=$idx; fi
                    else
                        if (( onbtn && pressed == -2 )); then
                            status=0
                        elif (( idx >= 0 && idx == pressed )); then
                            cur=$idx
                            if (( multi )); then
                                checked[cur]=$(( 1 - checked[cur] ))
                            else
                                status=0
                            fi
                        fi
                        pressed=-1
                    fi
                else
                    redraw=0
                fi
                ;;
            *) ;;
        esac
    done

    # Erase the menu and leave a one-line summary.
    local answer
    if (( status == 255 )); then
        answer="${_ASK_DIM}cancelled${_ASK_RESET}"
    elif (( multi )); then
        answer=''
        for (( idx = 0; idx < n; idx++ )); do
            if (( checked[idx] )); then
                answer+="${answer:+, }${items[idx]}"
            fi
        done
        answer="${_ASK_ANS}${answer:-(none)}${_ASK_RESET}"
    else
        answer="${_ASK_ANS}${items[cur]}${_ASK_RESET}"
    fi
    _ask_restore
    printf '\e8\e[J%s?%s %s%s%s %s›%s %s\n' \
        "$_ASK_OK" "$_ASK_RESET" "$_ASK_BOLD" "$prompt" "$_ASK_RESET" \
        "$_ASK_DIM" "$_ASK_RESET" "$answer" >&2

    if [[ -n $old_exit ]]; then eval "$old_exit"; else trap - EXIT; fi
    if [[ -n $old_winch ]]; then eval "$old_winch"; else trap - WINCH; fi
    if [[ -n $old_int ]]; then eval "$old_int"; else trap - INT; fi
    return 0
}

# Restore the terminal: mouse off, cursor visible, saved stty settings.
_ask_restore() {
    printf '%s\e[?25h' "$_ASK_MOUSE_OFF" >&2
    # Drop pending input (e.g. trailing mouse events).
    while IFS= read -rsn1 -t 0.02 _; do :; done
    if [[ -n $_ASK_STTY ]]; then
        stty "$_ASK_STTY" 2>/dev/null
        _ASK_STTY=''
    fi
    return 0
}

_ask_size() {
    local sz
    sz=$(stty size 2>/dev/null) || sz=''
    if [[ $sz =~ ^([0-9]+)\ ([0-9]+)$ ]]; then
        rows=${BASH_REMATCH[1]}
        cols=${BASH_REMATCH[2]}
    fi
    # Layout: prompt, items, blank line, [confirm button,] footer.
    vis=$(( rows - 4 - multi ))
    (( vis < 1 )) && vis=1
    (( vis > n )) && vis=$n
    height=$(( vis + 3 + multi ))
    return 0
}

# Make room below the cursor (scrolling if needed) and save the top position.
_ask_reserve() {
    local i buf=''
    for (( i = 1; i < height; i++ )); do buf+=$'\n'; done
    printf '%s\e[%dA\r\e7' "$buf" "$((height - 1))" >&2
    return 0
}

# Find the screen row of the menu top, needed to map mouse clicks.
_ask_locate() {
    local r c
    printf '\e8\e[6n' >&2
    if IFS='[;' read -rs -d R -t 0.5 _ r c && [[ $r =~ ^[0-9]+$ ]]; then
        top=$r
    elif (( mouse )); then
        mouse=0
        printf '%s' "$_ASK_MOUSE_OFF" >&2
    fi
    return 0
}

_ask_draw() {
    local buf i idx w label num box hint pos btn
    # Keep the cursor visible in the window.
    (( cur < off )) && off=$cur
    (( cur >= off + vis )) && off=$(( cur - vis + 1 ))
    (( off > n - vis )) && off=$(( n - vis ))
    (( off < 0 )) && off=0

    w=${#n}
    buf=$'\e8\e[2K'"${_ASK_BOLD}${prompt:0:cols-1}${_ASK_RESET}"
    for (( i = 0; i < vis; i++ )); do
        idx=$(( off + i ))
        printf -v num '%*d.' "$w" "$((idx + 1))"
        box=''
        if (( multi )); then
            if (( checked[idx] )); then box='[x] '; else box='[ ] '; fi
        fi
        label="${num} ${box}${items[idx]}"
        label=${label:0:cols-3}
        if (( idx == cur )); then
            buf+=$'\n\e[2K'"${_ASK_SEL}❯ ${label}${_ASK_RESET}"
        else
            buf+=$'\n\e[2K'"  ${label}"
        fi
    done

    if [[ -n ${ASK_HINT-} ]]; then
        hint=$ASK_HINT
    elif (( multi )); then
        hint='↑/↓ navigate · Space toggle · Enter confirm · Esc cancel'
    else
        hint='↑/↓ navigate · Enter select · Esc cancel'
    fi
    pos=''
    if (( n > vis )); then pos=" · $((cur + 1))/$n"; fi
    hint="${hint}${pos}"
    buf+=$'\n\e[2K'
    if (( multi )); then
        btn="[ ${ASK_CONFIRM:-Confirm} ]"
        if (( btnhover )); then
            buf+=$'\n\e[2K'"  ${_ASK_BTN_HOVER}${btn}${_ASK_RESET}"
        else
            buf+=$'\n\e[2K'"  ${_ASK_BTN}${btn}${_ASK_RESET}"
        fi
    fi
    buf+=$'\n\e[2K'"${_ASK_DIM}${hint:0:cols-1}${_ASK_RESET}"$'\e[J'
    printf '%s' "$buf" >&2
    return 0
}

# Read one key into `key`; mouse events also set mb, mx, my, mt.
_ask_readkey() {
    local c seq body rest
    local rc
    key=''
    # Poll so that trapped signals (INT, WINCH) are noticed promptly.
    while :; do
        IFS= read -rsn1 -t 0.2 c && break
        rc=$?
        if (( rc <= 128 )); then
            key=cancel    # EOF on the terminal
            return 0
        fi
        if (( _ask_interrupted || _ask_resized )); then
            key=none
            return 0
        fi
    done
    case $c in
        $'\e')
            if ! IFS= read -rsn1 -t 0.05 c; then
                key=esc
                return 0
            fi
            if [[ $c != '[' && $c != 'O' ]]; then
                key=none    # Alt+key: ignored
                return 0
            fi
            seq=$c
            while IFS= read -rsn1 -t 0.05 c; do
                seq+=$c
                [[ $c == [[:alpha:]~] ]] && break
            done
            case $seq in
                '[A'|'OA') key=up ;;
                '[B'|'OB') key=down ;;
                '[H'|'OH'|'[1~'|'[7~') key=home ;;
                '[F'|'OF'|'[4~'|'[8~') key=end ;;
                '[5~') key=pgup ;;
                '[6~') key=pgdn ;;
                '[<'*[Mm])
                    mt=${seq: -1}
                    body=${seq:2:${#seq}-3}
                    mb=${body%%;*}
                    rest=${body#*;}
                    mx=${rest%%;*}
                    my=${rest#*;}
                    if [[ $mb$mx$my =~ ^[0-9]+$ ]]; then key=mouse; else key=none; fi
                    ;;
                *) key=none ;;
            esac
            ;;
        '') key=enter ;;
        ' ') key=space ;;
        k) key=up ;;
        j) key=down ;;
        [1-9]) key=$c ;;
        $'\x03'|$'\x04') key=cancel ;;
        *) key=none ;;
    esac
    return 0
}
